//! Кисть «Котик-работник» по tools/editor_worker_reference.gd.
use mur_glitch_core::{
    catalog::{balance::WORKERS_PER_WORLD, Item, Machine, Place},
    editor::{
        palette::{Brush, Palette},
        stroke::History,
    },
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

fn main() {
    use Variant::{Bool, Int};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_worker.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/editor_worker_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let [case] = data.as_array().unwrap() else {
        panic!("Ожидалась одна мастерская");
    };
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let seed = case.int("seed", -1);
    assert_eq!((seed, case.text("biome", "")), (31337, Biome::Meadow.id()));
    let y = i32::try_from(case.int("y", -1)).unwrap();
    let at = |x: i64| Cell {
        x: x.try_into().unwrap(),
        y,
    };
    let mut w = GameWorld::new_workshop(seed, Biome::Meadow, player, 1);
    for pair in case.list("initial") {
        let [Int(x), Int(item)] = pair.as_array().unwrap() else {
            panic!("Не пара клетка-предмет: {pair:?}");
        };
        let Place::Machine(kind) = w.catalog.item(Item((*item).try_into().unwrap())).place else {
            panic!("Предмет {item} не постройка");
        };
        w.build(kind, at(*x)).unwrap();
    }
    let count = w.buildings.len();
    let bag = w.bag.slots;
    let palette = Palette::new(&w.catalog, vec![]);
    let mut tools = w.open_editor_tools(&palette);
    tools.pick(&palette, Brush::Worker);
    assert_eq!((tools.brush(), tools.size()), (Some(Brush::Worker), 1));
    let mut h = History::default();
    let mut jobs = BTreeSet::new();
    let mut actions = BTreeSet::new();
    let (mut workers, mut refusals, mut drags) = (0, 0, 0);
    let steps = case.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().unwrap();
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let cell = at(step.get("x").unwrap().as_int().unwrap());
        actions.insert(op);
        let mut denied = None;
        match (op, args) {
            ("to", [Int(x), Bool(fresh)]) => {
                assert_eq!(at(*x), cell, "{title}");
                denied = h.stroke_to(&mut w, &tools, cell, false, *fresh);
                drags += usize::from(!*fresh);
                refusals += usize::from(denied.is_some());
            }
            ("turn", [Int(x)]) => {
                assert_eq!(at(*x), cell, "{title}");
                assert!(h.turn(&mut w, cell), "{title}");
            }
            ("finish", []) => assert!(!h.finish(&w), "{title}"),
            ("cancel", []) => assert!(!h.cancel(&mut w), "{title}"),
            ("undo", []) => assert!(h.undo(&mut w), "{title}"),
            ("redo", []) => assert!(h.redo(&mut w), "{title}"),
            _ => panic!("Неизвестная команда, {title}"),
        }
        assert_eq!(w.bag.slots, bag, "{title}, рюкзак");
        assert_eq!(w.buildings.len(), count, "{title}, постройки");
        workers = (0..count).filter_map(|j| w.workplace(j)?.worker).count();
        let index = w.building_at(cell);
        // У ящика и прилавка есть помощники, но сама постройка в Godot не Workplace.
        let place = index.and_then(|j| match w.buildings[j].kind {
            Machine::OrderBox | Machine::Stall => None,
            _ => w.workplace(j),
        });
        let (name, spot) = match place.and_then(|p| Some((p.worker?, p.stand.at))) {
            Some((worker, spot)) => {
                jobs.insert(w.buildings[index.unwrap()].kind.key());
                (worker.nick(), spot)
            }
            None => ("", Vec2::default()),
        };
        for (key, value) in [
            ("denied", denied.unwrap_or("").into()),
            ("click", w.worker_click_word(cell).into()),
            ("name", name.into()),
            ("spot", spot.into()),
            ("state", Int(place.map_or(-1, |p| p.duty as i64))),
            ("workers", Int(workers as i64)),
            ("undo", Int(h.undo_len() as i64)),
            ("redo", Int(h.redo_len() as i64)),
            ("strokes", Int(h.strokes as i64)),
            ("painted", Int(h.painted as i64)),
            ("erased", Int(h.erased as i64)),
        ] {
            assert_eq!(step.get(key), Some(&value), "{title}, {key}");
        }
        let expected = step.get("save").unwrap();
        if let Some(j) = index {
            let file = w.save();
            let actual = &file.list("machines")[j];
            // Rust опускает пустое поле выдачи новой постройки.
            let empty = Variant::Dictionary(Default::default());
            let missing = usize::from(actual.get("output").is_none());
            let fields = &expected.as_dictionary().unwrap().0;
            assert_eq!(
                actual.as_dictionary().unwrap().0.len() + missing,
                fields.len(),
                "{title}"
            );
            for (key, value) in fields {
                let key = key.as_str().unwrap();
                let got = actual
                    .get(key)
                    .or_else(|| (key == "output").then_some(&empty));
                assert_eq!(got, Some(value), "{title}, запись {key}");
            }
        } else {
            assert!(expected.as_dictionary().unwrap().0.is_empty(), "{title}");
        }
    }
    assert_eq!(
        (actions.len(), jobs.len(), workers),
        (6, 6, WORKERS_PER_WORLD as usize)
    );
    assert!(
        drags > 0 && refusals >= 7,
        "Нужны удержание и отказы на пределе"
    );
    println!(
        "Кисть работника совпала — шагов {}, работников {workers}, отказов {refusals}",
        steps.len()
    );
}
