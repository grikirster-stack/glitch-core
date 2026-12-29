//! Озёра с песчаными берегами и лёд Снежного края.

use super::hidden::HALF;
use super::{Area, World, CAMP, H, SEA, W};
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::{tile::*, wave, Biome};
use core::f64::consts::PI;

const SALT: i64 = 0x4c61_6b65;
/// Самая глубокая чаша, под ней ещё два ряда песка.
const DEEPEST: i32 = 5;

/// Вода от столбца x шириной w, верхний ряд y.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Lake {
    pub x: i32,
    pub w: i32,
    pub y: i32,
    pub depth: i32,
    /// Сколько рыбы держит лужа двора. У озёр предел считает рыбалка.
    pub fish: Option<i32>,
}

impl Lake {
    /// Вся чаша, вместе с песком по краям.
    pub(crate) fn area(&self) -> Area {
        Area {
            x: self.x,
            y: self.y,
            w: self.w,
            h: self.depth,
        }
    }

    /// Сколько клеток воды в столбце: к середине чаша глубже.
    pub(crate) fn depth_at(&self, x: i32) -> i32 {
        let share = (f64::from(x - self.x) + 0.5) / f64::from(self.w);
        ((f64::from(self.depth) * wave(PI * share) + 0.5) as i32).max(1)
    }
}

impl World {
    /// `share` — во сколько раз озёр больше обычных трёх.
    pub(super) fn place_lakes(&mut self, share: f64) {
        // В Адском краю вместо озёр лава.
        if self.biome == Biome::Hell {
            return;
        }
        let most = (3. * share + 0.5) as usize;
        let mut rng = Rng::new(self.seed ^ SALT);
        for _ in 0..60 * (most / 3).max(1) {
            if self.lakes.len() == most {
                break;
            }
            let w = rng.int(14, 22);
            let x = rng.int(16, W - 16 - w);
            let Some(y) = self.lake_level(x, w) else {
                continue;
            };
            let depth = rng.int(3, DEEPEST);
            let lake = Lake {
                x,
                w,
                y,
                depth,
                fish: None,
            };
            self.dig_lake(lake);
            self.lakes.push(lake);
        }
    }

    /// Уровень воды вровень с самой низкой землёй участка, если место годится.
    fn lake_level(&self, x: i32, w: i32) -> Option<i32> {
        let end = x + w;
        let near = |from: i32, to: i32| end + 6 > from && x - 6 < to;
        let village = self.village.as_ref().is_some_and(|village| {
            let middle = village.cell.x;
            near(middle - HALF - 12, middle + HALF + 12)
        });
        let city = self
            .city
            .as_ref()
            .is_some_and(|city| near(city.span.0, city.span.1));
        if near(CAMP - 40, CAMP + 40) || village || city {
            return None;
        }
        let crowded = self
            .lakes
            .iter()
            .any(|lake| end + 24 > lake.x && x - 24 < lake.x + lake.w);
        let undermined = self
            .ruins
            .iter()
            .any(|ruin| (ruin.cx - (x + end) / 2).abs() < w && ruin.floor < self.top(x) + 14);
        if crowded || undermined {
            return None;
        }
        let rows = (x - 4..=end + 4).map(|x| self.top(x));
        let high = rows.clone().min().unwrap();
        let low = rows.max().unwrap();
        // Пляж срезает землю до уровня воды, а чаша — ещё глубже. Рядом с водой
        // не копаем: раскопка распечатала бы её.
        if low - high > 4
            || low > H - 40
            || self.ruin_under(x - 4, end + 3, low)
            || self.ruin_under(x - 1, end, low + DEEPEST)
            || (x - 8..=end + 8).any(|x| (high - 8..low + 10).any(|y| self.tile(x, y) == WATER))
        {
            return None;
        }
        Some(low)
    }

    /// Мастерская, над которой новая трава в ряду top оставит слишком мало породы.
    pub(super) fn ruin_under(&self, from: i32, to: i32, top: i32) -> bool {
        self.ruins.iter().any(|ruin| {
            ruin.cx + ruin.half + 1 >= from && ruin.cx - ruin.half - 1 <= to && ruin.floor < top + 9
        })
    }

    fn dig_lake(&mut self, lake: Lake) {
        let Lake { x, w, y, depth, .. } = lake;
        for x in x - 4..x + w + 4 {
            for row in (self.top(x) - 1).max(0)..y {
                self.set(x, row, AIR);
            }
            self.surface[x as usize] = y as u8;
            self.set(x, y, SAND);
            self.set(x, y + 1, SAND);
        }
        for x in x..x + w {
            let bottom = y + lake.depth_at(x);
            for row in y..bottom {
                self.set(x, row, WATER);
            }
            self.set(x, bottom, SAND);
            self.set(x, bottom + 1, SAND);
        }
        // Дыры в стенках и дне закрываем песком, чтобы вода не ушла в пещеры.
        for x in x - 1..=x + w {
            for y in y..y + depth + 3 {
                let wet = [(x - 1, y), (x + 1, y), (x, y - 1)]
                    .into_iter()
                    .any(|(x, y)| self.tile(x, y) == WATER);
                if wet && self.tile(x, y) != WATER && !solid(self.tile(x, y)) {
                    self.set(x, y, SAND);
                }
            }
        }
    }

    /// Верхний ряд воды под открытым небом замерзает.
    pub(super) fn freeze_water(&mut self) {
        for x in 0..W {
            let row =
                (SEA - 12..H - 4).find(|&y| self.tile(x, y) == WATER || solid(self.tile(x, y)));
            if let Some(y) = row {
                if self.tile(x, y) == WATER && self.tile(x, y - 1) == AIR {
                    self.set(x, y, ICE);
                }
            }
        }
    }
}
