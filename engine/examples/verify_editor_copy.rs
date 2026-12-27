//! Сверка Sketches.capture с теми же рамками в мире из сохранения Godot.
use mur_glitch_core::{
    editor::sketches::Album,
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    world::{GameWorld, Player},
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_copy.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_copy_reference.gd");
    let dump = Variant::decode(&file).expect("Не удалось прочитать эталон");
    let save = LegacySave::read(dump.get("save").unwrap().as_bytes().unwrap()).unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let world = GameWorld::open(save, player).expect("Не удалось открыть карту Godot");
    assert!(world.is_workshop());
    let before = world.digest();
    let mut names = BTreeSet::new();
    let mut album = Album::default();
    let (mut sketches, mut cells) = (0, 0);
    for row in dump.list("cases") {
        let [label, rect, expected] = row.as_array().unwrap() else {
            panic!("Неверная запись рамки");
        };
        let name = label.as_str().unwrap();
        assert!(names.insert(name), "Сценарий повторяется: {name}");
        let [x, y, w, h] = rect.as_array().unwrap() else {
            panic!("{name}: неверная рамка");
        };
        let rect = [x, y, w, h].map(|v| i32::try_from(v.as_int().unwrap()).unwrap());
        let Variant::Dictionary(d) = expected else {
            panic!("{name}: ожидался словарь Godot");
        };
        let empty = matches!(
            name,
            "empty"
                | "zero"
                | "outside"
                | "too_large"
                | "terminal"
                | "start"
                | "cache"
                | "keeper"
                | "dead"
                | "animal"
        );
        assert_eq!(d.0.is_empty(), empty, "{name}: содержимое карты Godot");
        let actual = world.capture_sketch(rect);
        assert_eq!(actual.is_none(), empty, "{name}: рамка {rect:?}");
        if let Some(sketch) = actual {
            compare(name, expected, &sketch);
            check(name, &sketch);
            sketches += 1;
            cells += sketch.int("w", 0) * sketch.int("h", 0);
            assert!(album.add(sketch, sketches, 1_800_000_000 + sketches));
        }
    }
    let bytes = album.encode();
    let loaded = Album::read(&bytes).unwrap();
    assert_eq!(loaded.entries().len(), album.entries().len());
    for (i, s) in album.entries().iter().enumerate() {
        compare(
            &format!("Альбом, набросок {}", i + 1),
            s,
            &loaded.entries()[i],
        );
    }
    if let Some(out) = std::env::args_os().nth(2) {
        use std::{fs::File, io::Write};
        File::create_new(out).unwrap().write_all(&bytes).unwrap();
    }
    assert_eq!(names.len(), 30);
    assert_eq!(sketches, 20);
    assert_eq!(world.digest(), before, "Копирование изменило мир");
    println!(
        "Рамок {}, набросков {sketches}, клеток {cells}",
        names.len()
    );
}

// Убеждаемся, что в сценариях действительно есть нужные объекты и ссылки.
fn check(name: &str, sketch: &Variant) {
    let machines = sketch.list("machines");
    let machine = |kind: &str| {
        machines
            .iter()
            .find(|m| m.text("kind", "") == kind)
            .unwrap_or_else(|| panic!("{name}: нет {kind}"))
    };
    let plants = sketch.list("plants");
    let ropes = sketch.list("ropes");
    let cabins = sketch.list("cabins");
    match name {
        "limit" => assert_eq!(sketch.int("w", 0) * sketch.int("h", 0), 12_000),
        "with_source" | "without_source" => {
            let inside = name == "with_source";
            let source = Variant::Vector2i(if inside { [1, 1] } else { [-1, -1] });
            assert_eq!(machine("Clockwork").get("hold_from"), Some(&source));
            assert_eq!(machine("WormFeeder").get("src").is_some(), inside);
        }
        "camp" | "workplace" | "bed" | "turn" => assert_eq!(machines.len(), 1, "{name}"),
        "rope" => {
            assert_eq!(ropes.len(), 1);
            assert_eq!(cabins.len(), 1);
            assert_eq!(cabins[0].as_array().unwrap()[0].as_int(), Some(9));
        }
        "one_end" => assert!(ropes.is_empty() && cabins.is_empty()),
        "trunk" => {
            let plant = plants[0].as_array().unwrap();
            assert_eq!(plant[1].as_int(), Some(1));
            assert_ne!(plant[3].as_int().unwrap(), 0);
            assert_eq!(plant[4].as_str(), Some("Рыжик"));
        }
        "ground" => assert!(plants.is_empty()),
        "grove" => assert_eq!(plants.len(), 3),
        "all" => assert_eq!(machines.len(), 8),
        _ => {}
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
