//! Блок «Старт» по tools/editor_start_reference.gd. Проверяем место до нажатия,
//! метку, точку появления и историю — после каждого действия.
use mur_glitch_core::{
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

    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_start.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_start_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let steps = dump.as_array().expect("Ожидался массив шагов");
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = world.open_editor_tools(&palette);
    tools.pick(&palette, Brush::Start);
    let mut history = History::default();
    let mut done = BTreeSet::new();
    let (mut fits, mut blocked, mut picked, mut denied) = (0, 0, 0, 0);
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut probe = |x: i64, y: i64| {
            let at = cell(x, y);
            let free = world.start_fits(at);
            assert_eq!(step.get("fits"), Some(&Bool(free)), "{title}, fits");
            if free {
                fits += 1;
            } else {
                blocked += 1;
            }
            at
        };
        match (op, args) {
            ("tile", [Int(x), Int(y), Int(id)]) => {
                let at = cell(*x, *y);
                world.set_tile(at.x, at.y, u8::try_from(*id).unwrap());
            }
            ("to", [Int(x), Int(y), Int(size), Bool(erase), Bool(fresh)]) => {
                let at = probe(*x, *y);
                tools.step_size((size - tools.size()) / 2);
                assert_eq!(tools.size(), *size, "{title}: размер кисти");
                let reason = history.stroke_to(&mut world, &tools, at, *erase, *fresh);
                if reason.is_some() {
                    denied += 1;
                }
                assert_eq!(
                    step.get("denied").and_then(Variant::as_str),
                    Some(reason.unwrap_or_default()),
                    "{title}, отказ"
                );
            }
            ("pipette", [Int(x), Int(y)]) => {
                let at = probe(*x, *y);
                let brush = world.pipette(at, &palette).unwrap();
                if brush == Some(Brush::Start) {
                    picked += 1;
                }
                let pair = brush.map_or_else(|| Variant::Array(vec![]), Brush::pair);
                assert_eq!(step.get("brush"), Some(&pair), "{title}, пипетка");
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
        let start = world.start_cell().map_or([-1, -1], |c| [c.x, c.y]);
        for (key, value) in [
            ("start", Variant::Vector2i(start)),
            ("spawn", world.spawn.into()),
            ("camp", world.camp_spawn().into()),
            ("undo", Int(history.undo_len() as i64)),
            ("redo", Int(history.redo_len() as i64)),
            ("strokes", Int(history.strokes as i64)),
            ("painted", Int(history.painted as i64)),
            ("erased", Int(history.erased as i64)),
        ] {
            assert_eq!(step.get(key), Some(&value), "{title}, {key}");
        }
    }
    for op in ["tile", "to", "pipette", "finish", "cancel", "undo", "redo"] {
        assert!(done.contains(op), "Не проверена команда {op}");
    }
    assert!(fits > 0 && blocked > 0 && picked > 0 && denied > 0);
    assert_eq!(world.start_cell(), None);
    assert_eq!(world.spawn, world.camp_spawn());
    println!(
        "Старт: шагов {}, подходящих клеток {fits}, неподходящих {blocked}, \
         отказов {denied}, выбрано пипеткой {picked}",
        steps.len()
    );
}

fn cell(x: i64, y: i64) -> Cell {
    Cell {
        x: i32::try_from(x).unwrap(),
        y: i32::try_from(y).unwrap(),
    }
}
