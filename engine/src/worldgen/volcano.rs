//! Вулкан Адского края: гора с лавовым озером в кратере недалеко от лагеря.

use super::hidden::{Place, HALF as VILLAGE};
use super::{Area, Cell, World, CAMP, SEA, W};
use crate::hash;
use crate::state::State;
use crate::terrain::{tile::*, Biome};
use alloc::vec::Vec;

pub(crate) const SALT: i64 = 0x564f_4c43;
/// Полуширина горы, её высота и полуширина кромки кратера.
pub(crate) const HALF: i32 = 34;
const TALL: i32 = 24;
pub(crate) const RIM: i32 = 7;
/// Ниже этого гора не бывает: места в небе мало, и это уже холм.
const TALL_MIN: i32 = 16;
/// Полуширины рядов лавового озера сверху вниз. Верхний ряд на POOL_TOP ниже кромки.
pub(crate) const POOL: [i32; 5] = [4, 4, 4, 3, 2];
pub(crate) const POOL_TOP: i32 = 2;
/// Столбцы за горой, где она спускается по клетке до природной земли.
const FOOT: i32 = 14;
const SPAN: i32 = HALF + FOOT;
/// От лагеря до середины горы.
const FROM: i32 = 68;
const TO: i32 = 270;
/// Серных пятен на голых склонах, каждое два столбца на две клетки. Больше нельзя: гора
/// у лагеря, и бомба стала бы выгоднее копания.
const SULFUR_SPOTS: i32 = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Volcano {
    /// Середина горы.
    pub x: i32,
    /// Ряд кромки кратера.
    pub peak: i32,
    /// Ряд подножия.
    pub base: i32,
}

impl Volcano {
    /// Цель у кромки, на один столбец внутрь от края со стороны лагеря.
    pub fn rim(&self) -> Cell {
        let side = if self.x < W / 2 { 1 } else { -1 };
        Cell {
            x: self.x + side * (RIM - 1),
            y: self.peak - 1,
        }
    }

    /// Верхняя твёрдая клетка горы в столбце, в кратере — дно под лавой.
    pub fn top(&self, x: i32) -> i32 {
        let d = (x - self.x).abs();
        let height = self.base - self.peak;
        match d {
            0..=4 => {
                let rows = POOL.iter().filter(|&&half| d <= half).count() as i32;
                self.peak + POOL_TOP + rows
            }
            5 => self.peak + 1,
            6..=RIM => self.peak,
            _ if d <= HALF => self.peak + descent(height, d - RIM),
            _ => self.base + d - HALF,
        }
    }

    /// Клетки лавового озера.
    pub fn pool(&self) -> impl Iterator<Item = Cell> {
        let Self { x, peak, .. } = *self;
        (peak + POOL_TOP..)
            .zip(POOL)
            .flat_map(move |(y, half)| (x - half..=x + half).map(move |x| Cell { x, y }))
    }

    /// Обшивка кратера в две клетки и кромка. Порядок как в Volcano.shell_cells,
    /// чтобы после взрыва оповещать соседей проломов в той же очереди.
    pub(crate) fn shell(&self) -> Vec<Cell> {
        let pool: Vec<_> = self.pool().collect();
        let mut cells = Vec::new();
        let mut add = |c| {
            if !pool.contains(&c) && !cells.contains(&c) {
                cells.push(c);
            }
        };
        for c in &pool {
            for x in c.x - 2..=c.x + 2 {
                for y in c.y..=c.y + 2 {
                    add(Cell { x, y });
                }
            }
        }
        for dx in POOL[0] + 1..=RIM {
            for x in [self.x - dx, self.x + dx] {
                for y in self.top(x)..=self.peak + POOL_TOP {
                    add(Cell { x, y });
                }
            }
        }
        cells
    }
}

/// round(height * (n / 27)^0,75) в целых числах, чтобы не зависеть от pow процессора.
/// Слева в сравнении число нечётное, справа чётное, поэтому ровно половины не бывает.
fn descent(height: i32, n: i32) -> i32 {
    let (height, n) = (i64::from(height), i64::from(n));
    let width = i64::from(HALF - RIM);
    let below = |k: &i64| (2 * k - 1).pow(4) * width.pow(3) < 16 * height.pow(4) * n.pow(3);
    (1..=height).take_while(below).count() as i32
}

impl World {
    /// Ближайшее к лагерю свободное место. Сторона без деревни раньше: дорога в Мурград
    /// не должна вести через кратер.
    pub(super) fn place_volcano(&mut self) {
        if self.biome != Biome::Hell {
            return;
        }
        let side = match &self.village {
            Some(village) if village.cell.x > CAMP => -1,
            None if hash::int(self.seed ^ SALT) % 2 != 0 => -1,
            _ => 1,
        };
        self.volcano = [side, -side]
            .into_iter()
            .flat_map(|side| (FROM..=TO).step_by(2).map(move |d| CAMP + side * d))
            .find_map(|x| self.plan_volcano(x));
        if let Some(volcano) = self.volcano {
            self.raise(volcano);
        }
    }

    fn plan_volcano(&self, x: i32) -> Option<Volcano> {
        let (left, right) = (x - SPAN, x + SPAN);
        if left < 8 || right > W - 9 {
            return None;
        }
        let mut rows: Vec<i32> = (x - HALF..=x + HALF).map(|x| self.top(x)).collect();
        rows.sort_unstable();
        let base = rows[rows.len() / 2].min(SEA);
        let peak = (base - TALL).max(12);
        let body = Area {
            x: left,
            y: 0,
            w: right - left + 1,
            h: base + 4,
        };
        let village = self.village.as_ref().is_some_and(|village| {
            // Над деревней в пещере гора не мешает, лишь бы не засыпала колодец.
            let (place, gap) = match village.place {
                Place::Deep => (self.way_start(village), SPAN + 6),
                _ => (village.cell.x, VILLAGE + SPAN + 4),
            };
            (x - place).abs() < gap
        });
        let lake = self
            .lakes
            .iter()
            .any(|lake| right + 2 > lake.x && left - 2 < lake.x + lake.w);
        // Руины, вентиляцию и терминалы у самой земли гора завалила бы. Глубокие ей не мешают.
        let ruin = self.ruins.iter().any(|ruin| {
            (ruin.cx - x).abs() < ruin.half + SPAN && ruin.floor < self.top(ruin.cx) + 10
        });
        let terminals = self.terminals.iter().map(|terminal| &terminal.cell);
        let buried =
            self.vents.iter().chain(terminals).any(|cell| {
                (left - 2..right + 3).contains(&cell.x) && cell.y < self.top(cell.x) + 8
            });
        if base - peak < TALL_MIN
            || village
            || lake
            || ruin
            || buried
            || self.protected.iter().any(|area| area.intersects(&body))
        {
            return None;
        }
        // Природный холм не затыкает кратер, над землёй чистое небо.
        let clear = (left..=right).all(|c| {
            let top = self.top(c);
            ((c - x).abs() > 13 || top >= peak + 10)
                && ((peak - 4).max(0)..top.min(SEA)).all(|y| self.tile(c, y) == AIR)
        });
        clear.then_some(Volcano { x, peak, base })
    }

    /// Насыпать гору не ниже природной земли, обложить кратер обсидианом и залить лавой.
    fn raise(&mut self, volcano: Volcano) {
        let sulfur = self.sulfur_cells(volcano);
        for x in volcano.x - SPAN..=volcano.x + SPAN {
            let (was, top) = (self.top(x), volcano.top(x));
            if top >= was {
                continue;
            }
            for y in top..was {
                let rock = if sulfur.contains(&Cell { x, y }) {
                    SULFUR_ORE
                } else {
                    self.lava_rock(volcano, x, y, top)
                };
                self.set(x, y, rock);
            }
            if self.tile(x, was) == GRASS {
                self.set(x, was, DIRT);
            }
            self.surface[x as usize] = top as u8;
        }
        for Cell { x, y } in volcano.shell() {
            self.set(x, y, OBSIDIAN);
        }
        for Cell { x, y } in volcano.pool() {
            self.set(x, y, LAVA);
        }
    }

    /// Серные пятна по очереди справа и слева от кратера, вдоль склона.
    fn sulfur_cells(&self, volcano: Volcano) -> Vec<Cell> {
        let part = |a: i32, b: i32, n: u32| (hash::vector3i(a, b, self.seed ^ SALT) % n) as i32;
        let mut cells = Vec::new();
        for spot in 0..SULFUR_SPOTS {
            let side = if spot % 2 == 0 { 1 } else { -1 };
            let from = RIM + 2 + spot / 2 * 6 + part(spot, 2000, 4);
            let under = part(spot, 2001, 2);
            for d in from..from + 2 {
                let x = volcano.x + side * d;
                let y = volcano.top(x) + under;
                cells.extend([Cell { x, y }, Cell { x, y: y + 1 }]);
            }
        }
        cells
    }

    /// Верх горы — голая скала с подтёками обсидиана, низ в траве. Под самым кратером
    /// кристаллы.
    fn lava_rock(&self, volcano: Volcano, x: i32, y: i32, top: i32) -> u8 {
        let Volcano { peak, base, .. } = volcano;
        let part = |a: i32, b: i32| hash::vector3i(a, b, self.seed ^ SALT) % 100;
        let bare = top < peak + (base - peak) * 6 / 10;
        match y - top {
            0 if !bare => GRASS,
            1 | 2 if !bare => DIRT,
            0 | 1 if part(x / 2, 7) < 30 => OBSIDIAN,
            _ if (x - volcano.x).abs() <= 6
                && (peak + 10..=peak + 16).contains(&y)
                && part(x, y) < 16 =>
            {
                CRYSTAL_ORE
            }
            _ => STONE,
        }
    }

    /// Гора за краем экрана, поэтому на неё показывает табличка у лагеря.
    pub(super) fn place_volcano_sign(&mut self) {
        let Some(volcano) = self.volcano else {
            return;
        };
        let right = volcano.x > CAMP;
        // Первая табличка к Мурграду стоит в 24 столбцах, с той же стороны встаём поодаль.
        let beside = self
            .village
            .as_ref()
            .is_some_and(|village| (village.cell.x > CAMP) == right);
        let distance = if beside { 32 } else { 21 };
        let (x, title) = if right {
            (CAMP + distance, "Вулкан →")
        } else {
            (CAMP - distance, "← Вулкан")
        };
        let before = self.signs.len();
        self.place_way_sign(
            x,
            title,
            "Впереди вулкан! Гора гудит — жди извержения: падают горячие камни, \
             а в них обсидиан и сера",
        );
        self.volcano_sign = (self.signs.len() > before).then_some(before);
    }
}
