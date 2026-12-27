//! Мазки мастерской по tools/editor_strokes_reference.gd. Воспроизводим только
//! нажатия. Слои и история одного мира сверяются после каждого действия.
use mur_glitch_core::{
    editor::{
        palette::{Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const W: usize = 40;
const H: usize = 30;

fn main() {
    use Variant::{Bool, Int};

    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_strokes.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_strokes_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let steps = dump.as_array().expect("Ожидался массив шагов");
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    let palette = Palette::new(&world.catalog, vec![]);
    let mut history = History::default();
    let mut done = BTreeSet::new();
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        if i == 0 {
            assert_eq!(op, "finish", "Сначала нужен снимок пустого поля");
        }
        match (op, args) {
            ("to", [pair, Int(size), Int(x), Int(y), Bool(erase), Bool(fresh)]) => {
                let mut saved = Variant::Nil;
                saved.set("quick", vec![pair.clone()]);
                let mut tools = Tools::open(&palette, &saved);
                tools.step_size((size - 1) / 2);
                assert_eq!(tools.size(), *size, "{title}: размер кисти");
                let cell = Cell {
                    x: i32::try_from(*x).unwrap(),
                    y: i32::try_from(*y).unwrap(),
                };
                history.stroke_to(&mut world, &tools, cell, *erase, *fresh);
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
            ("water" | "lava", [Int(x), Int(y), Int(level)]) => {
                let x = i32::try_from(*x).unwrap();
                let y = i32::try_from(*y).unwrap();
                let level = u8::try_from(*level).unwrap();
                if op == "water" {
                    world.cells.set_water(x, y, level);
                } else {
                    world.cells.set_lava(x, y, level);
                }
            }
            _ => panic!("{title}: неизвестная команда или аргументы"),
        }
        done.insert(op);
        check(&world, &history, step, &title);
    }
    for op in ["to", "finish", "cancel", "undo", "redo", "water", "lava"] {
        assert!(done.contains(op), "Не проверена команда {op}");
    }
    assert!(history.strokes > 0 && history.painted > 0 && history.erased > 0);
    println!(
        "Мастерская: шагов {}, мазков {}, закрашено {}, стёрто {}",
        steps.len(),
        history.strokes,
        history.painted,
        history.erased
    );
}

fn check(world: &GameWorld, history: &History, step: &Variant, title: &str) {
    for (key, layer) in [
        ("tiles", world.cells.tiles()),
        ("fluid", world.cells.water()),
        ("lava", world.cells.lava()),
        ("sheath", world.backs.as_ref()),
    ] {
        let expected = step.get(key).and_then(Variant::as_bytes).expect(key);
        assert_eq!(expected.len(), W * H, "{title}, размер слоя {key}");
        for (i, &value) in expected.iter().enumerate() {
            let (x, y) = (i % W, i / W);
            assert_eq!(layer[y * WIDTH + x], value, "{title}, {key} ({x}, {y})");
        }
    }
    for (key, value) in [
        ("undo", history.undo_len() as u64),
        ("redo", history.redo_len() as u64),
        ("strokes", history.strokes),
        ("painted", history.painted),
        ("erased", history.erased),
    ] {
        assert_eq!(
            step.get(key),
            Some(&Variant::Int(value as i64)),
            "{title}, {key}"
        );
    }
}
