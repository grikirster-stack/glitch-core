//! Сверка чтения старых сохранений со свежей выгрузкой tools/save_reference.gd.
use mur_glitch_core::{
    godot::{zstd, ConfigFile, Variant},
    keymap::{is_free, Keymap, SHIFT},
    legacy_save::{Bundle, Error, LegacySave, Summary},
    profile::{plain_uid, Profile},
};
use std::collections::BTreeMap;

/// Обычные клавиши действий по порядку `KeyMap.CODES`.
const USUAL: [u8; 17] = *b"ADWS \x10EXQFGIJNKPT";

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/save.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/save_reference.gd");
    let Some(Variant::Array(cases)) = Variant::decode(&file) else {
        panic!("Выгрузка {path} не читается");
    };
    let mut checked = BTreeMap::new();
    let mut failures = 0;
    for case in &cases {
        let field = |key| case.get(key).expect(key);
        let kind = field("kind").as_str().unwrap();
        let name = field("name").as_str().unwrap();
        let input = field("input").as_bytes().unwrap();
        let expect = field("expect");
        let pairs = match kind {
            "variant" => vec![
                (expect.clone(), value(input)),
                (input.into(), written(input).into()),
            ],
            "zstd" => {
                let size = expect.as_bytes().unwrap().len();
                let raw = zstd::decompress(input, size).unwrap_or_default();
                let again = zstd::decompress(&zstd::compress(&raw), size);
                vec![
                    (expect.clone(), raw.into()),
                    (expect.clone(), again.unwrap_or_default().into()),
                ]
            }
            "world" => compare(expect, world(input)),
            "bundle" => compare(expect, bundle(input)),
            "config" => compare(expect, config(input)),
            "settings" => {
                let config = ConfigFile::parse(input).unwrap();
                vec![(input.into(), config.text().as_bytes().into())]
            }
            "assign" => compare(expect, assign(input)),
            "profile" => compare(expect, profile(input)),
            _ => panic!("Неизвестная проверка {kind}"),
        };
        for (godot, rust) in pairs {
            if godot != rust {
                failures += 1;
                eprintln!(
                    "{kind}, {name}\n  Godot {}\n  Rust  {}",
                    brief(&godot),
                    brief(&rust)
                );
            }
        }
        *checked.entry(kind).or_insert(0) += 1;
    }
    assert_eq!(failures, 0, "Количество расхождений");
    assert_eq!(checked.len(), 8, "Проверены не все части: {checked:?}");
    println!("Godot и Rust прочитали одинаково, а значения и записали: {checked:?}");
}

fn string(text: impl Into<String>) -> Variant {
    Variant::String(text.into())
}

fn value(input: &[u8]) -> Variant {
    string(Variant::decode(input).map_or("не прочитано".into(), |v| text(&v)))
}

/// Прочитать и записать обратно. Байты должны выйти те же, что у Godot.
fn written(input: &[u8]) -> Vec<u8> {
    match input {
        // Объявленный тип массива и словаря ядро не хранит.
        [27 | 28, _, kind, ..] if *kind != 0 => input.to_vec(),
        _ => Variant::decode(input).unwrap_or(Variant::Nil).encode(),
    }
}

fn compare(expect: &Variant, actual: Vec<(&str, Option<String>)>) -> Vec<(Variant, Variant)> {
    let known = actual
        .into_iter()
        .filter_map(|(key, value)| Some((key, value?)));
    known
        .map(|(key, value)| (expect.get(key).unwrap().clone(), string(value)))
        .collect()
}

fn world(file: &[u8]) -> Vec<(&'static str, Option<String>)> {
    let save = LegacySave::read(file);
    let error = match &save {
        Ok(save) => save.grid().err(),
        Err(error) => Some(*error),
    };
    let error = match error {
        None => "",
        Some(Error::Foreign) => "это не файл сохранения",
        Some(Error::Newer) => "файл новее игры (версия 4)",
        Some(Error::Damaged) => "файл повреждён",
        Some(Error::Grid) => "сетка мира в файле повреждена",
        Some(Error::TooBig) => "файл слишком большой",
        Some(Error::Pack) => unreachable!("это видно, только когда мир открывают"),
    };
    // Меню не показывает содержимое файла, который не открылся или остался без версии.
    let shown = save
        .as_ref()
        .ok()
        .filter(|save| save.data.get("version").is_some());
    vec![
        ("error", Some(error.into())),
        ("info", shown.map(|save| info(&save.summary()))),
        (
            "data",
            Some(save.map_or("{}".into(), |save| text(&save.data))),
        ),
    ]
}

/// Поля в том порядке, в котором их складывает Save.slot_info.
fn info(world: &Summary) -> String {
    let nicks: Vec<_> = world.nicks.iter().map(|nick| format!("{nick:?}")).collect();
    format!(
        concat!(
            r#"{{"seed": {}, "biome": "{}", "home_seed": {}, "day": {}, "name": "{}", "#,
            r#""title": "{}", "nicks": Array[{}], "creative": {}, "daily_key": "{}", "#,
            r#""daily_done": {}, "offline_friend_map": {}}}"#,
        ),
        world.seed,
        world.biome,
        world.home_seed,
        world.day,
        world.session,
        world.title,
        nicks.join(", "),
        world.creative,
        world.daily_key,
        world.daily_done,
        world.offline_friend_map,
    )
}

fn bundle(file: &[u8]) -> Vec<(&'static str, Option<String>)> {
    let bundle = Bundle::read(file);
    let error = match &bundle {
        Ok(_) => "",
        Err(Error::Foreign) => "это не файл мира",
        Err(Error::Newer) => "файл из более новой версии игры — обнови игру",
        Err(Error::TooBig) => "файл слишком большой",
        Err(_) => "файл повреждён",
    };
    let body = bundle.ok().map(|bundle| {
        let parks = bundle
            .parks
            .iter()
            .map(|(biome, file)| format!("\"{}\": байты {}", biome.id(), hex(file)));
        let parks = parks.collect::<Vec<_>>().join(", ");
        format!(
            "Array[\"{}\", байты {}, {{{parks}}}]",
            bundle.title,
            hex(&bundle.main)
        )
    });
    vec![("error", Some(error.into())), ("body", body)]
}

fn config(file: &[u8]) -> Vec<(&'static str, Option<String>)> {
    let parsed = ConfigFile::parse(file);
    let loaded = parsed.is_ok();
    let values = parsed.unwrap_or_else(|partial| partial).values;
    let rows = list(&values, |(section, key, value)| {
        format!("Array[\"{section}\", \"{key}\", {}]", text(value))
    });
    vec![
        ("loaded", Some(loaded.to_string())),
        ("values", Some(format!("Array[{rows}]"))),
    ]
}

/// Поля в том порядке, в котором их складывает `_profile` в save_reference.gd.
fn profile(file: &[u8]) -> Vec<(&'static str, Option<String>)> {
    let parsed = ConfigFile::parse(file);
    let loaded = parsed.is_ok();
    let config = parsed.unwrap_or_else(|partial| partial);
    let p = Profile::read(&config);
    // Номер меньше нуля Rust нарочно читает без знака, а Godot отдаёт как есть.
    let saved = config.get("profile", "uid").and_then(Variant::as_int);
    let uid = saved.filter(|&uid| plain_uid(uid) == p.uid);
    let float = |v: f64| text(&Variant::Float(v));
    let strings = |items: &[String]| format!("Array[{}]", list(items, |v| format!("\"{v}\"")));
    let hero = format!(
        "Array[{}, \"{}\", {}, {}, {}, {}, {}, {}, {}]",
        uid.unwrap_or(p.uid),
        p.nick.as_deref().unwrap_or("Игрок"),
        p.look,
        strings(&p.recent_ips),
        p.port,
        p.less_glitch,
        float(p.ui_scale),
        p.hotbar,
        strings(&p.campaign_done),
    );
    let settings = format!(
        "Array[{}, {}, {}, {}, {}, {}, \"{}\", {}]",
        p.sound,
        p.fatigue,
        p.auto_step,
        p.wheel_zoom,
        p.color_marks,
        p.playtest,
        p.language,
        float(p.zoom),
    );
    let progress = format!(
        "Array[{}, {}, {}, {{{}}}, {}, {}, {}, {}, {{{}}}]",
        p.fish,
        p.skills,
        strings(&p.owned),
        list(&p.stars, |(chapter, best)| format!("\"{chapter}\": {best}")),
        p.jump_best,
        p.colors_seen,
        p.book.0,
        p.album.0,
        list(&Vec::from_iter(&p.paid), |(key, total)| format!(
            "\"{key}\": {total}"
        )),
    );
    vec![
        ("hero", Some(hero)),
        ("settings", loaded.then_some(settings)),
        ("progress", loaded.then_some(progress)),
        ("keys", loaded.then(|| keys(&p.keys))),
    ]
}

/// Переставить клавиши подряд: по два байта, действие и новая клавиша.
fn assign(moves: &[u8]) -> Vec<(&'static str, Option<String>)> {
    let mut keys = Keymap::default();
    let steps = moves.as_chunks().0.iter().map(|&[action, key]| {
        let swapped = keys.assign(action, key).unwrap_or(0);
        let now = USUAL.map(|usual| keys.physical(usual));
        format!("{} {swapped} {now:?}", is_free(key))
    });
    let steps: Vec<_> = steps.collect();
    let mut config = ConfigFile::default();
    config.set("access", "keys", keys.save());
    let saved = ConfigFile::parse(config.text().as_bytes()).unwrap();
    vec![
        ("steps", Some(steps.join("\n"))),
        ("saved", saved.get("access", "keys").map(text)),
    ]
}

/// Где каждое действие и что значит каждая буква, пробел и Shift. Немую клавишу Godot зовёт нулём.
fn keys(keys: &Keymap) -> String {
    let code = |key: u8| match key {
        SHIFT => 4_194_325,
        key => i64::from(key),
    };
    let actions = USUAL.map(|usual| code(keys.physical(usual)));
    let pressed = (b'A'..=b'Z').chain([b' ', SHIFT]);
    let pressed = pressed.map(|key| keys.logical(key).map_or(0, code));
    let all: Vec<_> = actions.into_iter().chain(pressed).collect();
    format!("Array[{}]", list(&all, i64::to_string))
}

/// То же представление, что в save_reference.gd. Вещественные числа — битами.
fn text(value: &Variant) -> String {
    match value {
        Variant::Nil => "null".into(),
        Variant::Bool(v) => v.to_string(),
        Variant::Int(v) => v.to_string(),
        Variant::Float(v) => format!("f64 {}", hex(&v.to_le_bytes())),
        Variant::String(v) => format!("\"{v}\""),
        Variant::StringName(v) => format!("&\"{v}\""),
        Variant::Vector2(v) => format!("Vector2({})", floats(v)),
        Variant::Vector2i([x, y]) => format!("Vector2i({x}, {y})"),
        Variant::Rect2(v) => format!("Rect2({})", floats(v)),
        Variant::Rect2i([x, y, w, h]) => format!("Rect2i({x}, {y}, {w}, {h})"),
        Variant::Vector3i([x, y, z]) => format!("Vector3i({x}, {y}, {z})"),
        Variant::Color(v) => format!("Color({})", floats(v)),
        Variant::Dictionary(v) => {
            let fields = list(&v.0, |(key, value)| {
                format!("{}: {}", text(key), text(value))
            });
            format!("{{{fields}}}")
        }
        Variant::Array(v) => format!("Array[{}]", list(v, text)),
        Variant::PackedByteArray(v) => format!("байты {}", hex(v)),
        Variant::PackedInt32Array(v) => format!("PackedInt32Array[{}]", list(v, i32::to_string)),
        Variant::PackedInt64Array(v) => format!("PackedInt64Array[{}]", list(v, i64::to_string)),
        Variant::PackedFloat32Array(v) => format!("f32[{}]", floats(v)),
        Variant::PackedFloat64Array(v) => {
            let items = list(v, |v| format!("f64 {}", hex(&v.to_le_bytes())));
            format!("PackedFloat64Array[{items}]")
        }
        Variant::PackedStringArray(v) => {
            format!("PackedStringArray[{}]", list(v, |v| format!("\"{v}\"")))
        }
        Variant::PackedVector2Array(v) => {
            let items = list(v, |v| format!("Vector2({})", floats(v)));
            format!("PackedVector2Array[{items}]")
        }
        Variant::PackedColorArray(v) => {
            let items = list(v, |v| format!("Color({})", floats(v)));
            format!("PackedColorArray[{items}]")
        }
    }
}

fn list<T>(items: &[T], show: impl Fn(&T) -> String) -> String {
    items.iter().map(show).collect::<Vec<_>>().join(", ")
}

fn floats(values: &[f32]) -> String {
    list(values, |v| hex(&v.to_le_bytes()))
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let digits = bytes.iter().flat_map(|b| [b >> 4, b & 15]);
    digits.map(|d| char::from(DIGITS[usize::from(d)])).collect()
}

/// Начало значения и место, с которого видно длину: содержимое мира занимает мегабайты.
fn brief(value: &Variant) -> String {
    let full = match value {
        Variant::String(text) => text.clone(),
        other => text(other),
    };
    format!(
        "{} знаков, {}",
        full.chars().count(),
        full.chars().take(300).collect::<String>()
    )
}
