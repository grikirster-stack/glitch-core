//! Дорога в спрятанный Мурград: лианы с краёв острова или колодец в пещеру.

use super::hidden::{Place, CAVE, HALF};
use super::{clamp, Cell, Sign, Village, World, CAMP, H, W};
use crate::state::State;
use crate::terrain::tile::*;
use alloc::{format, string::ToString, vec::Vec};

/// Лиана начинается на столько рядов выше земли, на которой растёт её сакура.
const LIFT: i32 = 4;
/// Свободные места улицы для колодца, сдвиги от середины деревни.
const LEFT: [i32; 5] = [-37, -35, -39, -51, -50];
const RIGHT: [i32; 4] = [40, 41, 39, 42];
/// Правый конец пещеры — в последнюю очередь.
const LAST: [i32; 2] = [51, 50];

/// Колодец — столбец воздуха от верхней до нижней клетки.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Well {
    pub x: i32,
    pub top: i32,
    pub bottom: i32,
}

/// Лианы и сакуры, на которых они висят. Сажает их шаг растений.
#[derive(Clone, Debug, Default, Eq, PartialEq, State)]
pub struct Way {
    pub well: Option<Well>,
    /// Клетки земли под сакурами.
    pub trees: Vec<Cell>,
    /// Номер лианы среди деревенских и номер её сакуры.
    pub lianas: Vec<(usize, usize)>,
    /// Номера этих сакур в World::plants.
    pub plants: Vec<usize>,
}

impl World {
    pub(super) fn place_way(&mut self) {
        let Some(village) = &self.village else {
            return;
        };
        let cell = village.cell;
        match village.place {
            Place::Surface => (),
            Place::Sky => self.hang_from_island(cell),
            Place::Deep => self.dig_well(cell),
        }
    }

    /// Лиана свисает сразу за краем: наверху шаг к острову — и котик на траве.
    fn hang_from_island(&mut self, island: Cell) {
        for side in [-1, 1] {
            let edge = island.x + side * (HALF + 2);
            let x = edge + side;
            if !(4..W - 4).contains(&x) {
                continue;
            }
            let top = island.y - LIFT;
            let ground = (top..H - 1)
                .find(|&y| self.tile(x, y) != AIR)
                .unwrap_or(H - 1);
            // Гора у края выше острова, туда просто заходят.
            if ground - top >= LIFT + 3 {
                self.hang_way(x, top, ground, Cell { x: edge, ..island });
            }
        }
    }

    fn hang_way(&mut self, x: i32, top: i32, bottom: i32, tree: Cell) {
        self.way
            .lianas
            .push((self.village_lianas.len(), self.way.trees.len()));
        self.hang(x, top, bottom);
        self.way.trees.push(tree);
    }

    /// Колодец от травы до улицы. Внизу мягкий мох, упасть не больно.
    fn dig_well(&mut self, village: Cell) {
        let to_camp = if village.x < CAMP { 1 } else { -1 };
        let (near, far) = if to_camp > 0 {
            (&RIGHT[..], &LEFT[..])
        } else {
            (&LEFT[..], &RIGHT[..])
        };
        // Лиана звездочёта свисает до травы. Колодец под ней продлевает её вниз.
        let star = self.village_lianas[0].top;
        for offset in near.iter().chain(far).chain(&LAST) {
            let x = village.x + offset;
            if !self.well_fits(x, village.y) {
                continue;
            }
            let tree = [-to_camp, to_camp]
                .into_iter()
                .find(|side| self.well_tree_fits(x, x + side));
            if x != star.x && tree.is_none() {
                continue;
            }
            let top = self.top(x);
            for y in top..village.y {
                self.set(x, y, AIR);
            }
            // Кочка у устья — ступенька перед обрывом, на неё котик сам не запрыгнет.
            for x in x - 2..=x + 2 {
                let y = self.top(x) - 1;
                if self.tile(x, y) == MOSS {
                    self.set(x, y, AIR);
                }
            }
            self.way.well = Some(Well {
                x,
                top,
                bottom: village.y - 1,
            });
            if x == star.x {
                self.village_lianas[0].len = village.y - star.y;
            } else if let Some(side) = tree {
                let ground = self.top(x + side);
                let tree = Cell {
                    x: x + side,
                    y: ground,
                };
                self.hang_way(x, top.min(ground) - LIFT, village.y, tree);
            }
            return;
        }
    }

    /// Сверху земля под открытым небом, до улицы порода или пещера. Ни воды, ни лавы рядом,
    /// иначе они стекли бы в деревню.
    fn well_fits(&self, x: i32, floor: i32) -> bool {
        if !(6..W - 6).contains(&x) {
            return false;
        }
        let top = self.top(x);
        let landing = solid(self.tile(x, floor))
            && self.tile(x, floor - 1) == AIR
            && self.tile(x, floor - 2) == AIR;
        landing
            && top >= 4
            && top < floor - CAVE
            && rock(self.tile(x, top))
            && (top - 3..floor).all(|y| {
                let own = self.tile(x, y);
                let clear = if y < top {
                    own == AIR
                } else {
                    !self.is_protected(x, y) && (matches!(own, AIR | LIGHT_CRYSTAL) || rock(own))
                };
                clear && (x - 2..=x + 2).all(|x| !matches!(self.tile(x, y), WATER | LAVA))
            })
    }

    /// Сакуре нужна ровная земля рядом под открытым небом. Лучше с дальней от лагеря
    /// стороны: табличка встаёт перед колодцем, а дерево за ним.
    fn well_tree_fits(&self, well: i32, x: i32) -> bool {
        let y = self.top(x);
        (y - self.top(well)).abs() <= 1 && self.tile(x, y - 1) == AIR && rock(self.tile(x, y))
    }

    /// Столбец последней таблички. У деревни на траве это её середина, у спрятанной —
    /// место перед лианой или колодцем со стороны лагеря.
    pub(super) fn way_start(&self, village: &Village) -> i32 {
        let middle = village.cell.x;
        let dir = if middle > CAMP { 1 } else { -1 };
        // Ближний к лагерю край острова. Лиана висит сразу за ним, если туда
        // не поднимается гора.
        let edge = middle - dir * (HALF + 2);
        match (village.place, self.way.well) {
            (Place::Surface, _) | (Place::Deep, None) => middle,
            (Place::Deep, Some(well)) => well.x - dir * 2,
            (Place::Sky, _) if self.way.trees.iter().any(|tree| tree.x == edge) => edge - dir * 3,
            (Place::Sky, _) => middle - dir * (HALF - 4),
        }
    }

    /// Таблички по траве от лагеря к деревне или к началу дороги в спрятанную.
    pub(super) fn place_way_signs(&mut self) {
        let Some(village) = &self.village else {
            return;
        };
        let place = village.place;
        let goal = self.way_start(village);
        let dir = if village.cell.x > CAMP { 1 } else { -1 };
        let stop = if place == Place::Surface {
            HALF + 6
        } else {
            12
        };
        let arrow = if dir > 0 {
            "Мурград →"
        } else {
            "← Мурград"
        };
        let mut x = CAMP + dir * 24;
        while (goal - x) * dir > stop {
            let steps = (goal - x).abs();
            let word = match (steps % 10, steps % 100) {
                (_, 11..=14) => "шагов",
                (1, _) => "шаг",
                (2..=4, _) => "шага",
                _ => "шагов",
            };
            let notice = format!("До Мурграда ещё {steps} {word} — по табличкам");
            self.place_way_sign(x, arrow, &notice);
            x += dir * 36;
        }
        match place {
            Place::Surface => (),
            Place::Sky => {
                let notice = if self.way.lianas.is_empty() {
                    "Мурград — на острове в небе! Ищи дорогу наверх"
                } else {
                    "Мурград — на острове в небе! Лезь вверх по лиане"
                };
                self.place_way_sign(goal, "↑ Мурград в небе!", notice);
            }
            Place::Deep => {
                let notice = if self.way.well.is_some() {
                    "Мурград — глубоко под землёй. Лезь вниз по лиане!"
                } else {
                    "Мурград — глубоко под землёй. Копай вниз прямо здесь!"
                };
                self.place_way_sign(goal, "↓ Мурград глубоко!", notice);
            }
        }
    }

    /// На сухой траве не дальше четырёх столбцов от нужного места.
    pub(super) fn place_way_sign(&mut self, x: i32, title: &str, notice: &str) {
        let place = [0, 1, -1, 2, -2, 3, -3, 4, -4]
            .into_iter()
            .map(|dx| clamp(x + dx, 2, W - 3))
            .find(|&x| {
                let y = self.top(x);
                self.tile(x, y - 1) == AIR && solid(self.tile(x, y))
            });
        if let Some(x) = place {
            self.signs.push(Sign {
                cell: Cell {
                    x,
                    y: self.top(x) - 1,
                },
                title: title.to_string(),
                notice: notice.to_string(),
            });
        }
    }
}

/// Порода мира, а не постройка: сквозь неё пробиваем колодец.
pub(super) fn rock(id: u8) -> bool {
    matches!(
        id,
        STONE
            | DIRT
            | GRASS
            | SAND
            | SANDSTONE
            | MOSS
            | COPPER_ORE
            | IRON_ORE
            | CRYSTAL_ORE
            | COAL_ORE
            | SCRAP_ORE
            | SULFUR_ORE
            | FOSSIL
            | OBSIDIAN
    )
}
