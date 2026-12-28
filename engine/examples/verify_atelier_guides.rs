//! Канва, остаток клеток и меню из tools/atelier_guides_reference.gd.
use mur_glitch_core::{
    atelier::guides::{cells_of_guide, guide_left, Guide, WorldGuides, CHEST, HATS, WORLDS},
    catalog::Rgba,
    dna::PALETTE,
    godot::{ConfigFile, Variant},
};

fn bytes<'a>(item: &'a Variant, key: &str) -> &'a [u8] {
    item.get(key).unwrap().as_bytes().unwrap()
}

fn check_guide(guide: Guide, item: &Variant) {
    assert_eq!(guide.name, item.text("name", "?"));
    assert_eq!(guide.cells(), bytes(item, "cells"), "{}", guide.name);
}

fn builtins(entries: &[Variant], guides: &[Guide], hat: bool) {
    // В начале и в конце выгружены индексы за границами списка.
    assert_eq!(entries.len(), guides.len() + 2);
    for (n, item) in entries.iter().enumerate() {
        let index = n as i64 - 1;
        assert_eq!(index, item.int("index", -2));
        let guide = guides.get(index as usize);
        let name = guide.map_or("", |g| g.name);
        assert_eq!(name, item.text("title", "?"));
        if !hat {
            assert_eq!(name, item.text("name", "?"));
        }
        let cells = guide.map_or_else(|| vec![0; if hat { 32 } else { 56 }], Guide::cells);
        assert_eq!(cells, bytes(item, "cells"), "схема {index} {name}");
    }
}

fn profile(case: &Variant) -> usize {
    let mut cfg = ConfigFile::default();
    for (k, v) in &case.get("initial").unwrap().as_dictionary().unwrap().0 {
        cfg.set("atelier", k.as_str().unwrap(), v.clone());
    }
    let mut state = WorldGuides::read(&cfg);
    let steps = case.list("steps");
    assert!(!steps.is_empty());
    for step in steps {
        let op = step.list("op");
        let changed = match op[0].as_str().unwrap() {
            "open" => false,
            "unlock" => state.unlock(op[1].as_str().unwrap()),
            _ => panic!("Неизвестный шаг {op:?}"),
        };
        assert_eq!(step.get("changed"), Some(&Variant::Bool(changed)), "{op:?}");
        let expected = step.get("world_guides").unwrap().as_array().unwrap();
        let biomes: Vec<_> = state.biomes().map(|b| Variant::String(b.into())).collect();
        assert_eq!(biomes, expected, "{op:?}");
        let mut menu = state.menu();
        let entries = step.list("menu");
        assert!(!entries.is_empty());
        for item in entries {
            check_guide(menu.next().unwrap(), item);
        }
        assert!(menu.next().is_none(), "Лишняя схема после {op:?}");
        let mut saved = ConfigFile::default();
        state.write(&mut saved);
        assert!(
            WorldGuides::read(&saved).biomes().eq(state.biomes()),
            "{op:?}"
        );
    }
    steps.len()
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/atelier_guides.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let palette = data.list("palette");
    assert_eq!(PALETTE.len(), palette.len());
    for (color, value) in PALETTE.iter().zip(palette) {
        assert_eq!(*color, Rgba::hex(value.as_int().unwrap() as u32));
    }
    assert_eq!(CHEST.len() as i64, data.int("count", -1));
    assert_eq!(HATS.len() as i64, data.int("hat_count", -1));
    builtins(data.list("chest"), &CHEST, false);
    builtins(data.list("hats"), &HATS, true);
    let worlds = data.list("worlds");
    assert_eq!(worlds.len(), WORLDS.len());
    for ((biome, guide), item) in WORLDS.into_iter().zip(worlds) {
        assert_eq!(biome, item.text("biome", "?"));
        check_guide(guide, item);
    }
    let custom = data.list("custom");
    assert!(!custom.is_empty());
    for item in custom {
        let rows: Vec<_> = item
            .list("rows")
            .iter()
            .map(|r| r.as_str().unwrap())
            .collect();
        assert_eq!(
            cells_of_guide(&rows).as_slice(),
            bytes(item, "cells"),
            "{rows:?}"
        );
    }
    let left = data.list("left");
    assert!(!left.is_empty());
    for (n, item) in left.iter().enumerate() {
        let count = guide_left(bytes(item, "cells"), bytes(item, "guide"));
        assert_eq!(count as i64, item.int("left", -1), "остаток клеток {n}");
    }
    let cases = data.list("cases");
    assert!(!cases.is_empty());
    let steps: usize = cases.iter().map(profile).sum();
    println!(
        "Грудка {}, шапка {}, края {}, свои схемы {}, остатков {}, шагов меню {steps}",
        CHEST.len(),
        HATS.len(),
        worlds.len(),
        custom.len(),
        left.len()
    );
}
