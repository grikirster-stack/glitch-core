//! Чудеса краёв: скелет мурозавра, застывшие потоки лавы, друзы на вершинах.
//! И песок у лагеря, если деревня с городом срезали его карманы.

use super::hidden::HALF;
use super::way::rock;
use super::{Area, Cell, World, CAMP, H, W};
use crate::rng::Rng;
use crate::terrain::{tile::*, wave, Biome};
use alloc::vec::Vec;
use core::f64::consts::PI;

const MURO_SALT: i64 = 0x4d55_524f;
const OBSIDIAN_SALT: i64 = 0x4f42_5349;
const SAND_SALT: i64 = 0x544f_5055;
const CLOSE_SAND_SALT: i64 = 0x434c_4f53;
/// Пещера мурозавра.
const CAVE: (i32, i32) = (28, 9);

/// Скелет в пещере, над ней из земли торчат рёбра-примета.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Murosaur {
    pub cave: Area,
    /// Середина рёбер и ряд самой низкой земли под ними.
    pub mark: Cell,
}

impl World {
    fn beside_village(&self, x: i32, gap: i32) -> bool {
        self.village
            .as_ref()
            .is_some_and(|village| (x - village.cell.x).abs() < HALF + gap)
    }

    pub(super) fn place_murosaur(&mut self) {
        if self.biome != Biome::Bones {
            return;
        }
        let (w, h) = CAVE;
        let mut rng = Rng::new(self.seed ^ MURO_SALT);
        for _ in 0..80 {
            let side = if rng.pick(2) == 0 { 1 } else { -1 };
            let cx = CAMP + side * rng.int(64, 250);
            let cover = rng.int(7, 11);
            let x = cx - w / 2;
            if x < 10 || x + w - 1 > W - 11 || self.beside_village(cx, w / 2 + 12) {
                continue;
            }
            // Потолок считаем от самой низкой земли над пещерой.
            let low = (x - 2..=x + w + 1).map(|x| self.top(x)).max().unwrap();
            let cave = Area {
                x,
                y: low + cover,
                w,
                h,
            };
            if cave.y + h <= H - 13 && self.murosaur_fits(cave) {
                self.carve_murosaur(cave);
                return;
            }
        }
    }

    fn murosaur_fits(&self, cave: Area) -> bool {
        let Area { x, y, w, h } = cave;
        let (right, floor) = (x + w - 1, y + h - 1);
        let cx = (x + right) / 2;
        !self.ruins.iter().any(|ruin| {
            (ruin.cx - cx).abs() < ruin.half + w / 2 + 6
                && ruin.floor > y - 12
                && ruin.floor - 8 < floor + 6
        }) && !self
            .lakes
            .iter()
            .any(|lake| right + 8 > lake.x && x - 8 < lake.x + lake.w)
            && !self.vents.iter().any(|vent| {
                (x - 5..right + 6).contains(&vent.x) && (y - 7..floor + 8).contains(&vent.y)
            })
            && (x - 3..=right + 3)
                .all(|x| (y - 3..=floor + 3).all(|y| !matches!(self.tile(x, y), WATER | LAVA)))
    }

    fn carve_murosaur(&mut self, cave: Area) {
        let floor = cave.y + cave.h - 1;
        // Свод к краям ниже, пол ровный.
        let roof = |x: i32| {
            let t = (f64::from(x - cave.x) + 0.5) / f64::from(cave.w);
            let height = f64::from(cave.h) * (0.7 + 0.3 * wave(PI * t));
            floor - ((height + 0.5) as i32).clamp(3, cave.h) + 1
        };
        for x in cave.x..cave.x + cave.w {
            for y in roof(x)..=floor {
                self.set(x, y, AIR);
            }
            for y in [floor + 1, floor + 2] {
                if !solid(self.tile(x, y)) {
                    self.set(x, y, SANDSTONE);
                }
            }
        }
        self.protect(cave.x, floor + 1, cave.w, 2);
        self.set(cave.x + 1, floor, LIGHT_CRYSTAL);
        self.set(cave.x + cave.w - 2, floor, LIGHT_CRYSTAL);

        // Рёбра стоят там, где земля над пещерой ровнее всего, из равных — ближе к середине.
        let cx = cave.x + cave.w / 2;
        let ground = |x: i32| {
            let rows = (x - 4..=x + 4).map(|x| self.top(x));
            (rows.clone().min().unwrap(), rows.max().unwrap())
        };
        let mark = (cave.x + 5..cave.x + cave.w - 5)
            .min_by_key(|&x| {
                let (high, low) = ground(x);
                (low - high) * 100 + (x - cx).abs()
            })
            .unwrap();
        let low = ground(mark).1;
        // Позвонки от рёбер до свода: копай вдоль костей.
        for y in self.top(mark) + 2..roof(mark) {
            let id = self.tile(mark, y);
            if rock(id) && !matches!(id, GRASS | MOSS) {
                self.set(mark, y, FOSSIL);
            }
        }
        self.murosaur = Some(Murosaur {
            cave,
            mark: Cell { x: mark, y: low },
        });
    }

    /// Застывшие потоки лавы вдоль земли, первые два недалеко от лагеря.
    pub(super) fn place_obsidian_flows(&mut self) {
        if self.biome != Biome::Hell {
            return;
        }
        let mut rng = Rng::new(self.seed ^ OBSIDIAN_SALT);
        let mut placed = 0;
        for _ in 0..80 {
            if placed == 10 {
                break;
            }
            let side = if rng.pick(2) == 0 { 1 } else { -1 };
            let start = CAMP + side * rng.int(26, if placed < 2 { 90 } else { 220 });
            let end = start + side * (rng.int(6, 12) - 1);
            let down = rng.int(0, 3);
            let thick = rng.int(1, 2);
            let (left, right) = (start.min(end), start.max(end));
            let village = self.village.as_ref().is_some_and(|village| {
                let middle = village.cell.x;
                right > middle - HALF - 4 && left < middle + HALF + 4
            });
            if left < 2 || right >= W - 2 || village {
                continue;
            }
            for x in left..=right {
                for y in self.top(x) + down..self.top(x) + down + thick {
                    if y < H - 4 && matches!(self.tile(x, y), GRASS | DIRT | STONE) {
                        self.set(x, y, OBSIDIAN);
                    }
                }
            }
            placed += 1;
        }
    }

    /// Кристаллы на четырёх самых высоких вершинах Гор: друза в скале и шпиль над ней.
    pub(super) fn place_peak_crystals(&mut self) {
        if self.biome != Biome::Mountains {
            return;
        }
        let mut peaks: Vec<(i32, i32)> = (12..W - 12)
            .filter(|&x| (x - CAMP).abs() >= 30 && !self.beside_village(x, 8))
            .map(|x| (self.top(x), x))
            .filter(|&(y, x)| (x - 8..=x + 8).all(|x| self.top(x) >= y) && solid(self.tile(x, y)))
            .collect();
        peaks.sort_unstable();
        for (y, x) in peaks {
            if self.peaks.len() == 4 {
                break;
            }
            if self.peaks.iter().any(|peak| (peak.x - x).abs() < 30) {
                continue;
            }
            self.peaks.push(Cell { x, y });
            let side = if x % 2 == 0 { 1 } else { -1 };
            for (x, y) in [
                (x, y),
                (x - 1, y),
                (x + 1, y),
                (x, y + 1),
                (x + side, y + 1),
            ] {
                if rock(self.tile(x, y)) {
                    self.set(x, y, CRYSTAL_ORE);
                }
            }
            if matches!(self.tile(x, y - 1), AIR | MOSS) {
                self.set(x, y - 1, CRYSTAL_ORE);
            }
        }
    }

    /// На стекло для первых заданий нужно 64 клетки песка в 200 столбцах от лагеря
    /// и 20 — в 80. Где хватает, мир не трогаем.
    pub(super) fn top_up_sand(&mut self) {
        self.add_sand(SAND_SALT, 200, 64, 150);
        self.add_sand(CLOSE_SAND_SALT, 80, 20, 75);
    }

    fn add_sand(&mut self, salt: i64, columns: i32, need: i32, reach: i32) {
        let near = CAMP - columns..CAMP + columns;
        let mut have = near
            .flat_map(|x| (0..H).map(move |y| (x, y)))
            .filter(|&(x, y)| self.tile(x, y) == SAND)
            .count() as i32;
        if have >= need {
            return;
        }
        let mut rng = Rng::new(self.seed ^ salt);
        for _ in 0..80 {
            if have >= need {
                break;
            }
            let side = if rng.chance(0.5) { 1 } else { -1 };
            let cx = CAMP + side * rng.int(24, reach);
            let cy = self.top(cx) + rng.int(4, 14);
            let (hw, hh) = (rng.int(3, 4), rng.int(1, 2));
            if !self.lens_fits(cx, cy, hw, hh) {
                continue;
            }
            for y in cy - hh..=(cy + hh).min(H - 4) {
                let fy = f64::from(y - cy) / (f64::from(hh) + 0.5);
                for x in cx - hw..=cx + hw {
                    let fx = f64::from(x - cx) / f64::from(hw);
                    if fx * fx + fy * fy <= 1.0
                        && y > self.top(x) + 2
                        && matches!(self.tile(x, y), STONE | DIRT | SANDSTONE)
                    {
                        self.set(x, y, SAND);
                        self.added_sand.push(Cell { x, y });
                        have += i32::from((x - CAMP).abs() < columns);
                    }
                }
            }
        }
    }

    /// Линза песка никому не мешает: ни лагерю, ни деревне, ни фундаментам, ни руинам.
    fn lens_fits(&self, x: i32, y: i32, hw: i32, hh: i32) -> bool {
        let touches = |area: &Area, gap: i32| {
            x - hw - gap < area.x + area.w
                && x + hw + gap >= area.x
                && y - hh - gap < area.y + area.h
                && y + hh + gap >= area.y
        };
        let village = self.village.as_ref().is_some_and(|village| {
            let middle = village.cell.x;
            x + hw > middle - HALF - 3 && x - hw < middle + HALF + 4
        });
        (x - CAMP).abs() >= 20 + hw
            && !village
            && !self.protected.iter().any(|area| touches(area, 2))
            && !self.murosaur.is_some_and(|m| touches(&m.cave, 6))
            && !self
                .ruins
                .iter()
                .any(|ruin| (ruin.cx - x).abs() < ruin.half + hw + 4)
            && !self.terminals.iter().any(|terminal| {
                (terminal.cell.x - x).abs() <= hw + 6 && (terminal.cell.y - y).abs() <= hh + 6
            })
    }
}
