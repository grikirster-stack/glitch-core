//! Посадки мастерской по tools/editor_plants_reference.gd. Сравниваем растения
//! по порядку, включая стёртые: отмена возвращает им прежний номер и плоды.
use mur_glitch_core::{
    catalog::Item,
    editor::{
        palette::{Brush, Palette},
        stroke::History,
    },
    godot::Variant,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

fn main() {
    use Variant::{Bool, Int};

    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_plants.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_plants_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let seed = dump.get("seed").unwrap().as_int().unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(seed, Biome::Meadow, player, 1);
    // У сеятеля ДНК уже учитывает окрас котика.
    world.sower.dna = dump.int("dna", 0);
    world.sower.nick = dump.text("nick", "").into();
    let first = world.plants.len();
    let bag = world.bag.slots;
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = world.open_editor_tools(&palette);
    let mut history = History::default();
    let mut done = BTreeSet::new();
    let (mut refusals, mut dna_seed) = (0, false);
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut denied = None;
        match (op, args) {
            ("tile", [Int(x), Int(y), Int(id)]) => {
                let at = cell(*x, *y);
                world.set_tile(at.x, at.y, u8::try_from(*id).unwrap());
            }
            ("to", [Int(x), Int(y), Int(id), Bool(dna), Int(size), Bool(erase), Bool(fresh)]) => {
                let item = Item(u16::try_from(*id).unwrap());
                let brush = if *dna {
                    Brush::SeedDna(item)
                } else {
                    Brush::Item(item)
                };
                tools.pick(&palette, brush);
                tools.step_size((size - tools.size()) / 2);
                assert_eq!(tools.brush(), Some(brush), "{title}, кисть");
                assert_eq!(tools.size(), *size, "{title}, размер");
                let before = world.plants.len();
                denied = history.stroke_to(&mut world, &tools, cell(*x, *y), *erase, *fresh);
                dna_seed |= *dna && world.plants.len() > before;
            }
            ("fruit", [Int(index), Int(fruit)]) => {
                let plant = &mut world.plants[first + usize::try_from(*index).unwrap()];
                plant.fruit = u8::try_from(*fruit).unwrap();
            }
            ("finish", []) => {
                history.finish(&world);
            }
            ("cancel", []) => {
                history.cancel(&mut world);
            }
            ("undo", []) => {
                history.undo(&mut world);
            }
            ("redo", []) => {
                history.redo(&mut world);
            }
            _ => panic!("{title}: неизвестная команда или аргументы"),
        }
        done.insert(op);
        if denied.is_some() {
            refusals += 1;
        }
        assert_eq!(world.bag.slots, bag, "{title}, вещи в рюкзаке");
        for (key, actual) in [
            ("undo", Int(history.undo_len() as i64)),
            ("redo", Int(history.redo_len() as i64)),
            ("strokes", Int(history.strokes as i64)),
            ("painted", Int(history.painted as i64)),
            ("erased", Int(history.erased as i64)),
            ("denied", denied.unwrap_or_default().into()),
        ] {
            assert_eq!(step.get(key), Some(&actual), "{title}, {key}");
        }
        let expected = step.get("plants").unwrap().as_array().unwrap();
        let plants = &world.plants[first..];
        assert_eq!(plants.len(), expected.len(), "{title}, число растений");
        for (n, (plant, row)) in plants.iter().zip(expected).enumerate() {
            let actual = [
                Variant::from(plant.kind.breed().name),
                plant.ground.x.into(),
                plant.ground.y.into(),
                plant.born.into(),
                plant.alive.into(),
                plant.fruit.into(),
                plant.dna.into(),
                plant.by.as_str().into(),
            ];
            assert_eq!(
                actual.as_slice(),
                row.as_array().unwrap(),
                "{title}, растение {n}"
            );
        }
    }
    for op in ["tile", "to", "fruit", "finish", "cancel", "undo", "redo"] {
        assert!(done.contains(op), "Не проверена команда {op}");
    }
    assert!(dna_seed && refusals > 0 && history.painted > 0 && history.erased > 0);
    println!(
        "Посадки в мастерской: шагов {}, растений {}, стёрто {}, отказов {refusals}",
        steps.len(),
        world.plants.len() - first,
        history.erased
    );
}

fn cell(x: i64, y: i64) -> Cell {
    Cell {
        x: i32::try_from(x).unwrap(),
        y: i32::try_from(y).unwrap(),
    }
}
