//! Силуэты за горизонтом: холмы и даль края, деревья ближе. Запекаются один раз
//! (`SkyBackdrop._bake_far` и `_bake_mid`), цвет им даёт время суток.

use super::hash;
use crate::{
    math::{pow, sin, sqrt},
    terrain::Biome,
};
use alloc::{boxed::Box, vec, vec::Vec};
use core::f64::consts::{PI, TAU};

/// Тона маски. Окна далёкого дома загораются в сумерках: ночник горит до утра,
/// сонное гаснет к середине ночи.
pub const HILL: u8 = 40;
pub const LIGHT: u8 = 80;
pub const DARK: u8 = 120;
pub const OWL: u8 = 160;
pub const SLEEPY: u8 = 180;
/// Прибавка к окну дома тёмного тона.
pub const ON_DARK: u8 = 40;
/// Огонёк на деревьях поближе, ночью светится.
pub const SPARK: u8 = DARK;

fn noise(x: i32, y: i32, salt: u32) -> f64 {
    f64::from(hash(x, y, salt)) / 65535.
}

/// Полоса силуэтов, повторяется по ширине. Низ стоит на горизонте, ноль — пусто.
pub struct Mask {
    pub width: i32,
    pub height: i32,
    pub dots: Box<[u8]>,
    /// Те же точки отрезками одного тона, по рядам: начало, длина и тон.
    pub(super) runs: Vec<Vec<(i32, i32, u8)>>,
}

impl Mask {
    fn new(width: i32, height: i32) -> Self {
        let dots = vec![0; (width * height) as usize].into_boxed_slice();
        Self {
            width,
            height,
            dots,
            runs: Vec::new(),
        }
    }

    fn cut(mut self) -> Self {
        let runs = |row: &[u8]| {
            let mut end = 0;
            let runs = row.chunk_by(|a, b| a == b).map(|run| {
                end += run.len() as i32;
                (end - run.len() as i32, run.len() as i32, run[0])
            });
            runs.filter(|run| run.2 != 0).collect()
        };
        self.runs = self.dots.chunks(self.width as usize).map(runs).collect();
        self
    }

    /// `Image.fill_rect`: за край полосы не выходит.
    fn fill(&mut self, x: i32, y: i32, w: i32, h: i32, tone: u8) {
        let (from, to) = (x.max(0), (x + w).min(self.width));
        for row in y.max(0)..(y + h).min(self.height) {
            if from < to {
                let row = row * self.width;
                self.dots[(row + from) as usize..(row + to) as usize].fill(tone);
            }
        }
    }

    fn disc(&mut self, x: i32, y: i32, radius: i32, tone: u8) {
        for dy in -radius..=radius {
            let half = sqrt((radius * radius - dy * dy).into()) as i32;
            self.fill(x - half, y + dy, half * 2 + 1, 1, tone);
        }
    }

    /// Купол из прямоугольников, `y` — его низ.
    fn dome(&mut self, x: i32, y: i32, half: i32, rows: i32, tone: u8) {
        for row in 0..rows {
            let share = f64::from(row) / f64::from(rows);
            let half = (f64::from(half) * sqrt(1. - share * share)) as i32;
            self.fill(x - half, y - row - 1, half * 2, 1, tone);
        }
    }

    /// Горизонт: круглые кроны, крыши, вершины, шляпки, скалы — у каждого края свои.
    pub fn far(biome: Biome) -> Self {
        let mut mask = Self::new(640, 96);
        let (wide, ground) = (mask.width, mask.height);
        for i in 0..14 {
            let part = |k, span: f64| (noise(i, k, 61) * span) as i32;
            let place = part(1, wide.into());
            let tall = 26 + part(2, 40.);
            let trunk = 6 + part(3, 6.) * 2;
            let crown = trunk * 3 + part(4, 16.);
            let tone = if i % 2 == 0 { LIGHT } else { DARK };
            // Шов периода: край силуэта переходит на другую сторону полосы.
            for x in [place, place - wide, place + wide] {
                match biome {
                    Biome::Snow | Biome::Mountains => {
                        for k in 0..6 {
                            let share = 1. - f64::from(k) / 6.;
                            let half = (f64::from(crown) * 0.5 * share) as i32;
                            let y = ground - tall * (k + 1) / 6 - 4;
                            mask.fill(x - half, y, half * 2, tall / 6 + 4, tone);
                        }
                    }
                    Biome::Bones => {
                        // Столовая гора: бока ступеньками, вершина плоская.
                        for k in 0..4 {
                            let w = crown + 10 - k * 6;
                            let y = ground - tall + k * (tall / 4);
                            mask.fill(x - w / 2, y, w, tall / 4 + 2, tone);
                        }
                    }
                    Biome::Forest => {
                        for j in 0..3 {
                            let x = x + (j - 1) * (trunk + 4);
                            let tall = tall + part(5 + j, 18.);
                            let half = f64::from(trunk / 2 + 5);
                            for row in 0..tall {
                                let half = half * f64::from(row) / f64::from(tall);
                                let half = (half as i32).max(1);
                                mask.fill(x - half, ground - tall + row, half * 2, 1, tone);
                            }
                        }
                    }
                    Biome::Mushroom => {
                        mask.fill(x, ground - tall, trunk / 2 + 2, tall, tone);
                        mask.dome(x + trunk / 4 + 1, ground - tall, crown / 2, 10, tone);
                    }
                    Biome::Hell if i % 5 == 2 => {
                        // Вулкан: конус со срезанной вершиной.
                        let tall = tall + 14;
                        for row in (0..tall).step_by(2) {
                            let share = f64::from(row) / f64::from(tall);
                            let half = 7 + (pow(share, 1.3) * 40.) as i32;
                            mask.fill(x - half, ground - tall + row, half * 2, 2, tone);
                        }
                    }
                    Biome::Hell => {
                        mask.fill(x, ground - tall, trunk, tall, tone);
                        mask.fill(x - 3, ground - tall - 4, trunk + 6, 4, tone);
                    }
                    Biome::City => {
                        let (w, h) = (crown / 2 + 6, tall * 2 / 3);
                        mask.fill(x - w / 2, ground - h, w, h, tone);
                        for k in 0..5 {
                            let eave = w + 4 - k * (w + 4) / 5;
                            let y = ground - h - (k + 1) * 3;
                            mask.fill(x - eave / 2, y, eave, 3, tone);
                        }
                        mask.fill(x + w / 4, ground - h - 20, 4, 12, tone);
                        mask.windows(x - w / 2, w, h, i, tone);
                    }
                    Biome::Meadow => {
                        let radius = 8 + crown / 6;
                        let y = ground - tall / 3 - radius;
                        mask.fill(x - 1, y, 3, ground - y, tone);
                        mask.disc(x, y, radius, tone);
                        let less = radius * 2 / 3;
                        mask.disc(x - less, y + radius / 3, less, tone);
                        mask.disc(x + less, y + radius / 4, less, tone);
                    }
                }
            }
        }
        for x in (0..wide).step_by(4) {
            let wave = sin(TAU * f64::from(x) / f64::from(wide) * 3.) * 0.5 + 0.5;
            let tall = 6 + (wave * 8. + noise(x / 4, 0, 62) * 4.) as i32;
            mask.fill(x, ground - tall, 4, tall, HILL);
        }
        mask.cut()
    }

    /// Окна далёкого дома номер `house`. Тёмных нет вовсе, днём они в тон стены.
    fn windows(&mut self, left: i32, w: i32, h: i32, house: i32, wall: u8) {
        let top = self.height - h;
        let base = if wall == LIGHT { 0 } else { ON_DARK };
        for (column, x) in (left + 3..=left + w - 4).step_by(6).enumerate() {
            for (row, y) in (top + 4..=top + h - 5).step_by(7).enumerate() {
                let chance = noise(house * 37 + column as i32, row as i32, 91);
                if chance >= 0.3 {
                    let window = if chance < 0.3 + 0.2 { OWL } else { SLEEPY };
                    self.fill(x, y, 2, 3, window + base);
                }
            }
        }
    }

    /// Деревья ближе горизонта: сакуры, ёлки, грибы, рёбра великана.
    pub fn middle(biome: Biome) -> Self {
        let mut mask = Self::new(960, 128);
        let ground = mask.height;
        for i in 0..6 {
            let part = |k, salt, span: f64| (noise(i, k, salt) * span) as i32;
            let x = 60 + i * 160 + part(1, 71, 60.);
            let tall = 64 + part(2, 71, 40.);
            match biome {
                Biome::Snow | Biome::Mountains => {
                    mask.fill(x - 3, ground - 14, 6, 14, HILL);
                    for k in 0..4 {
                        let half = 34 - k * 7;
                        let y = ground - 14 - k * (tall / 5);
                        for row in 0..14 {
                            let half = (f64::from(half * row) / 14.) as i32 + 2;
                            mask.fill(x - half, y - 14 + row, half * 2, 1, HILL);
                        }
                        mask.fill(x - half / 2, y - 8, half, 1, LIGHT);
                    }
                }
                Biome::Bones => {
                    for rib in 0..4 {
                        let x = x - 36 + rib * 22;
                        let tall = tall - (rib - 1).abs() * 10;
                        for row in 0..tall {
                            let share = f64::from(row) / f64::from(tall);
                            let x = x + (sin(share * PI * 0.5) * 16.) as i32;
                            mask.fill(x, ground - row, 5, 1, HILL);
                            mask.fill(x, ground - row, 1, 1, LIGHT);
                        }
                    }
                }
                Biome::Forest => {
                    for j in 0..2 {
                        let x = x + (j * 2 - 1) * 34;
                        let tall = tall + 16 + part(4 + j, 71, 30.);
                        mask.fill(x - 2, ground - 10, 4, 10, HILL);
                        for k in 0..5 {
                            let half = 26 - k * 4;
                            let y = ground - 10 - k * (tall / 6);
                            for row in 0..16 {
                                let half = (f64::from(half * row) / 16.) as i32 + 1;
                                mask.fill(x - half, y - 16 + row, half * 2, 1, HILL);
                            }
                            mask.fill(x - half + 2, y - 1, half / 2, 1, LIGHT);
                        }
                    }
                }
                Biome::Mushroom | Biome::Hell => {
                    mask.fill(x - 5, ground - tall, 10, tall, HILL);
                    mask.fill(x + 3, ground - tall, 2, tall, LIGHT);
                    mask.dome(x, ground - tall + 4, 42, 30, HILL);
                    for k in 0..5 {
                        let y = ground - tall - 6 - part(k, 73, 16.);
                        mask.fill(x - 28 + k * 13, y, 3, 2, SPARK);
                    }
                }
                Biome::Meadow | Biome::City => {
                    let radius = 22 + part(3, 71, 8.);
                    let y = ground - tall + radius;
                    mask.fill(x - 4, y, 8, ground - y, HILL);
                    mask.fill(x + 2, y, 2, ground - y, LIGHT);
                    let less = radius * 3 / 4;
                    mask.disc(x, y, radius, HILL);
                    mask.disc(x - less, y + radius / 3, less, HILL);
                    mask.disc(x + less, y + radius / 4, less, HILL);
                    mask.disc(x - radius / 3, y - radius / 2, radius * 2 / 3, HILL);
                    mask.disc(x - radius / 2, y - radius / 2, radius / 3, LIGHT);
                    for k in 0..5 {
                        let x = x - radius + part(k, 74, (radius * 2).into());
                        let y = y - radius / 2 + part(k, 75, radius.into());
                        mask.fill(x, y, 2, 2, SPARK);
                    }
                }
            }
        }
        mask.cut()
    }
}
