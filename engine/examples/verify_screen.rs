//! Шрифт и команды табло по tools/screen_reference.gd. Без тактов световой печати.
use mur_glitch_core::{
    catalog::{Machine, Tile},
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{Command, Display, GameWorld, Outcome, Player, ScreenOp},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/screen.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/screen_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    font(&data);
    let mut actions = BTreeSet::new();
    let mut sizes = BTreeSet::new();
    let (mut steps, mut loads, mut screens) = (0, 0, 0);
    for (number, case) in data.list("cases").iter().enumerate() {
        let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
        for at in case.list("cells") {
            let c = cell(at);
            w.set_tile(c.x, c.y, Tile::AIR.0);
            w.build(Machine::Screen, c).unwrap();
        }
        for (i, frame) in case.list("steps").iter().enumerate() {
            let c = cell(frame.get("cell").unwrap());
            let (name, args) = frame.list("op").split_first().unwrap();
            let op = name.as_str().unwrap();
            let at = format!("Табло {number}, шаг {i}, {c:?}, {op} {args:?}");
            match (op, args) {
                ("read", []) => {}
                ("cmd", [Variant::Int(act), Variant::Int(arg)]) => {
                    actions.insert(*act);
                    let op = operation(*act, *arg);
                    let ok = !matches!(op, ScreenOp::Character(k) if k >= Display::CHARS.chars().count());
                    let result = w.fulfil(Command::Screen { cell: c, op });
                    assert_eq!(result, Outcome::Is(ok), "{at}");
                }
                ("load", [record]) => {
                    let mut data = w.save();
                    let Some(Variant::Array(list)) = data.get_mut("machines") else {
                        panic!("{at}, нет построек");
                    };
                    list[w.building_at(c).unwrap()] = record.clone();
                    w = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
                    loads += 1;
                }
                _ => panic!("Неизвестный шаг: {at}"),
            }
            assert_eq!(frame.text("note", "?"), "", "{at}");
            let size = check(&w, c, frame, &at);
            sizes.insert(size);
            screens += size;
            steps += 1;
        }
    }
    assert_eq!(sizes, BTreeSet::from([1, 4, 128]));
    assert_eq!(loads, 4);
    assert_eq!(actions.len(), 14, "Команды и все восемь строк: {actions:?}");
    let chars = Display::CHARS.chars().count();
    println!("Табло совпали — знаков {chars}, шагов {steps}, экранов {screens}, загрузок {loads}");
}

fn cell(at: &Variant) -> Cell {
    let &Variant::Vector2i([x, y]) = at else {
        panic!("Не клетка: {at:?}")
    };
    Cell { x, y }
}

fn font(data: &Variant) {
    assert_eq!(data.text("chars", ""), Display::CHARS);
    assert_eq!(
        data.get("tables"),
        Some(&Variant::from_iter(Display::TABLES))
    );
    let chars = Display::CHARS.chars().count();
    let letters = data.list("letters");
    let glyphs = data.list("glyphs");
    assert_eq!((glyphs.len(), letters.len()), (chars, chars));
    let mut d = Display::read(Cell { x: 0, y: 0 }, &Variant::Nil);
    for i in 0..chars {
        d.dots = Display::glyph(i);
        assert_eq!(Variant::from_iter(d.dots), glyphs[i], "Рисунок {i}");
        assert_eq!(letter(&d), letters[i].as_str().unwrap(), "Чтение {i}");
    }
    assert!(data.list("fold").len() > 2 * chars);
    for pair in data.list("fold") {
        let [ch, Variant::Int(index)] = pair.as_array().unwrap() else {
            panic!("{pair:?}")
        };
        let key = ch.as_str().unwrap().chars().next().unwrap();
        assert_eq!(
            Display::index_of(key),
            usize::try_from(*index).ok(),
            "Клавиша {key}"
        );
    }
}

/// Упаковка аргумента команды окна в LightScreen.net_cmd.
fn operation(act: i64, arg: i64) -> ScreenOp {
    match act {
        1 => ScreenOp::Character(usize::try_from(arg).unwrap_or(usize::MAX)),
        2 => ScreenOp::Color {
            color: (arg & 7) as u8,
            all: arg & 8 != 0,
        },
        3 => ScreenOp::Dot {
            dot: (arg & 63) as usize,
            on: arg & 64 != 0,
        },
        4 => ScreenOp::Clear(arg == 1),
        5 => ScreenOp::Alphabet(arg as u8),
        6 => ScreenOp::Cursor,
        16..=23 => ScreenOp::Row((act - 16) as usize, arg as u8),
        _ => panic!("Неизвестная команда {act}"),
    }
}

fn letter(d: &Display) -> String {
    d.letter().into_iter().collect()
}

fn check(w: &GameWorld, cell_at: Cell, frame: &Variant, at: &str) -> usize {
    let group = w.displays(cell_at);
    let expected = frame.list("group");
    assert_eq!(group.len(), expected.len(), "{at}, размер");
    let place = group.iter().position(|d| d.cell == cell_at).unwrap();
    assert_eq!(place as i64, frame.int("place", -1), "{at}, место");
    assert_eq!(
        group[0].cell,
        cell(frame.get("head").unwrap()),
        "{at}, начало"
    );
    let mut selected = Variant::Nil;
    w.display(cell_at).unwrap().write(&mut selected);
    let mut text = String::new();
    let mut row = group[0].cell.y;
    for (d, saved) in group.iter().zip(expected) {
        assert_eq!(d.cell, cell(saved.get("cell").unwrap()), "{at}, порядок");
        let record = saved.get("record").unwrap();
        let mut written = Variant::Nil;
        d.write(&mut written);
        if d.cell == cell_at {
            assert_eq!(selected, written, "{at}, выбранный экран");
        }
        for key in ["dots", "color", "abc", "cursor"] {
            assert_eq!(
                written.get(key),
                record.get(key),
                "{at}, {:?}, {key}",
                d.cell
            );
        }
        assert_eq!(
            letter(d),
            saved.get("letter").unwrap().as_str().unwrap(),
            "{at}, буква"
        );
        for (y, line) in record.list("dots").iter().enumerate() {
            let dots = (0..8).fold(0, |row, x| row * 2 + i64::from(d.has_dot(y * 8 + x)));
            assert_eq!(Some(dots), line.as_int(), "{at}, строка {y}");
        }
        if row != d.cell.y {
            text.push('\n');
            row = d.cell.y;
        }
        text.push(d.letter().unwrap_or(' '));
    }
    assert_eq!(text, frame.text("text", "?"), "{at}, текст");
    group.len()
}
