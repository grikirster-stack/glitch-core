//! Вставки набросков по tools/editor_paste_reference.gd. Сравниваем и зеркала
//! в памяти, и каждый шаг редактора в мире, открытом из сохранения Godot.
use mur_glitch_core::{
    catalog::Item,
    editor::{sketches::mirror, stroke::History},
    godot::Variant,
    inventory::{stow, Stack},
    legacy_save::LegacySave,
    skills::Skills,
    terrain::WIDTH,
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const W: usize = 36;
const H: usize = 28;

fn cell(v: &Variant) -> Cell {
    let &Variant::Vector2i([x, y]) = v else {
        panic!("Не клетка: {v:?}");
    };
    Cell { x, y }
}

fn inside(Cell { x, y }: Cell) -> bool {
    (x as usize) < W && (y as usize) < H
}

fn main() {
    use Variant::{Bool, Int};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_paste.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_paste_reference.gd");
    let dump = Variant::decode(&file).expect("Не удалось прочитать эталон");
    assert_eq!(dump.int("seed", -1), 31337);
    assert_eq!(dump.int("width", -1), W as i64);
    assert_eq!(dump.int("height", -1), H as i64);
    let sketches = dump.list("sketches");
    let expected = dump.list("mirrors");
    assert!(!sketches.is_empty());
    assert_eq!(expected.len(), sketches.len());
    let mirrors: Vec<_> = sketches.iter().map(mirror).collect();
    for (i, (godot, rust)) in expected.iter().zip(&mirrors).enumerate() {
        compare(&format!("Зеркало {i}"), godot, rust);
    }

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
    let outside = world.buildings.iter().filter(|b| !inside(b.cell)).count();
    let bag = world.bag.slots;
    let mut history = History::default();
    let mut seen = BTreeSet::new();
    let (mut undos, mut redos, mut puts) = (0, 0, 0);
    let (mut flipped, mut normal, mut skipped) = (0, 0, 0);
    let mut notes = BTreeSet::new();
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut n = 0;
        match (op, args) {
            ("open", []) if i == 0 => {}
            ("paste", [Int(index), at, Bool(flip)]) => {
                let index = usize::try_from(*index).unwrap();
                let sketch = if *flip {
                    flipped += 1;
                    &mirrors[index]
                } else {
                    normal += 1;
                    &sketches[index]
                };
                n = history
                    .place_sketch(&mut world, sketch, cell(at))
                    .unwrap_or_else(|why| panic!("{title}: {why}"));
                skipped += usize::from(n == 0);
                let actual = Variant::from_iter(history.sketch_notes().iter().copied());
                assert_eq!(step.get("notes"), Some(&actual), "{title}, уведомления");
                notes.extend(history.sketch_notes().iter().copied());
            }
            ("put", [at, Int(id), Int(count)]) => {
                let index = world.building_at(cell(at)).expect("Пропал сундук");
                let chest = world.buildings[index].chest.as_mut().unwrap();
                let item = Item(u16::try_from(*id).unwrap());
                let stack = Stack::new(item, u32::try_from(*count).unwrap());
                assert!(stow(&world.catalog, &mut chest.slots, stack).is_empty());
                puts += 1;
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
            ("placed", history.sketches_placed),
        ] {
            assert_eq!(step.get(key), Some(&Int(value as i64)), "{title}, {key}");
        }
        assert_eq!(world.bag.slots, bag, "{title}, рюкзак");
        check_layers(&world, step, &title);
        check_marks(&world, step, &title);
        check_machines(&world, outside, step, &title);
        check_plants(&world, first, step, &title);
        for m in step.list("machines") {
            seen.insert(m.text("kind", ""));
        }
    }
    for kind in ["Chest", "Mirror", "Lever"] {
        assert!(seen.contains(kind), "Не поставили {kind}");
    }
    assert!(normal > 0 && flipped > 0 && skipped > 0);
    assert!(undos > 0 && redos > 0 && puts > 0);
    assert!(notes.len() >= 2, "Нужны защита тайника и отказ в посадке");
    assert!(world.plants.len() > first, "Нужна успешная посадка");
    println!(
        "Набросков {}, шагов {}, обычных вставок {normal}, зеркальных {flipped}, \
         без изменений {skipped}, отмен {undos}, повторов {redos}",
        sketches.len(),
        steps.len()
    );
}

fn check_marks(world: &GameWorld, step: &Variant, title: &str) {
    let start = world.start_cell().unwrap_or(Cell { x: -1, y: -1 });
    assert_eq!(step.get("start"), Some(&Variant::from(start)), "{title}");
    let mut terminals: Vec<_> = world
        .land
        .terminals
        .iter()
        .map(|t| t.cell)
        .filter(|&c| inside(c))
        .collect();
    terminals.sort_unstable_by_key(|c| (c.y, c.x));
    let actual = Variant::from_iter(terminals);
    assert_eq!(step.get("terminals"), Some(&actual), "{title}, терминалы");
}

fn check_machines(world: &GameWorld, outside: usize, step: &Variant, title: &str) {
    let expected = step.get("machines").unwrap().as_array().unwrap();
    assert_eq!(world.beams.placed().len(), world.buildings.len(), "{title}");
    assert_eq!(world.buildings.len(), outside + expected.len(), "{title}");
    let file = world.save();
    assert!(file.list("items").is_empty(), "{title}, выпали вещи");
    let mut actual: Vec<_> = file
        .list("machines")
        .iter()
        .filter(|m| inside(cell(m.get("cell").unwrap())))
        .cloned()
        .collect();
    actual.sort_unstable_by_key(|m| {
        let Cell { x, y } = cell(m.get("cell").unwrap());
        (y, x)
    });
    assert_eq!(actual.len(), expected.len(), "{title}, число построек");
    for (i, (godot, rust)) in expected.iter().zip(&mut actual).enumerate() {
        // Память лучей в Godot добавляет Save.gather уже после save_state.
        // В файле Rust у новой машины может не быть пустого словаря выдачи.
        rust.set_or_drop("beam_memory", None::<Variant>);
        if rust.get("output").is_none() {
            rust.set("output", Variant::Dictionary(Default::default()));
        }
        compare(&format!("{title}, постройка {i}"), godot, rust);
    }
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

/// Порядок в массивах важен. В словарях сверяем и состав ключей, и все значения.
fn compare(path: &str, godot: &Variant, rust: &Variant) {
    match (godot, rust) {
        (Variant::Dictionary(a), Variant::Dictionary(b)) => {
            assert_eq!(a.0.len(), b.0.len(), "{path}: число полей");
            for (key, value) in &a.0 {
                let (_, other) =
                    b.0.iter()
                        .find(|(k, _)| k == key)
                        .unwrap_or_else(|| panic!("{path}: нет поля {key:?}"));
                compare(&format!("{path}.{key:?}"), value, other);
            }
        }
        (Variant::Array(a), Variant::Array(b)) => {
            assert_eq!(a.len(), b.len(), "{path}: длина массива");
            for (i, (value, other)) in a.iter().zip(b).enumerate() {
                compare(&format!("{path}[{i}]"), value, other);
            }
        }
        (Variant::PackedByteArray(a), Variant::PackedByteArray(b)) => {
            assert_eq!(a.len(), b.len(), "{path}: число байтов");
            if let Some(i) = a.iter().zip(b).position(|(x, y)| x != y) {
                panic!("{path}[{i}]: Godot {}, Rust {}", a[i], b[i]);
            }
        }
        _ => assert_eq!(godot, rust, "{path}"),
    }
}
