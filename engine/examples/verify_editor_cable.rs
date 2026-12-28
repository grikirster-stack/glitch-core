//! Канатка мастерской по tools/editor_cable_reference.gd. Время между
//! командами не идёт, но вызов кабины меняет её цель и состояние движения.
use mur_glitch_core::{
    catalog::Item,
    editor::{
        palette::{Brush, Palette, Tools},
        sketches::mirror,
        stroke::History,
    },
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::WIDTH,
    world::{GameWorld, Player},
    worldgen::Cell,
};

const W: usize = 64;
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
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_cable.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_cable_reference.gd");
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
    world.begin_editing();
    let outside = world.buildings.iter().filter(|b| !inside(b.cell)).count();
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    let mut history = History::default();
    let sketches = dump.list("sketches");
    let mirrors: Vec<_> = sketches.iter().map(mirror).collect();
    let steps = dump.list("steps");
    let (mut calls, mut cancels, mut undos, mut redos) = (0, 0, 0, 0);
    let mut pastes = [0; 2];
    for (i, step) in steps.iter().enumerate() {
        let (op, args) = step.list("op").split_first().expect("Нет команды");
        let op = op.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut n = 0;
        match (op, args) {
            ("open", []) if i == 0 => {}
            ("to", [Int(id), at, Bool(erase), Bool(fresh)]) => {
                let item = Item(u16::try_from(*id).unwrap());
                assert!(matches!(item, Item::PYLON | Item::GONDOLA), "{title}");
                tools.pick(&palette, Brush::Item(item));
                assert_eq!(tools.brush(), Some(Brush::Item(item)), "{title}");
                assert_eq!(tools.size(), 1);
                let c = cell(at);
                if step.flag("used", false) {
                    assert!(*fresh && !*erase && item == Item::PYLON, "{title}");
                    // При щелчке у уже прибывшей кабины опора молчит.
                    let here = world
                        .cable
                        .cabin_on_line(c)
                        .is_some_and(|cab| cab.stands_at(c));
                    assert!(world.editor_call_pylon(c).is_some() || here, "{title}");
                    calls += 1;
                } else {
                    history.stroke_to(&mut world, &tools, c, *erase, *fresh);
                }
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
            ("area", [Int(id), a, b]) => {
                let item = Item(u16::try_from(*id).unwrap());
                assert!(matches!(item, Item::PYLON | Item::GONDOLA), "{title}");
                tools.pick(&palette, Brush::Item(item));
                n = history
                    .area(&mut world, &tools, cell(a), cell(b), false, false)
                    .changed;
                if item == Item::GONDOLA {
                    assert!(
                        matches!(
                            history.take_lift(),
                            Some(mur_glitch_core::world::Lift::Hung(_))
                        ),
                        "{title}"
                    );
                }
            }
            ("paste", [Int(index), at, Bool(flip)]) => {
                let index = usize::try_from(*index).unwrap();
                let piece = if *flip {
                    &mirrors[index]
                } else {
                    &sketches[index]
                };
                n = history
                    .place_sketch(&mut world, piece, cell(at))
                    .unwrap_or_else(|why| panic!("{title}: {why}"));
                pastes[usize::from(*flip)] += 1;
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
        check_world(&world, outside, step, &title);
    }
    let [normal, flipped] = pastes;
    assert!(normal > 0 && flipped > 0 && calls > 0);
    assert!(undos > 0 && redos > 0 && cancels > 0);
    check_coverage(steps);
    println!(
        "Шагов {}, вызовов у опоры {calls}, обычных вставок {normal}, зеркальных {flipped}, \
         прерванных мазков {cancels}, отмен {undos}, повторов {redos}",
        steps.len()
    );
}

fn check_world(world: &GameWorld, outside: usize, step: &Variant, title: &str) {
    let tiles = step.get("tiles").and_then(Variant::as_bytes).unwrap();
    assert_eq!(tiles.len(), W * H, "{title}");
    for (i, &tile) in tiles.iter().enumerate() {
        let (x, y) = (i % W, i / W);
        assert_eq!(
            world.cells.tiles()[y * WIDTH + x],
            tile,
            "{title}, клетка {x},{y}"
        );
    }
    let file = world.save();
    assert!(file.list("items").is_empty(), "{title}, выпали вещи");
    let expected = step.list("pylons");
    assert_eq!(world.buildings.len(), outside + expected.len(), "{title}");
    assert_eq!(world.beams.placed().len(), world.buildings.len(), "{title}");
    let mut pylons: Vec<_> = file
        .list("machines")
        .iter()
        .filter(|m| inside(cell(m.get("cell").unwrap())))
        .cloned()
        .collect();
    pylons.sort_unstable_by_key(|m| {
        let c = cell(m.get("cell").unwrap());
        (c.y, c.x)
    });
    assert_eq!(pylons.len(), expected.len(), "{title}, число опор");
    for (want, got) in expected.iter().zip(&mut pylons) {
        // Память лучей добавляет Save.gather, пустой выход новая опора может не писать.
        got.set_or_drop("beam_memory", None::<Variant>);
        if got.get("output").is_none() {
            got.set("output", Variant::Dictionary(Default::default()));
        }
        let fields = &want.as_dictionary().unwrap().0;
        assert_eq!(
            got.as_dictionary().unwrap().0.len(),
            fields.len(),
            "{title}, {got:?}"
        );
        for (key, value) in fields {
            let key = key.as_str().unwrap();
            assert_eq!(got.get(key), Some(value), "{title}, опора {key}");
        }
    }
    let rust = file.get("world").unwrap().get("cable").unwrap();
    let godot = step.get("layout").unwrap();
    assert_eq!(
        rust.int("n", -1),
        godot.int("n", -2),
        "{title}, номер следующей кабины"
    );
    assert_eq!(rows(rust, "l"), rows(godot, "l"), "{title}, пролёты");
    assert_eq!(rows(rust, "c"), rows(godot, "c"), "{title}, кабины");
}

// Оба сохранения пишут пролёт от верхней (в одном ряду — левой) опоры.
// Сортируем пролёты по концам, кабины по id. Сверяем всю строку кабины,
// включая долю пути, цель, движение, ожидание и пустой груз.
fn rows<'a>(layout: &'a Variant, key: &str) -> Vec<&'a [Variant]> {
    let list = layout.get(key).unwrap().as_array().unwrap();
    let mut rows: Vec<_> = list.iter().map(|r| r.as_array().unwrap()).collect();
    for row in &rows {
        if key == "c" {
            assert_eq!(row.len(), 11);
            assert!(row[10].as_array().unwrap().is_empty());
        } else {
            assert_eq!(row.len(), 4);
        }
    }
    rows.sort_unstable_by_key(|r| [0usize, 1, 2, 3].map(|i| r[i].as_int().unwrap()));
    rows
}

// В эталоне нужны все три состояния опоры. У неё нет отдельного слова
// над курсором. Воспроизведение самих фраз проверяет клиент.
fn check_coverage(steps: &[Variant]) {
    assert!(steps
        .iter()
        .all(|s| s.get("word").and_then(Variant::as_str) == Some("")));
    for hint in ["Опора без каната", "Канат готов", "позвать гондолу"]
    {
        assert!(
            steps.iter().any(|s| s.text("hint", "").contains(hint)),
            "{hint}"
        );
    }
    for note in [
        "Канат натянут сам",
        "Гондола на канате!",
        "уже есть гондола",
    ] {
        assert!(
            steps
                .iter()
                .flat_map(|s| s.list("notes"))
                .any(|v| { v.as_str().is_some_and(|s| s.contains(note)) }),
            "{note}"
        );
    }
}
