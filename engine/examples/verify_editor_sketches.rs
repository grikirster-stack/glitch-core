//! Альбом мастерской по tools/editor_sketches_reference.gd. Rust читает байты
//! sketches.cfg, эталон — результат Sketches._read на том же файле.
use mur_glitch_core::{
    catalog::Catalog,
    editor::{
        palette::{Brush, Palette, Tools},
        sketches::Album,
    },
    godot::Variant,
    terrain::Biome,
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_sketches.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_sketches_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.as_array().unwrap();
    let catalog = Catalog::new(Biome::Meadow);
    let empty = Palette::new(&catalog, Vec::new());
    let mut names = BTreeSet::new();
    let (mut entries, mut cells) = (0, 0);
    let (mut blank, mut full, mut single, mut largest) = (false, false, false, false);
    let mut objects = [0usize; 4];
    for case in cases {
        let name = case.get("name").unwrap().as_str().unwrap();
        assert!(names.insert(name), "Сценарий повторяется: {name}");
        let bytes = case.get("config").unwrap().as_bytes().unwrap();
        let album = Album::read(bytes).unwrap_or_else(|| panic!("{name}: альбом не прочитан"));
        let expected = case.get("album").unwrap().as_array().unwrap();
        let actual = album.entries();
        assert_eq!(actual.len(), expected.len(), "{name}: число набросков");
        assert!(actual.len() <= 40, "{name}: альбом переполнен");
        blank |= actual.is_empty();
        full |= actual.len() == 40;
        entries += actual.len();
        let mut ids = BTreeSet::new();
        for (i, (godot, rust)) in expected.iter().zip(actual).enumerate() {
            let path = format!("{name}[{i}]");
            compare(&path, godot, rust);
            let id = rust.int("id", 0);
            assert!(id > 0 && ids.insert(id), "{path}: неверный номер {id}");
            let (w, h) = (rust.int("w", 0), rust.int("h", 0));
            assert!(w > 0 && h > 0, "{path}: пустой набросок");
            let area = usize::try_from(w.checked_mul(h).unwrap()).unwrap();
            assert!(area <= 12_000, "{path}: слишком большой набросок");
            single |= area == 1;
            largest |= area == 12_000;
            cells += area;
            for key in ["tiles", "fluid", "sheath"] {
                let layer = rust.get(key).unwrap().as_bytes().unwrap();
                assert_eq!(layer.len(), area, "{path}.{key}");
            }
            let keys = ["machines", "plants", "ropes", "cabins"];
            for (n, key) in objects.iter_mut().zip(keys) {
                *n += rust.get(key).unwrap().as_array().unwrap().len();
            }
        }
        check_palette(name, &catalog, &empty, &album, expected);
    }
    for name in [
        "empty",
        "wrong_type",
        "workshop",
        "invalid",
        "layers",
        "limit",
    ] {
        assert!(names.contains(name), "Нет сценария {name}");
    }
    assert!(blank && full, "Нужны и пустой альбом, и все 40 набросков");
    assert!(single && largest, "Нужны рамки в 1 и 12000 клеток");
    assert!(
        !objects.contains(&0),
        "Проверены не все объекты: {objects:?}"
    );
    let [machines, plants, ropes, cabins] = objects;
    println!(
        "Альбомов {}, набросков {entries}, клеток {cells}, построек {machines}, \
         растений {plants}, канатов {ropes}, гондол {cabins}",
        cases.len()
    );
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

fn check_palette(
    name: &str,
    catalog: &Catalog,
    empty: &Palette,
    album: &Album,
    expected: &[Variant],
) {
    let pal = Palette::new(catalog, album.sketches());
    let tab = pal.tabs().iter().find(|t| t.id == "sketches").unwrap();
    assert_eq!(
        tab.brushes.len(),
        expected.len(),
        "{name}: вкладка набросков"
    );
    let mut tools = Tools::open(&pal, &Variant::Nil);
    // В альбоме новые записи в конце, на вкладке — в начале.
    for (i, entry) in expected.iter().rev().enumerate() {
        let id = entry.int("id", 0);
        let title = entry.get("title").unwrap().as_str().unwrap();
        assert!(
            !title.is_empty() && title.chars().count() <= 40,
            "{name}: {title}"
        );
        let brush = Brush::Sketch(id);
        assert_eq!(tab.brushes[i], brush, "{name}: порядок набросков");
        assert_eq!(
            pal.name(catalog, brush),
            format!("Набросок «{title}»"),
            "{name}"
        );
        let slot = i % tools.quick().len();
        tools.select(&pal, slot as i64);
        tools.pick(&pal, brush);
        let mut state = Variant::Nil;
        tools.write(&mut state);
        let pair = Variant::Array(vec!["sketch".into(), id.into()]);
        assert_eq!(state.list("quick")[slot], pair, "{name}: ячейка {slot}");
        let opened = Tools::open(&pal, &state);
        assert_eq!(opened.quick(), tools.quick(), "{name}: быстрый ряд");
        assert_eq!(opened.brush(), Some(brush), "{name}: выбор {id}");
        assert_eq!(Tools::open(empty, &state).brush(), None, "{name}: нет {id}");
        tools = opened;
    }
}
