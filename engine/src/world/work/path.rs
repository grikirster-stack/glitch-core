//! Дорога работника по клеткам (scripts/world/worker_path.gd): по полу, вверх и вниз по стене, прыжком
//! на уступ, через дверь, вплавь. Каждый ход есть и в обратную сторону, поэтому домой котик идёт той
//! же дорогой.

use crate::{catalog::Tile, cells::Cells, worldgen::Cell};
use alloc::{vec, vec::Vec};

/// На уступ котик запрыгивает не выше стольких клеток.
const HOP: i32 = 3;
/// Ищем в прямоугольнике от места до цели с таким запасом вокруг.
const MARGIN: i32 = 12;
/// Больше стольких клеток не перебираем: дороги нет.
const BUDGET: usize = 2400;
/// Стороны в том порядке, в котором их пробует игра: от него зависит, какая из равных дорог выйдет.
const SIDES: [(i32, i32); 4] = [(1, 0), (-1, 0), (0, -1), (0, 1)];

/// Клетки глазами котика.
pub(in crate::world) struct Ground<'a>(pub &'a Cells);

impl Ground<'_> {
    pub fn is_solid(&self, x: i32, y: i32) -> bool {
        self.0.solid(self.0.tile(x, y))
    }

    /// Вода или лава.
    pub fn is_wet(&self, Cell { x, y }: Cell) -> bool {
        Tile(self.0.tile(x, y)).is_liquid()
    }

    /// Пройдёт ли котик сквозь клетку. Дверь домика он откроет, а дверь на луче — замок.
    pub fn is_open(&self, Cell { x, y }: Cell) -> bool {
        match Tile(self.0.tile(x, y)) {
            Tile::DOOR => true,
            Tile::LAVA => false,
            Tile(tile) => !self.0.solid(tile),
        }
    }

    /// Стоит ли он там на полу.
    pub fn has_floor(&self, cell @ Cell { x, y }: Cell) -> bool {
        self.is_open(cell) && self.is_solid(x, y + 1)
    }

    /// Удержится ли он там: на полу, на стене или в воде.
    fn holds(&self, cell @ Cell { x, y }: Cell) -> bool {
        self.is_open(cell)
            && (self.is_wet(cell)
                || [(0, 1), (-1, 0), (1, 0)]
                    .iter()
                    .any(|(dx, dy)| self.is_solid(x + dx, y + dy)))
    }

    /// Куда можно шагнуть отсюда.
    fn steps(&self, cell @ Cell { x, y }: Cell) -> Vec<Cell> {
        let at = |dx: i32, dy: i32| Cell {
            x: x + dx,
            y: y + dy,
        };
        let sides = SIDES.iter().map(|&(dx, dy)| at(dx, dy));
        let mut out: Vec<Cell> = sides.filter(|&next| self.holds(next)).collect();
        // Со стены — на её верх: подтянулся и встал на край.
        let tops = [-1, 1].map(|side| at(side, -1)).into_iter();
        out.extend(tops.filter(|&top| self.is_open(at(0, -1)) && self.has_floor(top)));
        if !self.has_floor(cell) {
            return out;
        }
        // С края — на стену под ним: тот же ход обратно.
        for side in [-1, 1] {
            if self.is_open(at(side, 0)) && self.holds(at(side, 1)) {
                out.push(at(side, 1));
            }
        }
        for side in [-1, 1] {
            // Вверх на уступ, пока над головой свободно.
            let room = (1..=HOP).take_while(|&up| self.is_open(at(0, -up)));
            let ledges = room.map(|up| at(side, -up));
            out.extend(ledges.filter(|&ledge| self.has_floor(ledge)));
            // Вниз с уступа до первого пола.
            let drops = (0..=HOP).map(|down| at(side, down));
            let mut drops = drops.take_while(|&next| self.is_open(next)).skip(1);
            out.extend(drops.find(|&next| self.has_floor(next)));
        }
        out
    }

    /// Клетки дороги по порядку, обе крайние включительно. До цели, в которой не встать, хватает
    /// соседней клетки. Пусто — дороги нет.
    pub fn road(&self, from: Cell, to: Cell) -> Vec<Cell> {
        if from == to {
            return vec![from];
        } else if !self.holds(from) {
            return Vec::new();
        }
        let exact = self.holds(to);
        let (left, right) = (from.x.min(to.x) - MARGIN, from.x.max(to.x) + MARGIN);
        let (top, low) = (from.y.min(to.y) - MARGIN, from.y.max(to.y) + MARGIN);
        let wide = right - left + 1;
        let place = |Cell { x, y }: Cell| ((y - top) * wide + x - left) as usize;
        let mut came = vec![false; (wide * (low - top + 1)) as usize];
        // Клетка и номер той, откуда в неё пришли.
        let mut queue = vec![(from, 0)];
        came[place(from)] = true;
        let mut head = 0;
        while head < queue.len().min(BUDGET) {
            let (cell, _) = queue[head];
            let near = (cell.x - to.x).abs() <= 1 && (cell.y - to.y).abs() <= 1;
            if cell == to || !exact && near {
                let mut road = vec![cell];
                let mut at = head;
                while at > 0 {
                    at = queue[at].1;
                    road.push(queue[at].0);
                }
                road.reverse();
                return road;
            }
            for next in self.steps(cell) {
                let inside = (left..=right).contains(&next.x) && (top..=low).contains(&next.y);
                if inside && !came[place(next)] {
                    came[place(next)] = true;
                    queue.push((next, head));
                }
            }
            head += 1;
        }
        Vec::new()
    }
}
