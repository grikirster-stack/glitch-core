//! Свет часа на мире, как `CanvasModulate` и scripts/ui/emission.gd: цвета умножаются на цвет
//! неба, а мицелий, лава, кристаллы, экраны и лучи светятся сами.
use mur_glitch_core::{
    art::{Atlas, Picture},
    catalog::Rgba,
    glow::{fade, SIDE},
    sky::{glow_colors, GLOW_GAP},
};
use std::array::from_fn;
use std::collections::HashMap;
use std::ops::Range;

/// Прозрачнее этого точка не светится.
const DENSE: u8 = 250;

/// Картинка клетки под этим светом, точки 0xAARRGGBB.
pub(super) struct Tile {
    pub dots: [u32; 256],
    /// Сквозь неё ничего не видно.
    pub solid: bool,
}

pub(super) struct Light {
    /// Байт каждого канала после умножения на цвет неба.
    parts: [[u8; 256]; 3],
    glow: [Rgba; 17],
    /// Какие из них искать у точки, по старшим битам её цвета.
    near: Vec<u32>,
    pub backs: Vec<Tile>,
    pub tiles: Tiles,
    /// Плотность ореола по точкам его картинки, 0..=255.
    pub fade: Box<[[u8; SIDE]; SIDE]>,
    /// Ряды клеток кадра: от какой до какой точки в них что-то видно сквозь туман.
    pub seen: Vec<Range<usize>>,
}

/// Освещённые картинки атласа: в кадре одни и те же стоят десятки раз.
pub(super) type Tiles = HashMap<u16, Tile>;

/// Ячейка цвета в таблице свечения: по четыре старших бита канала.
fn cell([r, g, b]: [u8; 3]) -> usize {
    usize::from(r >> 4) << 8 | usize::from(g >> 4) << 4 | usize::from(b >> 4)
}

fn close(color: [u8; 3], glow: Rgba, gap: f32) -> bool {
    let parts = [glow.r, glow.g, glow.b];
    (0..3).all(|i| (f32::from(color[i]) / 255. - parts[i]).abs() < gap)
}

impl Light {
    pub fn new() -> Self {
        let glow = glow_colors();
        let mark = |i: usize| {
            // Половина ячейки таблицы и сам допуск.
            let reach = GLOW_GAP + 8. / 255.;
            let middle = [i >> 8, i >> 4 & 15, i & 15].map(|part| part as u8 * 16 + 8);
            let near = |bit: usize| u32::from(close(middle, glow[bit], reach)) << bit;
            (0..glow.len()).map(near).sum()
        };
        Self {
            parts: [[0; 256]; 3],
            glow,
            near: (0..4096).map(mark).collect(),
            backs: Vec::new(),
            tiles: HashMap::new(),
            fade: Box::new(from_fn(|row| from_fn(|column| fade(column, row)))),
            seen: Vec::new(),
        }
    }

    /// Свет сменился: старые картинки больше не годятся.
    pub fn turn(&mut self, ambient: Rgba, backs: &[Picture]) {
        let parts = [ambient.r, ambient.g, ambient.b]
            .map(|light| from_fn(|part| (part as f32 * light).round() as u8));
        if parts != self.parts {
            self.parts = parts;
            self.tiles.clear();
            self.backs = backs.iter().map(|back| self.lit(back, false)).collect();
        }
    }

    /// Цвет под этим светом. `glowing` — рисунок на материале свечения, как тайлы и постройки.
    /// Котик и вещи на земле ночью просто темнеют.
    pub fn on(&self, [r, g, b, a]: [u8; 4], glowing: bool) -> [u8; 4] {
        if glowing && a >= DENSE && self.glows([r, g, b]) {
            return [r, g, b, a];
        }
        let [red, green, blue] = &self.parts;
        [
            red[usize::from(r)],
            green[usize::from(g)],
            blue[usize::from(b)],
            a,
        ]
    }

    fn glows(&self, color: [u8; 3]) -> bool {
        let near = self.near[cell(color)];
        near != 0 && {
            let same = |bit: usize| near >> bit & 1 != 0 && close(color, self.glow[bit], GLOW_GAP);
            (0..self.glow.len()).any(same)
        }
    }

    fn lit(&self, picture: &Picture, glowing: bool) -> Tile {
        let dot = |i: usize| {
            let [r, g, b, a] = self.on(picture.0[i], glowing);
            u32::from_be_bytes([a, r, g, b])
        };
        Tile {
            dots: from_fn(dot),
            solid: picture.0.iter().all(|dot| dot[3] == 255),
        }
    }

    /// Освещает картинку атласа, если её ещё не показывали. Воздуха в атласе нет.
    pub fn light_up(&mut self, atlas: &Atlas, slot: u16) {
        if let Some(picture) = atlas.tiles.get(usize::from(slot)) {
            if !self.tiles.contains_key(&slot) {
                let tile = self.lit(picture, true);
                self.tiles.insert(slot, tile);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn night_dims_the_world_but_not_the_lava() {
        let mut light = Light::new();
        light.turn(Rgba::rgb(0.25, 0.2, 0.3), &[]);
        let lava = [0xff, 0x7a, 0x2e, 255];
        let [white, clay] = [[255; 4], [0xb5, 0x8a, 0x72, 255]];
        assert_eq!(light.on(lava, true), lava);
        assert_eq!(
            light.on([0xfd, 0x78, 0x30, 255], true)[0],
            0xfd,
            "в пределах допуска"
        );
        assert_eq!(
            light.on([0xfb, 0x7a, 0x2e, 255], true)[0],
            63,
            "уже другой цвет"
        );
        assert_eq!(light.on(clay, true), [45, 28, 34, 255]);
        // Полупрозрачное не светится, белый котик ночью серый.
        assert_eq!(light.on([255, 255, 255, 120], true), [64, 51, 77, 120]);
        assert_eq!(light.on(white, true), white);
        assert_eq!(light.on(white, false), [64, 51, 77, 255]);
    }

    #[test]
    fn every_glowing_colour_is_found_by_the_table() {
        let mut light = Light::new();
        light.turn(Rgba::rgb(0., 0., 0.), &[]);
        for glow in glow_colors() {
            let byte = |part: f32| (part * 255.).round() as u8;
            let color = [byte(glow.r), byte(glow.g), byte(glow.b), 255];
            assert_eq!(light.on(color, true), color);
        }
    }
}
