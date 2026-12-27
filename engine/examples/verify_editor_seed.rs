//! Проходы Сеятеля по tools/editor_seed_reference.gd. Сверяем в том числе
//! расход случайных чисел у края мира, на пустых местах и после отмены.
use mur_glitch_core::{
    editor::{
        palette::{Brush, Palette, Tool, Tools},
        stroke::History,
    },
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::WIDTH,
    world::{GameWorld, Player},
    worldgen::Cell,
};

const W: usize = 36;
const H: usize = 28;

fn cell(v: &Variant) -> Cell {
    let &Variant::Vector2i([x, y]) = v else {
        panic!("Не клетка: {v:?}");
    };
    Cell { x, y }
}

fn main() {
    use Variant::{Bool, Int};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_seed.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_seed_reference.gd");
    let dump = Variant::decode(&file).expect("Не удалось прочитать эталон");
    assert_eq!(dump.int("seed", -1), 31337);
    assert_eq!(dump.int("width", -1), W as i64);
    assert_eq!(dump.int("height", -1), H as i64);
    let save = LegacySave::read(dump.get("save").unwrap().as_bytes().unwrap()).unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).expect("Не удалось открыть карту Godot");
    assert!(world.is_workshop());
    let first = world.plants.len();
    assert_eq!(dump.int("first", -1), first as i64);
    world.sower.dna = dump.int("dna", 0);
    world.sower.nick = dump.text("nick", "").into();
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.set_tool(Tool::Seed as i64);
    let mut history = History::default();
    let (mut passes, mut refusals, mut undos, mut redos, mut cancels) = (0, 0, 0, 0, 0);
    let mut densities = [false; 3];
    let mut sizes = [false; 5];
    let bag = world.bag.slots;
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut n = 0;
        let mut denied = None;
        let mut note = String::new();
        match (op, args) {
            ("open", []) if i == 0 => {}
            ("sow", [pair, at, Int(size), Bool(remove)]) => {
                let mut saved = Variant::Nil;
                tools.write(&mut saved);
                saved.set("quick", vec![pair.clone()]);
                tools = Tools::open(&palette, &saved);
                tools.step_size((*size - tools.size()) / 2);
                assert_eq!(tools.size(), *size, "{title}, размер");
                let brush = tools
                    .brush()
                    .map_or_else(|| Variant::Array(vec![]), Brush::pair);
                assert_eq!(&brush, pair, "{title}, кисть");
                sizes[*size as usize / 2] = true;
                densities[tools.density()] = true;
                (n, denied) = history.sow(&mut world, &tools, cell(at), *remove);
                passes += 1;
                refusals += usize::from(denied.is_some());
            }
            ("density", []) => {
                tools.set_tool(Tool::Seed as i64);
                note = format!("Сеятель сеет {}.", tools.density_name());
            }
            ("finish", []) => {
                history.finish(&world);
            }
            ("cancel", []) => {
                history.cancel(&mut world);
                cancels += 1;
            }
            ("undo", []) => {
                assert!(history.undo(&mut world), "{title}");
                undos += 1;
            }
            ("redo", []) => {
                assert!(history.redo(&mut world), "{title}");
                redos += 1;
            }
            _ => panic!("Неизвестная команда, {title}"),
        }
        for (key, value) in [
            ("n", n as u64),
            ("undo", history.undo_len() as u64),
            ("redo", history.redo_len() as u64),
            ("strokes", history.strokes),
            ("painted", history.painted),
            ("erased", history.erased),
            ("seeded", history.seeded),
            ("density", tools.density() as u64),
        ] {
            assert_eq!(step.get(key), Some(&Int(value as i64)), "{title}, {key}");
        }
        assert_eq!(
            step.get("rng"),
            Some(&Int(history.sow_state())),
            "{title}, генератор"
        );
        assert_eq!(
            step.text("denied", "?"),
            denied.unwrap_or(""),
            "{title}, отказ"
        );
        assert_eq!(step.text("note", "?"), note, "{title}, густота");
        assert_eq!(world.bag.slots, bag, "{title}, рюкзак");
        let tiles = step.get("tiles").and_then(Variant::as_bytes).unwrap();
        assert_eq!(tiles.len(), W * H);
        for (i, &tile) in tiles.iter().enumerate() {
            let (x, y) = (i % W, i / W);
            assert_eq!(
                world.cells.tiles()[y * WIDTH + x],
                tile,
                "{title}, блок ({x}, {y})"
            );
        }
        check_plants(&world, first, step, &title);
    }
    assert!(sizes.into_iter().all(|v| v) && densities.into_iter().all(|v| v));
    assert!(refusals > 0 && undos > 0 && redos > 0 && cancels > 0);
    assert!(history.seeded > 0 && history.erased > 0 && world.plants.len() > first);
    println!("Шагов {}, проходов {passes}, посеяно {}, растений {}, отказов {refusals}, отмен {undos}, повторов {redos}, прервано {cancels}", steps.len(), history.seeded, world.plants.len()-first);
}

fn check_plants(world: &GameWorld, first: usize, step: &Variant, title: &str) {
    let plants = &world.plants[first..];
    let expected = step.get("plants").unwrap().as_array().unwrap();
    assert_eq!(plants.len(), expected.len(), "{title}, число растений");
    for (i, (plant, row)) in plants.iter().zip(expected).enumerate() {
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
            "{title}, растение {i}"
        );
    }
}
