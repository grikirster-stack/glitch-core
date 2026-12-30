//! Динамика вулкана по tools/volcano_reference.gd, без шагов героя и других систем.
//! Запуск из корня проекта — python -B tools/engine_check.py volcano
use mur_glitch_core::{
    canvas::{Canvas, Draw},
    godot::Variant,
    skills::Skills,
    terrain::Biome,
    volcanic,
    world::{GameWorld, Pace, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/volcano.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/volcano_reference.gd");
    let dump = Variant::decode(&bytes).expect("Выгрузка не читается");
    let mut seeds = BTreeSet::new();
    let mut frames = 0;
    let mut drops = 0;
    let mut canvas = Canvas::default();
    let mut phases = BTreeSet::new();
    let mut commands = 0;
    for case in dump.as_array().unwrap() {
        let seed = case.int("seed", 0);
        assert!(seeds.insert(seed), "Повтор сида {seed}");
        let player = Player {
            hotbar: 6,
            skills: Skills(0),
            auto_step: false,
        };
        let mut world = GameWorld::new(seed, Biome::Hell, player);
        world.bell_only = true;
        let Some(Variant::Rect2i(area)) = case.get("area") else {
            panic!("Сид {seed}, нет области вулкана");
        };
        let mut eruptions = BTreeSet::new();
        let mut plugged = false;
        for (i, step) in case.list("steps").iter().enumerate() {
            let (op, args) = step.list("op").split_first().unwrap();
            let op = op.as_str().unwrap();
            let at = format!("Сид {seed}, шаг {i}, {op}");
            act(&mut world, op, args);
            check(&world, step, *area, &at);
            if step.get("clock").is_some() {
                phases.insert(world.eruption.phase as u8);
                commands += picture(&mut canvas, &world, step, &at);
            }
            if world.eruption.phase as u8 == 2 {
                eruptions.insert((world.eruption.by_blast, world.clock.pace == Pace::Workshop));
            }
            plugged |= world.volcano_plugged();
            frames += 1;
        }
        assert_eq!(eruptions.len(), 3, "Сид {seed}, извержения {eruptions:?}");
        assert!(
            plugged && !world.eruption.alive,
            "Сид {seed}, пробка и разрушение"
        );
        assert!(!world.drops.list.is_empty(), "Сид {seed}, нет добычи");
        drops += world.drops.list.len();
    }
    assert!(seeds.len() >= 2);
    assert_eq!(phases.len(), 4, "Рисунки всех фаз вулкана");
    assert!(commands > 0, "Нет команд рисования");
    println!("Проверено прямоугольников дыма и огня — {commands}");
    println!(
        "Вулканы совпали — сидов {}, шагов {frames}, кучек добычи {drops}",
        seeds.len()
    );
}

fn picture(canvas: &mut Canvas, world: &GameWorld, step: &Variant, at: &str) -> usize {
    near(step, "clock", world.eruption.clock, at);
    let mut count = 0;
    for layer in ["smoke", "fire", "calm"] {
        canvas.clear();
        if layer == "smoke" {
            volcanic::smoke(canvas, world);
        } else {
            volcanic::fire(canvas, world, layer == "calm");
        }
        let Some(Variant::PackedFloat32Array(saved)) = step.get(layer) else {
            panic!("{at}, нет рисунка {layer}");
        };
        assert_eq!(
            canvas.list.len() * 8,
            saved.len(),
            "{at}, объём рисунка {layer}"
        );
        for (i, (draw, expected)) in canvas.list.iter().zip(saved.chunks_exact(8)).enumerate() {
            let Draw::Rect(r, c) = draw else {
                panic!("{at}, {layer}, вместо прямоугольника {i} пришло {draw:?}");
            };
            let actual = [r.x, r.y, r.w, r.h, c.r, c.g, c.b, c.a];
            assert_eq!(
                actual.as_slice(),
                expected,
                "{at}, {layer}, прямоугольник {i}"
            );
        }
        count += canvas.list.len();
    }
    count
}

fn act(world: &mut GameWorld, op: &str, args: &[Variant]) {
    use Variant::{Array, Bool, Float, Int, Vector2i};
    match (op, args) {
        ("tick", [Float(dt), Int(day), Float(time), Bool(creative), Bool(editing)]) => {
            world.clock.day = *day;
            world.clock.time = *time;
            world.clock.pace = if *creative {
                Pace::Workshop
            } else {
                Pace::Game
            };
            world.step_volcano(*dt, *editing);
        }
        ("blast", [Vector2i([x, y]), Int(r), Bool(atomic)]) => {
            world.volcano_blast(Cell { x: *x, y: *y }, *r as i32, *atomic);
        }
        ("tiles", [Array(cells), Int(tile)]) => {
            for c in cells {
                let Vector2i([x, y]) = *c else {
                    panic!("Клетка {c:?}")
                };
                world.set_tile(x, y, *tile as u8);
            }
        }
        ("lava", [Vector2i([x, y]), Int(level)]) => world.cells.set_lava(*x, *y, *level as u8),
        _ => panic!("Неизвестный шаг {op} {args:?}"),
    }
}

fn check(world: &GameWorld, step: &Variant, area: [i32; 4], at: &str) {
    let v = &world.eruption;
    let phase = v.phase as u8;
    for (name, value) in [
        ("alive", v.alive),
        ("standing", world.volcano_standing()),
        ("plugged", world.volcano_plugged()),
        ("blast", v.by_blast),
    ] {
        assert_eq!(step.get(name), Some(&Variant::Bool(value)), "{at}, {name}");
    }
    assert_eq!(step.int("phase", -1), i64::from(phase), "{at}, фаза");
    assert_eq!(step.int("key", -1), i64::from(v.key), "{at}, ключ");
    near(step, "heat", v.heat(), at);
    if v.key != 0 {
        near(step, "age", v.age, at);
    }
    if matches!(phase, 2 | 3) {
        assert_eq!(step.int("mouth", -1), i64::from(v.mouth_y), "{at}, жерло");
        for side in 0..2 {
            let Variant::PackedInt32Array(rows) = &step.list("flows")[side] else {
                panic!("{at}, нет потока {side}");
            };
            assert_eq!(rows, &v.flows[side], "{at}, русло {side}");
            assert_eq!(
                step.list("lengths")[side].as_int(),
                Some(v.flow_len(side) as i64),
                "{at}, длина потока {side}"
            );
        }
    }
    let rocks = step.list("rocks");
    assert_eq!(rocks.len(), v.rocks.len(), "{at}, число камней");
    for (i, (rock, saved)) in v.rocks.iter().zip(rocks).enumerate() {
        let title = format!("{at}, камень {i}");
        assert_eq!(saved.int("x", -1), i64::from(rock.x), "{title}, столбец");
        assert_eq!(saved.int("y", -2), i64::from(rock.y), "{title}, ряд");
        assert_eq!(
            saved.get("down"),
            Some(&Variant::Bool(rock.down)),
            "{title}, упал"
        );
        near(saved, "t", rock.t, &title);
        near(saved, "tall", rock.tall, &title);
        let loot = saved.list("loot");
        let expected = match loot {
            [] => None,
            [id, n] => Some((id.as_int().unwrap(), n.as_int().unwrap())),
            _ => panic!("{title}, добыча {loot:?}"),
        };
        assert_eq!(
            expected,
            rock.loot.map(|(item, n)| (i64::from(item.0), i64::from(n))),
            "{title}, добыча"
        );
    }
    let drops = step.list("drops");
    assert_eq!(drops.len(), world.drops.list.len(), "{at}, кучки добычи");
    for (i, (drop, saved)) in world.drops.list.iter().zip(drops).enumerate() {
        let actual: [Variant; 3] = [
            drop.stack.item.0.into(),
            i64::from(drop.stack.count).into(),
            drop.position.into(),
        ];
        assert_eq!(
            saved.as_array(),
            Some(actual.as_slice()),
            "{at}, добыча {i}"
        );
    }
    check_ground(world, step, area, at);
}

fn near(record: &Variant, key: &str, value: f64, at: &str) {
    let expected = record.float(key, f64::NAN);
    assert!(
        (value - expected).abs() < 1e-8,
        "{at}, {key} в Godot {expected}, в Rust {value}"
    );
}

fn check_ground(world: &GameWorld, step: &Variant, [left, top, w, h]: [i32; 4], at: &str) {
    let layer = |key| step.get(key).and_then(Variant::as_bytes).unwrap();
    let (tiles, lava, hot) = (layer("tiles"), layer("lava"), layer("hot"));
    let count = (w * h) as usize;
    assert_eq!(tiles.len(), count);
    assert_eq!(lava.len(), count);
    assert_eq!(
        hot.len(),
        if world.eruption.phase as u8 == 2 {
            count
        } else {
            0
        }
    );
    for i in 0..count {
        let x = left + i as i32 % w;
        let y = top + i as i32 / w;
        assert_eq!(tiles[i], world.cells.tile(x, y), "{at}, клетка ({x}, {y})");
        assert_eq!(lava[i], world.cells.lava_at(x, y), "{at}, лава ({x}, {y})");
        if !hot.is_empty() {
            assert_eq!(
                hot[i] != 0,
                world.volcano_hot(Cell { x, y }),
                "{at}, жар ({x}, {y})"
            );
        }
    }
}
