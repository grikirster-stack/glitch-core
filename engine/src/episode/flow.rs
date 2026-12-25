//! Правила World._fluid_step_cell для прямоугольника без лавы и машин.
//! Все 32 столбца укладываются в предел обзора FLUID_SCAN.

use super::{index, World, AIR, COLS, ROWS};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Bank {
    Flat,
    Lower,
    Pit,
    Open,
}

impl World {
    fn supported(&self, x: i32, y: i32) -> bool {
        self.tile(x, y) != AIR || self.water(x, y) == 8
    }

    // За соседом ищем путь к более низкой воде или ямке. Разрыв шире
    // двух клеток открывает берег даже за горкой, поэтому идём до стены.
    fn bank(&self, mut x: i32, y: i32, dir: i32) -> Bank {
        let level = self.water(x, y);
        let neighbor = self.water(x + dir, y);
        let mut result = Bank::Flat;
        let mut blocked = false;
        let mut gap = 0;
        for distance in 1..=COLS {
            x += dir;
            if self.tile(x, y) != AIR {
                break;
            }
            let hole = !self.supported(x, y + 1);
            gap = if hole { gap + 1 } else { 0 };
            if gap > 2 {
                return Bank::Open;
            }
            if distance == 1 || blocked {
                continue;
            }
            let here = self.water(x, y);
            if hole {
                result = Bank::Pit;
                blocked = true;
            } else if here + 2 <= level {
                result = Bank::Lower;
            } else if here > neighbor {
                blocked = true;
            }
        }
        result
    }

    fn may_spread(&self, x: i32, y: i32, dir: i32, bank: Bank) -> bool {
        let next = self.water(x + dir, y);
        let level = self.water(x, y);
        if self.tile(x + dir, y) != AIR
            || level <= next
            || (level == next + 1 && bank == Bank::Flat)
        {
            return false;
        }
        if next > 0 || bank == Bank::Pit || self.tile(x + dir, y + 1) == AIR {
            return true;
        }
        // Тонкая плёнка не должна расползаться по сухому полу.
        let mut volume = i32::from(level);
        let mut width = 1;
        for side in [-1, 1] {
            let mut cx = x + side;
            while self.water(cx, y) > 0 {
                volume += i32::from(self.water(cx, y));
                width += 1;
                cx += side;
            }
        }
        volume >= 2 * (width + 1)
    }

    fn side(&self, x: i32, y: i32) -> i32 {
        let level = self.water(x, y);
        let lower = |d| self.tile(x + d, y) == AIR && self.water(x + d, y) < level;
        for d in [-1, 1] {
            if lower(d) && !self.supported(x + d, y + 1) {
                return d;
            }
        }
        if !lower(-1) && !lower(1) {
            return 0;
        }
        let left = self.bank(x, y, -1);
        let right = self.bank(x, y, 1);
        if left == Bank::Open || right == Bank::Open {
            return 0;
        }
        let can_left = self.may_spread(x, y, -1, left);
        let can_right = self.may_spread(x, y, 1, right);
        if can_left
            && !(can_right && level >= self.water(x + 1, y) + 2 && level < self.water(x - 1, y) + 2)
        {
            -1
        } else if can_right {
            1
        } else {
            0
        }
    }

    pub(super) fn flow(&mut self) {
        for y in (0..ROWS - 1).rev() {
            for x in 0..COLS {
                let i = index(x, y);
                let level = self.levels[i];
                if level == 0 {
                    continue;
                }
                if !self.supported(x, y + 1) {
                    let below = index(x, y + 1);
                    let moved = level.min(8 - self.levels[below]);
                    self.levels[i] -= moved;
                    self.levels[below] += moved;
                } else {
                    let d = self.side(x, y);
                    if d != 0 {
                        self.levels[i] -= 1;
                        self.levels[index(x + d, y)] += 1;
                    }
                }
            }
        }
    }
}
