//! Пруд у заряда на время взрыва поднимается (`Blast._lift_pond`): порода под ним рвётся, как на суше, а
//! потом вся вода ложится на дно воронки.

use super::site::{beside, Force, Oval, AREA, SIDES};
use crate::{
    catalog::{balance::BOMB_POND_CELLS, Tile},
    cells::WATER_FULL,
    world::{index, inside, GameWorld},
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};
use core::cmp::Reverse;

/// На столько рядов вверх ищем место воде, если воронку засыпало целиком.
const ROWS: i32 = 40;
/// Столько клеток воздуха вода просматривает, пока ищет дно.
const LOOK: usize = 2400;
const DOWNHILL: [(i32, i32); 3] = [(0, 1), (-1, 0), (1, 0)];

/// Поднятая вода: клетка и сколько в ней было порций.
pub(super) type Pond = Vec<(Cell, u8)>;

impl GameWorld {
    /// Поднимает пруд, в котором стоит заряд, и пруды в ядре пролома, если на берегу нет построек.
    /// Больших водоёмов не трогает. Лёд прямо над водой тает в неё же.
    pub(super) fn lift_pond(&mut self, oval: &Oval, force: Force) -> Pond {
        let mut lifted = Pond::new();
        if force.bowl <= 0 {
            return lifted;
        }
        let reach = force.core + 2;
        let tall = reach.min(oval.down);
        let mut seen = vec![false; AREA];
        let around = (-tall..=tall).flat_map(|down| (-reach..=reach).map(move |x| (x, down)));
        for from in around.map(|way| beside(oval.middle, way)) {
            if self.level(from) > 0 && !seen[index(from)] {
                let pond = self.connected(from, &mut seen);
                if self.is_spare(&pond, oval.middle) {
                    lifted.extend(pond);
                }
            }
        }
        let above = lifted.iter().map(|&(cell, _)| beside(cell, (0, -1)));
        let ice: Vec<Cell> = above
            .filter(|cell| Tile(self.cells.tile(cell.x, cell.y)) == Tile::ICE)
            .collect();
        let wet: Vec<u32> = lifted.iter().map(|&(cell, _)| index(cell) as u32).collect();
        self.cells.lift_water(&wet);
        let melted: Vec<_> = ice.iter().map(|&cell| (cell, Tile::AIR)).collect();
        self.lay(&melted);
        lifted.extend(ice.into_iter().map(|cell| (cell, WATER_FULL)));
        lifted
    }

    fn level(&self, Cell { x, y }: Cell) -> u8 {
        self.cells.water_at(x, y)
    }

    /// Вся вода, связанная с этой клеткой. Пусто — водоём больше предела.
    fn connected(&self, from: Cell, seen: &mut [bool]) -> Pond {
        let mut queue = vec![from];
        seen[index(from)] = true;
        let mut head = 0;
        while let Some(&cell) = queue.get(head) {
            head += 1;
            if head > BOMB_POND_CELLS as usize {
                return Pond::new();
            }
            for next in SIDES.map(|way| beside(cell, way)) {
                if self.level(next) > 0 && !seen[index(next)] {
                    seen[index(next)] = true;
                    queue.push(next);
                }
            }
        }
        queue
            .into_iter()
            .map(|cell| (cell, self.level(cell)))
            .collect()
    }

    /// Можно ли поднять этот пруд. У заряда — всегда, поодаль — если рядом нет удочки или бочки.
    fn is_spare(&self, pond: &Pond, middle: Cell) -> bool {
        let has = |at: Cell| pond.iter().any(|&(cell, _)| cell == at);
        let is_own = has(middle) || SIDES.iter().any(|&way| has(beside(middle, way)));
        let is_home =
            |&(Cell { x, y }, _): &(Cell, u8)| !self.is_workshop() && self.land.is_protected(x, y);
        let shores = |at: Cell| {
            pond.iter()
                .any(|(cell, _)| (cell.x - at.x).abs() <= 3 && (cell.y - at.y).abs() <= 2)
        };
        !pond.is_empty()
            && !pond.iter().any(is_home)
            && (is_own || !self.buildings.iter().any(|building| shores(building.cell)))
    }

    /// Поднятая вода ложится одним водоёмом туда, куда стекла бы. Возвращает, сколько порций пропало.
    pub(super) fn return_pond(&mut self, pond: &Pond, oval: &Oval, force: Force) -> i32 {
        let mut left: i32 = pond.iter().map(|&(_, level)| i32::from(level)).sum();
        if left == 0 {
            return 0;
        }
        let columns = pond.iter().map(|(cell, _)| cell.x);
        let first = columns.clone().fold(oval.middle.x - force.core, i32::min);
        let last = columns.fold(oval.middle.x + force.core, i32::max);
        let mut room = vec![false; AREA];
        let mut queue = Vec::new();
        for &(cell, _) in pond {
            if self.pours(cell) {
                room[index(cell)] = true;
                queue.push(cell);
            }
        }
        let mut bottom: Option<Cell> = None;
        let mut head = 0;
        while let Some(&cell) = queue.get(head) {
            head += 1;
            if bottom.is_none_or(|bottom| cell.y > bottom.y) {
                bottom = Some(cell);
            }
            if queue.len() >= LOOK {
                continue;
            }
            for next in DOWNHILL.map(|way| beside(cell, way)) {
                if (first..=last).contains(&next.x) && self.pours(next) && !room[index(next)] {
                    room[index(next)] = true;
                    queue.push(next);
                }
            }
        }
        // От самой низкой клетки, каждый раз — в самую низкую из соседних. Две отдельные лужи делили бы
        // рыбу озера.
        let mut edge: Vec<Cell> = bottom.into_iter().collect();
        if let Some(bottom) = bottom {
            room[index(bottom)] = false;
        }
        let mut wet = Vec::new();
        while left > 0 {
            let depths = edge.iter().enumerate();
            let Some((lowest, &cell)) = depths.min_by_key(|(_, cell)| (Reverse(cell.y), cell.x))
            else {
                break;
            };
            edge.swap_remove(lowest);
            left -= self.top_up(cell, left);
            wet.push(cell);
            for next in SIDES.map(|way| beside(cell, way)) {
                if inside(next.x.into(), next.y.into()).is_some() && room[index(next)] {
                    room[index(next)] = false;
                    edge.push(next);
                }
            }
        }
        for lift in 0..ROWS {
            let cell = beside(oval.middle, (0, -lift));
            if left > 0 && self.pours(cell) && self.level(cell) < WATER_FULL {
                left -= self.top_up(cell, left);
            }
        }
        self.notice();
        self.move_fish(pond, &wet);
        left
    }

    /// Доливает клетку. Возвращает, сколько порций поместилось.
    fn top_up(&mut self, cell: Cell, portions: i32) -> i32 {
        let level = self.level(cell);
        let more = portions.min(i32::from(WATER_FULL - level));
        self.cells.set_water(cell.x, cell.y, level + more as u8);
        more
    }

    /// Пустит ли клетка воду.
    fn pours(&self, cell @ Cell { x, y }: Cell) -> bool {
        inside(x.into(), y.into()).is_some()
            && matches!(Tile(self.cells.tile(x, y)), Tile::AIR | Tile::WATER)
            && self.building_at(cell).is_none()
    }
}
