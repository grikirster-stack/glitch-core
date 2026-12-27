//! Горнолыжный курорт Снежного края: площадка старта, склон, трамплин и канатка.

use super::hidden::HALF;
use super::{Cell, Machine, Sign, World, CAMP, H, SEA, W};
use crate::state::State;
use crate::terrain::tile::*;
use alloc::{format, string::ToString};

const WIDTH: i32 = 62;
/// Площадка старта на столько рядов выше пола.
const TOP: i32 = 16;

/// Нижняя станция в столбце x, пол курорта в ряду floor.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Resort {
    pub x: i32,
    pub floor: i32,
}

impl Resort {
    /// Столбы под площадкой, склоном, выкатом и трамплином, башня лифта.
    pub(crate) const POSTS: [i32; 6] = [7, 12, 16, 20, 25, 59];
    /// Внизу каждого проход такой высоты: дорога по земле идёт под курортом.
    pub(crate) const ARCH: i32 = 3;
}

impl World {
    pub(super) fn place_resort(&mut self) {
        let Some(Resort { x, floor }) = self.resort_site() else {
            return;
        };
        for col in x - 1..x + WIDTH - 1 {
            for y in floor - TOP - 6..floor {
                self.set(col, y, AIR);
            }
            for y in floor..(floor + 4).max(self.top(col) + 1) {
                let material = match y - floor {
                    0 => SNOW,
                    1..=3 => DIRT,
                    _ => STONE,
                };
                self.set(col, y, material);
            }
            self.surface[col as usize] = floor as u8;
        }
        self.tree_spots
            .retain(|&spot| !(x - 3..=x + WIDTH + 1).contains(&i32::from(spot)));

        let top = floor - TOP;
        for dx in 1..8 {
            self.set(x + dx, top, STONE);
        }
        for k in 0..10 {
            self.set(x + 8 + k, top + k, SNOW_RAMP_L);
        }
        let tops = [top + 1, top + 5, top + 9, floor - 5, floor - 7, top + 2];
        for (dx, from) in Resort::POSTS.into_iter().zip(tops) {
            for y in from..floor - Resort::ARCH {
                self.set(x + dx, y, STONE);
            }
        }
        for dx in 18..25 {
            self.set(x + dx, floor - 6, SNOW);
        }
        self.set(x + 24, floor - 7, SNOW_RAMP_R);
        self.set(x + 25, floor - 8, SNOW_RAMP_R);
        // Посадочный склон: горка и снег под ней до пола.
        for k in 0..5 {
            self.set(x + 45 + k, floor - 5 + k, SNOW_RAMP_L);
            for y in floor - 4 + k..floor {
                self.set(x + 45 + k, y, SNOW);
            }
        }

        let at = |dx: i32, y: i32| Cell { x: x + dx, y };
        let stations = [
            at(0, floor - 1),
            at(0, top - 1),
            at(58, top - 1),
            at(58, floor - 1),
        ];
        for cell in stations {
            self.place_machine(cell, Machine::Pylon);
        }
        for pair in stations.windows(2) {
            self.cables.push((pair[0], pair[1]));
        }
        self.cabins.push(stations[3]);
        self.place_machine(at(3, floor - 1), Machine::SkiRental);
        self.place_machine(at(53, floor - 1), Machine::Scoreboard);
        // Рычаг включён, огонёк светит в опору — гондола ходит сама.
        self.place_machine(at(2, top - 1), Machine::Lever { on: true });
        self.place_machine(at(4, top - 1), Machine::Ember { dir: 2, coal: 4 });

        self.place_sign(Sign {
            cell: at(-2, floor - 1),
            title: "Горнолыжный курорт".to_string(),
            notice: "Курорт котиков! Прокат — санки, лыжи, доска за рыбок. Гондола наверх — E у \
                     опоры. Садись на склон по ходу — мягко"
                .to_string(),
        });
        let side = (x - CAMP).signum();
        let post = CAMP + side * 22;
        self.place_sign(Sign {
            cell: Cell {
                x: post,
                y: self.top(post) - 1,
            },
            title: if side > 0 {
                "Курорт →"
            } else {
                "← Курорт"
            }
            .to_string(),
            notice: format!(
                "Горнолыжный курорт — в {} шагах: склон, трамплин и канатка",
                (x - CAMP).abs()
            ),
        });
        self.resort = Some(Resort { x, floor });
    }

    /// Табличка встаёт только на свободное место.
    pub(super) fn place_sign(&mut self, sign: Sign) {
        if self.tile(sign.cell.x, sign.cell.y) == AIR {
            self.signs.push(sign);
        }
    }

    /// С другой стороны лагеря от Мурграда, где меньше всего копать и подсыпать.
    /// Не нашлось — с той же стороны, за деревней.
    fn resort_site(&self) -> Option<Resort> {
        let village = self.village.as_ref().map(|village| village.cell.x);
        let away = if village.is_some_and(|x| x > CAMP) {
            -1
        } else {
            1
        };
        [away, -away].into_iter().find_map(|side| {
            let mut best = None;
            let mut cheapest = i32::MAX;
            for d in 40..W / 2 - WIDTH - 4 {
                let x = if side > 0 { CAMP + d } else { CAMP - d - WIDTH };
                let columns = (x - 1) as usize..(x + WIDTH - 1) as usize;
                let mut rows = [0; WIDTH as usize];
                rows.copy_from_slice(&self.surface[columns]);
                rows.sort_unstable();
                let floor = i32::from(rows[rows.len() / 2]);
                if !(TOP + 10..=SEA - 2).contains(&floor)
                    || !self.resort_fits(x - 3, x + WIDTH + 2, village)
                    || self.ruin_under(x - 1, x + WIDTH - 2, floor)
                {
                    continue;
                }
                let work: i32 = rows.iter().map(|&y| (i32::from(y) - floor).abs()).sum();
                // При равной работе — ближе к лагерю.
                if work + d / 8 < cheapest {
                    cheapest = work + d / 8;
                    best = Some(Resort { x, floor });
                }
            }
            best
        })
    }

    fn resort_fits(&self, from: i32, to: i32, village: Option<i32>) -> bool {
        let clear = |a: i32, b: i32, gap: i32| from >= b + gap || to <= a - gap;
        clear(CAMP - 20, CAMP + 20, 12)
            && village.is_none_or(|x| clear(x - HALF - 3, x + HALF + 4, 12))
            && self
                .lakes
                .iter()
                .all(|lake| clear(lake.x, lake.x + lake.w, 6))
            && (from.max(0)..to.min(W)).all(|x| {
                let rows = (self.top(x) - 8).max(0)..(self.top(x) + 2).min(H);
                rows.into_iter()
                    .all(|y| !matches!(self.tile(x, y), WATER | ICE | LAVA))
            })
    }
}
