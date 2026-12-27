//! Чтение sketches.cfg без записи в исходный файл.
use mur_glitch_core::{
    catalog::Catalog,
    editor::{
        palette::{Brush, Palette, Tools},
        sketches::Album,
    },
    godot::Variant,
    terrain::Biome,
};

// Один блок глины из PackedByteArray([2]).compress(COMPRESSION_DEFLATE).
const ONE: &str = "eJxjAgAAAwAD";
const LARGE: &str = "eJztwTENAAAAw6Ck/kVPxh6gAAAAAAAAAAAAAADgbyKKXcE=";

fn sketch(id: i64, w: i64, h: i64, layer: &str, title: &str) -> String {
    format!(
        r#"{{"w":{w},"h":{h},"tiles":"{layer}","fluid":"{layer}","sheath":"{layer}","id":{id},"title":"{title}"}}"#
    )
}

fn read(rows: &[String]) -> Album {
    let source = format!("[sketches]\r\nlist=[{}]\r\n", rows.join(","));
    Album::read(source.as_bytes()).expect("корректный ConfigFile")
}

#[test]
fn broken_configuration_differs_from_an_empty_album() {
    assert!(Album::read(b"[sketches]\nlist=[{").is_none());
    for bytes in [
        b"".as_slice(),
        b"[sketches]\nlist=false",
        b"[other]\nlist=[]",
    ] {
        assert!(Album::read(bytes).unwrap().entries().is_empty());
    }
}

#[test]
fn one_bad_layer_does_not_consume_a_number_or_hide_later_entries() {
    let mut list = Vec::new();
    for invalid in [
        "",
        "eJxjAgAA",
        "eJxjAgAAAwAA",
        "eJxj!gAAAwAD",
        "eJxjAgA=AwAD",
        LARGE,
    ] {
        list.push(sketch(5, 1, 1, invalid, "Битый"));
    }
    for key in ["tiles", "fluid", "sheath"] {
        let row = sketch(5, 1, 1, ONE, "Слой");
        list.push(row.replace(
            &format!(r#""{key}":"{ONE}""#),
            &format!(r#""{key}":"{LARGE}""#),
        ));
    }
    list.push(sketch(5, 1, 1, ONE, "Первый"));
    list.push(sketch(5, 1, 1, ONE, "Повтор"));
    list.push(sketch(8, 1, 1, ONE, "Второй"));
    let album = read(&list);
    assert_eq!(album.entries().len(), 2);
    assert_eq!(album.find(5).unwrap().text("title", ""), "Первый");
    assert_eq!(album.find(8).unwrap().text("title", ""), "Второй");
}

#[test]
fn size_checks_precede_allocation_even_for_overflowing_dimensions() {
    let rows = [
        sketch(1, i64::MAX, 2, ONE, ""),
        sketch(2, 1, i64::MAX, ONE, ""),
        sketch(3, -120, -100, LARGE, ""),
        sketch(4, 120, 100, LARGE, ""),
        sketch(5, 12001, 1, LARGE, ""),
        sketch(6, 1, 1, &"A".repeat(24004), ""),
    ];
    let album = read(&rows);
    assert_eq!(album.entries().len(), 1);
    let sketch = album.find(4).unwrap();
    assert_eq!(sketch.text("title", ""), "Набросок 1");
    for key in ["tiles", "fluid", "sheath"] {
        let bytes = sketch.get(key).unwrap().as_bytes().unwrap();
        assert_eq!(bytes, [2; 12000]);
    }
}

#[test]
fn unknown_tiles_do_not_change_the_water_or_background() {
    let raw = r#"{"id":45,"w":2,"h":2,"tiles":"eJxjZPjHCQACDQEJ","fluid":"eJzjYGRiAAAAKwAM","sheath":"eJxjZmRiAAAAFwAH"}"#;
    let album = read(&[raw.into()]);
    let entry = album.find(45).unwrap();
    for (key, expected) in [
        ("tiles", [1, 0, 0, 9]),
        ("fluid", [8, 1, 2, 0]),
        ("sheath", [3, 1, 2, 0]),
    ] {
        assert_eq!(entry.get(key).unwrap().as_bytes().unwrap(), expected);
    }
}

#[test]
fn a_saved_slot_uses_the_id_even_when_the_album_order_changes() {
    let title = format!("  Вышка\\t  {}  длиннее", "я".repeat(34));
    let old = sketch(42, 1, 1, ONE, &title);
    let new = sketch(7, 1, 1, ONE, "   Дача\\nза   рекой  ");
    let catalog = Catalog::new(Biome::Meadow);
    let pal = Palette::new(&catalog, read(&[old.clone(), new.clone()]).sketches());
    let mut state = Variant::Nil;
    let mut tools = Tools::open(&pal, &state);
    tools.select(&pal, 8);
    tools.pick(&pal, Brush::Sketch(42));
    tools.write(&mut state);
    let pal = Palette::new(&catalog, read(&[new, old]).sketches());
    let reopened = Tools::open(&pal, &state);
    let selected = reopened.brush().unwrap();
    assert_eq!(selected, Brush::Sketch(42));
    assert_eq!(
        pal.name(&catalog, selected),
        format!("Набросок «Вышка {}»", "я".repeat(34))
    );
    assert_eq!(
        pal.name(&catalog, Brush::Sketch(7)),
        "Набросок «Дача за рекой»"
    );
}
