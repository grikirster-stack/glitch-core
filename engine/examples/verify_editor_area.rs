//! Рамка мастерской по tools/editor_area_reference.gd. Каждый шаг меняет тот же мир.
use mur_glitch_core::{
    editor::{
        palette::{Brush, Palette, Sketch, Tool, Tools},
        stroke::{
            area::{area_rect, fill_denial},
            History,
        },
    },
    godot::Variant,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Player},
    worldgen::Cell,
};

const W: usize = 32;
const H: usize = 28;

fn cell(v: &Variant) -> Cell {
    let &Variant::Vector2i([x, y]) = v else {
        panic!("Не клетка: {v:?}");
    };
    Cell { x, y }
}

fn main() {
    use Variant::{Bool, Int};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_area.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_area_reference.gd");
    let dump = Variant::decode(&file).expect("Не удалось прочитать эталон");
    let seed = dump.int("seed", -1);
    assert_eq!(seed, 31337);
    assert_eq!(dump.int("width", -1), W as i64);
    assert_eq!(dump.int("height", -1), H as i64);
    let rects = dump.list("rects");
    assert_eq!(rects.len(), 24, "Двенадцать рамок в обоих направлениях");
    for row in rects {
        let [a, b, pos, size] = row.as_array().unwrap() else {
            panic!("Неверная рамка: {row:?}");
        };
        let Cell { x, y } = cell(pos);
        let Cell { x: w, y: h } = cell(size);
        assert_eq!(area_rect(cell(a), cell(b)), [x, y, w, h], "{a:?} — {b:?}");
    }

    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(seed, Biome::Meadow, player, 1);
    world.sower.dna = dump.get("dna").unwrap().as_int().unwrap();
    world.sower.nick = dump.get("nick").unwrap().as_str().unwrap().into();
    let first = world.plants.len();
    let bag = world.bag.slots;
    let sketch = Sketch {
        id: 7,
        title: "Домик".into(),
    };
    let palette = Palette::new(&world.catalog, vec![sketch]);
    let mut history = History::default();
    let (mut clears, mut undos, mut redos, mut refusals) = (0, 0, 0, 0);
    let mut blocked = Vec::new();
    let (mut capped, mut most) = (false, 0);
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let result = match (op, args) {
            ("area", [pair, a, b, Bool(clear), Bool(touch)]) => {
                let mut saved = Variant::Nil;
                saved.set("quick", vec![pair.clone()]);
                saved.set("tool", Tool::Area as i64);
                let tools = Tools::open(&palette, &saved);
                let brush = tools.brush();
                let pair_back = brush.map_or_else(|| Variant::Array(vec![]), Brush::pair);
                assert_eq!(&pair_back, pair, "{title}, кисть");
                if *clear {
                    clears += 1;
                } else if let Some(why) = fill_denial(brush, *touch) {
                    assert_eq!(why, step.text("denied", ""), "{title}, отказ до заливки");
                    blocked.push((brush, *touch));
                }
                let filled = history.area(&mut world, &tools, cell(a), cell(b), *clear, *touch);
                capped |= !*clear
                    && filled.changed == 200
                    && brush.is_some_and(|b| b.is_machine(&world.catalog));
                Some(filled)
            }
            ("undo", []) => {
                assert!(history.undo(&mut world), "{title}");
                undos += 1;
                None
            }
            ("redo", []) => {
                assert!(history.redo(&mut world), "{title}");
                redos += 1;
                None
            }
            _ => panic!("Неизвестная команда, {title}"),
        };
        let result = result.as_ref();
        let n = result.map_or(0, |r| r.changed);
        let denied = result.map_or("", |r| r.last_deny());
        let note = result.and_then(|r| r.note.as_deref()).unwrap_or("");
        refusals += usize::from(!denied.is_empty());
        for (key, actual) in [
            ("n", Int(n as i64)),
            ("denied", denied.into()),
            ("note", note.into()),
            ("undo", Int(history.undo_len() as i64)),
            ("redo", Int(history.redo_len() as i64)),
            ("strokes", Int(history.strokes as i64)),
            ("painted", Int(history.painted as i64)),
            ("erased", Int(history.erased as i64)),
        ] {
            assert_eq!(step.get(key), Some(&actual), "{title}, {key}");
        }
        assert_eq!(world.bag.slots, bag, "{title}, рюкзак");
        check_layers(&world, step, &title);
        most = most.max(check_machines(&world, step, &title));
        check_plants(&world, first, step, &title);
    }
    for brush in [None, Some(Brush::Start), Some(Brush::Worker)] {
        assert!(
            blocked.iter().any(|&(b, _)| b == brush),
            "Нет отказа для {brush:?}"
        );
    }
    for touch in [false, true] {
        assert!(blocked.contains(&(Some(Brush::Sketch(7)), touch)));
    }
    assert!(clears > 0 && undos > 0 && redos > 0);
    assert!(
        capped && most == 210,
        "Нет заливки 200 построек и дополнения ряда"
    );
    let plants = &world.plants[first..];
    assert!(plants.iter().any(|p| p.dna != 0));
    println!(
        "Рамки совпали — границ {}, шагов {}, очисток {clears}, отказов {refusals}, построек до {most}, растений {}",
        rects.len(), steps.len(), plants.len()
    );
}

fn check_layers(world: &GameWorld, step: &Variant, title: &str) {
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
}

fn check_machines(world: &GameWorld, step: &Variant, title: &str) -> usize {
    let placed = world.beams.placed();
    assert_eq!(world.buildings.len(), placed.len(), "{title}");
    let mut machines = Vec::new();
    for (building, beam) in world.buildings.iter().zip(placed) {
        let Cell { x, y } = building.cell;
        if (x as usize) < W && (y as usize) < H {
            machines.push((y, x, building.kind.key(), beam.dir));
        }
    }
    machines.sort_unstable();
    let expected = step.get("machines").unwrap().as_array().unwrap();
    assert_eq!(machines.len(), expected.len(), "{title}, число построек");
    for ((y, x, kind, dir), row) in machines.into_iter().zip(expected) {
        let actual = [Variant::from(x), y.into(), kind.into(), dir.into()];
        assert_eq!(
            actual.as_slice(),
            row.as_array().unwrap(),
            "{title}, постройка ({x}, {y})"
        );
    }
    expected.len()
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
