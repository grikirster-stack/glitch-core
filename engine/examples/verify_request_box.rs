//! Ящик червя без норы по tools/request_box_reference.gd.
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{Command, GameWorld, Outcome, Player, RequestBox, RequestOp},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const CELL: Cell = Cell { x: 16, y: 8 };
const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/request_box.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/request_box_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let steps = data.as_array().unwrap();
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    w.set_tile(CELL.x, CELL.y, Tile::AIR.0);
    let mut actions = BTreeSet::new();
    let mut limits = BTreeSet::new();
    let (mut loads, mut probes) = (0, 0);
    for (i, frame) in steps.iter().enumerate() {
        let (name, args) = frame.list("op").split_first().unwrap();
        let op = name.as_str().unwrap();
        actions.insert(op);
        let at = format!("Ящик, шаг {i}, {op} {args:?}");
        let mut note = String::new();
        let mut left = 0;
        match (op, args) {
            ("open", []) => w.build(Machine::RequestBox, CELL).unwrap(),
            ("ask", [Variant::Int(k)]) => note = edit(&mut w, RequestOp::Ask(*k as usize)),
            ("keep", [Variant::Int(k), Variant::Bool(up)]) => {
                let cargo = *k as usize;
                note = edit(&mut w, RequestOp::Keep { cargo, up: *up });
            }
            ("turn", []) => {
                w.turn(w.building_at(CELL).unwrap()).unwrap();
                note = w.request_turned_note(CELL)[0].clone();
            }
            ("advance", []) => {
                w.advance_request(CELL);
            }
            ("current", [Variant::Int(id)]) => {
                w.set_request_current(CELL, Item(*id as u16));
            }
            ("put", [Variant::Int(id), Variant::Int(n)]) => {
                left = w.put_request(CELL, Item(*id as u16), *n as u32);
            }
            ("load", [record]) => {
                let mut data = w.save();
                let Some(Variant::Array(list)) = data.get_mut("machines") else {
                    panic!("{at}, нет построек");
                };
                list[w.building_at(CELL).unwrap()] = record.clone();
                w = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
                loads += 1;
            }
            _ => panic!("Неизвестный шаг: {at}"),
        }
        assert_eq!(note, frame.text("note", "?"), "{at}, ответ");
        assert_eq!(i64::from(left), frame.int("left", -1), "{at}, остаток");
        limits.extend(check(&w, frame, &at));
        probes += frame.list("probes").len();
    }
    let expected = [
        "open", "ask", "keep", "turn", "advance", "current", "put", "load",
    ];
    assert_eq!(actions, BTreeSet::from(expected));
    assert!(loads >= 8, "Пропущены загрузки старых ящиков");
    assert!(RequestBox::KEEP_STEPS.iter().all(|n| limits.contains(n)));
    assert!(limits.contains(&17), "Потерян прежний общий предел");
    let count = steps.len();
    println!("Ящик червя совпал — шагов {count}, загрузок {loads}, проверок рейса {probes}");
}

fn edit(w: &mut GameWorld, op: RequestOp) -> String {
    let result = w.fulfil(Command::Request { cell: CELL, op });
    let Outcome::Words(note) = result else {
        panic!("Ящик не ответил: {result:?}");
    };
    note
}

fn check(w: &GameWorld, frame: &Variant, at: &str) -> [u8; 8] {
    let saved = w.save();
    let record = &saved.list("machines")[w.building_at(CELL).unwrap()];
    let expected = frame.get("save").unwrap();
    for key in ["kind", "cell", "dir", "asks", "keep", "keeps", "slots"] {
        assert_eq!(record.get(key), expected.get(key), "{at}, запись {key}");
    }

    let b = w.request_box(CELL).unwrap();
    let ids = Variant::from_iter(b.ask_ids().into_iter().map(|id| id.0));
    for (key, value) in [
        ("wanted", b.wanted().0.into()),
        ("ids", ids),
        ("names", Variant::String(b.asks_text(&w.catalog))),
        ("keep", Variant::String(b.keep_text(b.dir))),
        ("hint", Variant::String(b.chest_hint(&w.catalog))),
        ("touch", Variant::String(b.touch_hint(&w.catalog))),
        ("missing", b.missing_gear().into()),
        ("low", b.sense_low().into()),
        ("full", b.sense_full().into()),
        ("bare", b.is_bare().into()),
    ] {
        assert_eq!(Some(&value), frame.get(key), "{at}, {key}");
    }
    let probes = frame.list("probes");
    let min = RequestBox::CARGO.len() + 5;
    assert!(probes.len() >= min, "{at}, мало рейсов");
    for probe in probes {
        let [id, count, load, coming, room, under] = probe.as_array().unwrap() else {
            panic!("{at}, неверный рейс {probe:?}");
        };
        let id = Item(id.as_int().unwrap() as u16);
        let load = load.as_int().unwrap() as u32;
        let coming = coming.as_int().unwrap() as u32;
        let allowed = b.load_under_keep(id, load, coming);
        assert_eq!(Variant::from(b.count_of(id)), *count, "{at}, запасы {id:?}");
        let fits = b.has_room(id, load);
        assert_eq!(Variant::from(fits), *room, "{at}, место {probe:?}");
        assert_eq!(Variant::from(allowed), *under, "{at}, предел {probe:?}");
    }
    b.keeps
}
