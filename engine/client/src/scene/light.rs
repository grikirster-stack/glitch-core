//! Свет часа на мире, как `CanvasModulate` и scripts/ui/emission.gd: цвета умножаются на цвет
//! неба, а мицелий, лава, кристаллы, экраны и лучи светятся сами.
use mur_glitch_core::{
    art::{Atlas, Picture},
    catalog::Rgba,
    sky::{glow_colors, GLOW_GAP},
};
use std::array::from_fn;
use std::collections::HashMap;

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
