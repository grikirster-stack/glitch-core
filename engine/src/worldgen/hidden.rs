//! Где мир прячет Мурград: на траве, на летучем острове или в глубокой пещере.

use super::{Cell, World, CAMP, H, SEA, W};
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::Biome;
use alloc::vec::Vec;

const SALT: i64 = 0x4849_4445;
/// Полуширина улицы деревни.
pub(super) const HALF: i32 = 50;
/// Толщина острова, каменное брюшко под ним и просвет до земли.
pub(super) const ISLAND: (i32, i32, i32) = (11, 5, 6);
/// Высота свода пещеры.
pub(super) const CAVE: i32 = 16;
/// Дальние сдвиги от лагеря, с которого деревню не видно. Берём оба знака.
const FAR: [i32; 10] = [110, 125, 140, 155, 170, 185, 200, 215, 230, 245];
/// Пол пещеры под самой низкой травой. Сначала пробуем эти глубины, потом остальные.
const DEPTHS: [i32; 6] = [36, 44, 52, 60, 30, 68];

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Place {
    Surface,
    Sky,
    Deep,
}

/// Столбцы под островом и ряд новой травы на дне ложбины.
#[derive(Clone, Copy)]
pub(super) struct Hollow {
    pub left: i32,
    pub right: i32,
    pub ground: i32,
}

/// Кампания идёт на сиде 31337, её главы стоят у деревни на траве.
pub(super) fn place(seed: i64, biome: Biome) -> Place {
    if seed == 31337 {
        return Place::Surface;
    }
    let [surface, sky, deep] = match biome {
        Biome::Meadow => [0.4, 0.3, 0.3],
        Biome::Snow => [0.25, 0.25, 0.5],
        Biome::Mushroom => [0.3, 0.3, 0.4],
        Biome::City => [1.0, 0.0, 0.0],
        Biome::Mountains | Biome::Hell => [0.2, 0.5, 0.3],
        Biome::Forest => [0.5, 0.2, 0.3],
        Biome::Bones => [0.3, 0.2, 0.5],
    };
    let roll = f64::from(Rng::new(seed ^ SALT).randf());
    if roll < surface {
        Place::Surface
    } else if roll < surface + sky {
        Place::Sky
    } else if roll < surface + sky + deep {
        Place::Deep
    } else {
        Place::Surface
    }
}

fn inside(cx: i32) -> bool {
    cx - HALF - 4 >= 4 && cx + HALF + 4 <= W - 5
}

impl World {
    /// Ложбина под островом срежет землю, поэтому руины обходят её заранее.
    pub(super) fn sky_hollow(&self) -> Option<Hollow> {
        if self.refuge != Some(Place::Sky) {
            return None;
        }
        let site = self.sky_site()?;
        Some(Hollow {
            left: site.x - HALF - 2,
            right: site.x + HALF + 2,
            ground: site.y + ISLAND.0 + ISLAND.1 + ISLAND.2,
        })
    }

    fn far_sites(&self) -> Vec<i32> {
        let mut offsets: Vec<i32> = FAR.into_iter().flat_map(|x| [x, -x]).collect();
        Rng::new(self.seed ^ (SALT + 1)).shuffle(&mut offsets);
        offsets
            .into_iter()
            .map(|x| CAMP + x)
            .filter(|&cx| inside(cx))
            .collect()
    }

    /// Самая высокая и самая низкая трава под деревней с запасом по краям.
    fn ground_span(&self, cx: i32, half: i32) -> (i32, i32) {
        let rows = &self.surface[(cx - half) as usize..=(cx + half) as usize];
        let high = rows.iter().min().unwrap();
        let low = rows.iter().max().unwrap();
        (i32::from(*high), i32::from(*low))
    }

    /// Остров встаёт там, где земля ниже всего.
    pub(super) fn sky_site(&self) -> Option<Cell> {
        let mut best = None;
        let mut lowest = -1;
        for x in self.far_sites() {
            let (high, low) = self.ground_span(x, HALF + 3);
            // Над морем лиане не на что опереться.
            if low <= SEA + 4 && high > lowest {
                lowest = high;
                let y = (high - 18).max(20);
                best = Some(Cell { x, y });
            }
        }
        best
    }

    /// Пещера с норой не задевает лаву, руины и вентиляцию. Если мешают на всех местах,
    /// сдвигаем её, а потом пробуем промежуточные глубины.
    pub(super) fn deep_site(&self) -> Option<Cell> {
        let sites = self.far_sites();
        let fine: Vec<i32> = (30..=68)
            .step_by(2)
            .filter(|d| !DEPTHS.contains(d))
            .collect();
        for depths in [&DEPTHS[..], &fine] {
            for shift in [0, 24, -24, 48, -48] {
                for x in sites.iter().map(|x| x + shift) {
                    if shift != 0 && ((x - CAMP).abs() < FAR[0] || !inside(x)) {
                        continue;
                    }
                    if let Some(y) = self.deep_floor(x, depths) {
                        return Some(Cell { x, y });
                    }
                }
            }
        }
        None
    }

    fn deep_floor(&self, cx: i32, depths: &[i32]) -> Option<i32> {
        let low = self.ground_span(cx, HALF + 3).1;
        depths.iter().map(|deep| low + deep).find(|floor| {
            let bottom = floor + 18;
            let top = floor - CAVE - 4;
            bottom < 124
                && !self.ruins.iter().any(|ruin| {
                    (ruin.cx - cx).abs() <= HALF + 12
                        && ruin.floor >= top - 1
                        && ruin.floor - 7 <= bottom
                })
                && !self.vents.iter().any(|vent| {
                    (vent.x - cx).abs() <= HALF + 4 && (top - 3..=bottom + 3).contains(&vent.y)
                })
        })
    }

    /// Место на траве: ровнее всего, без воды, не над мелкой руиной и вентиляцией.
    pub(super) fn meadow_site(&self) -> Option<i32> {
        let mut best = None;
        let mut flattest = i32::MAX;
        for cx in near_sites() {
            let (high, low) = self.ground_span(cx, HALF);
            // Над улицей ещё висит островок звездочёта.
            if low > SEA || high < 35 || self.undermined(cx, high) {
                continue;
            }
            if low - high < flattest {
                flattest = low - high;
                best = Some(cx);
            }
        }
        best
    }

    /// В горах ровного места нет, тогда вырезаем долину на средней высоте.
    /// wet — разрешить столбцы ниже моря, но выбрать место, где их меньше всего.
    pub(super) fn valley_site(&self, wet: bool) -> Option<Cell> {
        let mut best = None;
        let mut flattest = i32::MAX;
        for x in near_sites() {
            let rows = (x - HALF..=x + HALF).map(|x| self.top(x));
            let sunk = rows.clone().filter(|&y| y > SEA).count() as i32;
            if sunk > 0 && !wet {
                continue;
            }
            // Среднее по 101 столбцу, ровно половины при делении на нечётное не бывает.
            let sum: i32 = rows.sum();
            let y = ((2 * sum + 101) / 202).clamp(35, SEA - 1);
            if self.undermined(x, y) {
                continue;
            }
            let (high, low) = self.ground_span(x, HALF);
            let rough = sunk * H + low - high;
            if rough < flattest {
                flattest = rough;
                best = Some(Cell { x, y });
            }
        }
        best
    }

    /// Под улицей на этой высоте руина или вентиляция, их засыпала бы нора разведчика.
    fn undermined(&self, cx: i32, floor: i32) -> bool {
        self.ruins
            .iter()
            .any(|ruin| (ruin.cx - cx).abs() <= HALF + 8 && ruin.floor <= floor + 22)
            || self
                .vents
                .iter()
                .any(|vent| (vent.x - cx).abs() <= HALF + 2 && vent.y <= floor + 18)
    }
}

/// Все места в пределах карты: самое дальнее кончается в столбце 546.
fn near_sites() -> impl Iterator<Item = i32> {
    [80, 100, 124, 150, 176]
        .into_iter()
        .flat_map(|x| [CAMP + x, CAMP - x])
}
