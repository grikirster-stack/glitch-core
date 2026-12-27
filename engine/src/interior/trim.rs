//! Статичная отделка домов. Разбираем общий с Godot рисунок один раз на комнату.
use super::{c, Inside};
use crate::{
    catalog::Rgba,
    pixels::{Grid, Sheet},
};
use alloc::{collections::BTreeMap, vec::Vec};

pub(super) struct Trim {
    colors: [Option<Rgba>; 128],
    tiles: BTreeMap<&'static str, Vec<&'static str>>,
}

/// Положение и размер полосы пейзажа, её цвет днём и ночью.
pub(super) type Strip = (i32, i32, i32, i32, Rgba, Rgba);

impl Trim {
    pub(super) fn view(&self, biome: crate::terrain::Biome) -> Vec<Strip> {
        let section = alloc::format!("[VIEW_{}]", biome.id());
        self.tiles[section.as_str()]
            .iter()
            .map(|row| {
                let mut fields = row.split_ascii_whitespace();
                let mut number = || fields.next().unwrap().parse::<i32>().unwrap();
                let rect = (number(), number(), number(), number());
                let mut ink = || c(u32::from_str_radix(fields.next().unwrap(), 16).unwrap());
                (rect.0, rect.1, rect.2, rect.3, ink(), ink())
            })
            .collect()
    }

    pub(super) fn new(look: &Inside) -> Self {
        let mut colors = [None; 128];
        let mut tiles = BTreeMap::new();
        let mut lines = include_str!("../../../assets/rooms.txt").lines();
        while let Some(header) = lines.next() {
            if header.is_empty() {
                continue;
            }
            let rows = lines.by_ref().take_while(|line| !line.is_empty());
            if header == "[PALETTE]" {
                for entry in rows {
                    let rgb = u32::from_str_radix(&entry[1..], 16).expect("цвет отделки");
                    colors[entry.as_bytes()[0] as usize] = Some(c(rgb));
                }
            } else {
                tiles.insert(header, rows.collect());
            }
        }
        for (mark, color) in [
            (b'X', look.roof),
            (b'Y', look.roof.darkened(0.24)),
            (b'Z', look.roof.lightened(0.32)),
            (b'D', look.door),
            (b'E', look.door.darkened(0.22)),
            (b'F', look.door.lightened(0.28)),
            (b'U', look.wall.darkened(0.25)),
            (b'V', look.line.darkened(0.25)),
            (b'W', look.wall.darkened(0.12)),
        ] {
            colors[mark as usize] = Some(color);
        }
        Self { colors, tiles }
    }

    pub(super) fn tile(&self, sheet: &mut Sheet, name: &str, x: i32, y: i32) {
        self.paint(sheet, &self.tiles[name], x, y);
    }

    /// Предмет стоит на полу левым нижним углом.
    pub(super) fn place(&self, sheet: &mut Sheet, name: &str, (x, y): (i32, i32)) {
        let rows = &self.tiles[name];
        self.paint(sheet, rows, x, y - rows.len() as i32);
    }

    fn paint(&self, sheet: &mut Sheet, rows: &[&str], x: i32, y: i32) {
        for (dy, row) in rows.iter().enumerate() {
            for (dx, mark) in row.bytes().enumerate() {
                if mark != b'.' {
                    let at = (x + dx as i32, y + dy as i32);
                    sheet.block(at, at, self.colors[mark as usize].expect("краска отделки"));
                }
            }
        }
    }
}
