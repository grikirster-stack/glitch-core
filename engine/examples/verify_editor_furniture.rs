//! Карандаш с постройкой по tools/editor_furniture_reference.gd.
//! После каждого движения сравниваем ряд, включая вещи в сундуке и повороты.
use mur_glitch_core::{
    catalog::Item,
    editor::{
        palette::{Brush, Palette},
        stroke::History,
    },
    godot::Variant,
    inventory::{stow, Stack},
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл editor_furniture.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let dump = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let runs = dump.as_array().unwrap();
    let seeds = [31337, 4242, 12345];
    assert_eq!(runs.len(), seeds.len());
    for (run, seed) in runs.iter().zip(seeds) {
        assert_eq!(run.get("seed").unwrap().as_int(), Some(seed));
        check_world(run, seed);
    }
}

fn check_world(dump: &Variant, seed: i64) {
    use Variant::{Bool, Int};
    let y = i32::try_from(dump.get("y").unwrap().as_int().unwrap()).unwrap();
    let at = |x: i64| Cell {
        x: i32::try_from(x).unwrap(),
        y,
    };
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(seed, Biome::Meadow, player, 1);
    let before = world.buildings.len();
    let bag = world.bag.slots;
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = world.open_editor_tools(&palette);
    let mut history = History::default();
    let mut seen = BTreeSet::new();
    let mut turns = 0;
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Сид {seed}, шаг {i}, {op} {args:?}");
        match (op, args) {
            ("to", [Int(id), Int(x), Int(size), Bool(erase), Bool(fresh)]) => {
                let brush = Brush::Item(Item(u16::try_from(*id).unwrap()));
                tools.pick(&palette, brush);
                tools.step_size((size - tools.size()) / 2);
                assert_eq!(tools.brush(), Some(brush), "{title}, кисть");
                assert_eq!(tools.size(), *size, "{title}, размер");
                history.stroke_to(&mut world, &tools, at(*x), *erase, *fresh);
            }
            ("turn", [Int(x)]) => {
                let turned = history.turn(&mut world, at(*x));
                assert_eq!(step.get("turned"), Some(&Bool(turned)), "{title}");
                turns += usize::from(turned);
            }
            ("put", [Int(x), Int(id), Int(count)]) => {
                let index = world.building_at(at(*x)).expect("Пропал сундук");
                let chest = world.buildings[index].chest.as_mut().unwrap();
                let item = Item(u16::try_from(*id).unwrap());
                let stack = Stack::new(item, u32::try_from(*count).unwrap());
                assert!(stow(&world.catalog, &mut chest.slots, stack).is_empty());
            }
            ("tile", [Int(x), Int(tile)]) => {
                world.set_tile(at(*x).x, y, u8::try_from(*tile).unwrap());
            }
            ("water", [Int(x), Int(level)]) => {
                world
                    .cells
                    .set_water(at(*x).x, y, u8::try_from(*level).unwrap());
            }
            ("lava", [Int(x), Int(level)]) => {
                world
                    .cells
                    .set_lava(at(*x).x, y, u8::try_from(*level).unwrap());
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
        assert_eq!(world.bag.slots, bag, "{title}, рюкзак");
        assert_eq!(world.beams.placed().len(), world.buildings.len(), "{title}");
        let machines = step.list("machines");
        assert_eq!(world.buildings.len(), before + machines.len(), "{title}");
        let file = world.save();
        assert!(file.list("items").is_empty(), "{title}, выпали вещи");
        for expected in machines {
            seen.insert(expected.text("kind", ""));
            check_machine(file.list("machines"), expected, &title);
        }
        let start = y as usize * WIDTH;
        for (key, layer) in [
            ("tiles", world.cells.tiles()),
            ("fluid", world.cells.water()),
            ("lava", world.cells.lava()),
        ] {
            let row = step.get(key).and_then(Variant::as_bytes).expect(key);
            assert_eq!(&layer[start..start + row.len()], row, "{title}, {key}");
        }
        for (key, value) in [
            ("undo", history.undo_len() as u64),
            ("redo", history.redo_len() as u64),
            ("strokes", history.strokes),
            ("painted", history.painted),
            ("erased", history.erased),
        ] {
            assert_eq!(step.get(key), Some(&Int(value as i64)), "{title}, {key}");
        }
    }
    for kind in ["Chest", "CatBed", "Mirror", "Prism", "Mixer", "Lever"] {
        assert!(seen.contains(kind), "Не поставили {kind}");
    }
    assert!(history.erased > 0 && turns > 0);
    println!(
        "Постройки, сид {seed}: шагов {}, поставлено {}, стёрто {}, поворотов {turns}",
        steps.len(),
        history.painted,
        history.erased
    );
}

fn check_machine(machines: &[Variant], expected: &Variant, title: &str) {
    let cell = expected.get("cell").unwrap();
    let mut here = machines.iter().filter(|m| m.get("cell") == Some(cell));
    let actual = here
        .next()
        .unwrap_or_else(|| panic!("{title}, нет постройки в {cell:?}"));
    assert!(here.next().is_none(), "{title}, две постройки в {cell:?}");
    // У новой постройки Rust может опускать пустой словарь выдачи.
    let empty = Variant::Dictionary(Default::default());
    let missing = usize::from(actual.get("output").is_none());
    let fields = &expected.as_dictionary().unwrap().0;
    let count = actual.as_dictionary().unwrap().0.len() + missing;
    assert_eq!(count, fields.len(), "{title}, поля постройки в {cell:?}");
    for (key, value) in fields {
        let key = key.as_str().unwrap();
        let field = actual
            .get(key)
            .or_else(|| (key == "output").then_some(&empty));
        assert_eq!(field, Some(value), "{title}, {cell:?}, {key}");
    }
}
