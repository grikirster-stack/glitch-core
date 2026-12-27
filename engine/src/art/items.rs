//! Значки предметов: DB.item_texture из scripts/autoload/db.gd.
//! Блок в рюкзаке такой же, как в мире, руда — самородки из жилы, остальное нарисовано
//! буквами в items.txt.
use super::{kind, ore, pal::id, variant, Atlas, Kind, Picture, Rgba, SIZE, TOP};
use crate::{
    catalog::{Catalog, Item, Place},
    machines,
    pixels::Image,
};
use alloc::rc::Rc;

/// Тёмный контур значков и кромка блоков.
const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const DRAWN: &str = include_str!("items.txt");

/// Значок предмета. Его нет только у снятых вещей: при загрузке старого мира они
/// превращаются в новые.
pub fn icon(atlas: &Atlas, catalog: &Catalog, item: Item) -> Option<Picture> {
    let def = catalog.item(item);
    let mut t = match (def.place, def.shape) {
        (Place::Tile(tile), _) => return Some(block(atlas, tile.0)),
        (Place::Machine(kind), _) => {
            // Постройка на значке — она сама с кромкой, как у блока (`MachineIcons`).
            let coal = Image::from(&icon(atlas, catalog, Item::COAL)?);
            let portrait = machines::portrait(kind, catalog, &Rc::new(coal));
            let mut sheet = Image::new(SIZE, SIZE);
            sheet.play(&portrait.list, SIZE / 2);
            let mut t = Picture(sheet.pixels.try_into().expect("256 точек"));
            rim(&mut t, false);
            t
        }
        (_, "nug_coal") => ore::nuggets(id::COAL_ORE, false, false),
        (_, "nug_iron") => ore::nuggets(id::IRON_ORE, false, false),
        (_, "nug_copper") => ore::nuggets(id::COPPER_ORE, false, false),
        (_, shape) => drawn(shape, def.color)?,
    };
    t.outline(OUTLINE);
    if item.is_rented() {
        // Бирка проката.
        t.rect(0, 0, 6, 5, OUTLINE);
        t.rect(1, 1, 4, 3, Rgba::opaque(0xFFD86E));
        t.set(1, 2, OUTLINE);
    }
    Some(t)
}

/// Блок такой же, как в мире, с кромкой. У стекла она есть всегда.
pub fn block(atlas: &Atlas, tile: u8) -> Picture {
    let mask = match (tile, kind(tile)) {
        (id::GARLAND, _) => 15,
        (id::SAND | id::GRASS, _) | (_, Kind::Topped) => TOP,
        _ => 0,
    };
    let mut t = atlas.tiles[usize::from(atlas.slot(tile, variant(0, 0, mask)))].clone();
    rim(&mut t, tile == id::GLASS);
    t
}

/// Тёмная кромка и скруглённые углы. Прозрачные места её не получают, если не `whole`.
fn rim(t: &mut Picture, whole: bool) {
    let last = SIZE - 1;
    for k in 0..SIZE {
        for (x, y) in [(k, 0), (k, last), (0, k), (last, k)] {
            if whole || t.alpha(x, y) > 12 {
                t.set(x, y, OUTLINE);
            }
        }
    }
    t.dots(&[(0, 0), (last, 0), (0, last), (last, last)], Rgba::hex(0));
}

/// Рисунок из items.txt цветом предмета. Как он записан, сказано в начале файла.
fn drawn(shape: &str, own: Rgba) -> Option<Picture> {
    let mut lines = DRAWN.lines();
    let inks = lines.find_map(|line| line.strip_prefix(shape)?.strip_prefix(' '))?;
    let rows = lines.skip_while(|line| line.contains('='));
    let mut t = Picture::new();
    for (y, row) in (0..SIZE).zip(rows) {
        for (x, letter) in (0..).zip(row.chars()).filter(|&(_, letter)| letter != '.') {
            let mut inks = inks.split(' ');
            let color = if letter == 'c' {
                own
            } else {
                let text = inks.find_map(|part| part.strip_prefix(letter)?.strip_prefix('='));
                ink(text.expect("у буквы нет краски"), own)
            };
            t.set(x, y, color);
        }
    }
    Some(t)
}

/// Краска по записи: `c+30`, `#A9744A-25`, `#FFFFFF@75`, точка — пусто.
fn ink(text: &str, own: Rgba) -> Rgba {
    let (mut color, changes) = match text.split_at(1) {
        (".", _) => return Rgba::hex(0),
        ("#", text) => {
            let (rgb, changes) = text.split_at(6);
            let rgb = u32::from_str_radix(rgb, 16).expect("цвет #RRGGBB");
            (Rgba::opaque(rgb), changes)
        }
        (_, changes) => (own, changes),
    };
    for &[sign, tens, ones] in changes.as_bytes().as_chunks().0 {
        let share = f64::from((tens - b'0') * 10 + ones - b'0') / 100.;
        color = match sign {
            b'+' => color.lightened(share),
            b'-' => color.darkened(share),
            _ => color.alpha(share),
        };
    }
    color
}
