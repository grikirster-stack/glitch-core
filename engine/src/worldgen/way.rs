//! Дорога в спрятанный Мурград: лианы с краёв острова или колодец в пещеру.

use super::hidden::{Place, CAVE, HALF};
use super::{Cell, World, CAMP, H, W};
use crate::terrain::tile::*;

/// Лиана начинается на столько рядов выше земли, на которой растёт её сакура.
const LIFT: i32 = 4;
/// Свободные места улицы для колодца, сдвиги от середины деревни.
const LEFT: [i32; 5] = [-37, -35, -39, -51, -50];
const RIGHT: [i32; 4] = [40, 41, 39, 42];
/// Правый конец пещеры — в последнюю очередь.
const LAST: [i32; 2] = [51, 50];

/// Колодец — столбец воздуха от верхней до нижней клетки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Well {
    pub x: i32,
    pub top: i32,
    pub bottom: i32,
}

/// Лианы и сакуры, на которых они висят. Сажает их шаг растений.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Way {
    pub well: Option<Well>,
    /// Клетки земли под сакурами.
    pub trees: alloc::vec::Vec<Cell>,
    /// Номер лианы в World::lianas и номер её сакуры.
    pub lianas: alloc::vec::Vec<(usize, usize)>,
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
            .push((self.lianas.len(), self.way.trees.len()));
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
        let star = self.lianas[0].top;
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
                self.lianas[0].len = village.y - star.y;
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
