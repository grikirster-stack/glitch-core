//! Вода: уровни от 0 до 8 порций в клетке. Падает целиком, вбок идёт по порции,
//! заливает ямы снизу вверх и не расползается плёнкой по ровной земле.

use super::{cell, near, place, Cells, Dir, AREA, DOWN, LEFT, RIGHT, UP};
use crate::{
    sort::sort_custom,
    terrain::{tile::*, WIDTH},
};
use alloc::vec::Vec;

/// Порций в полной клетке (`FLUID_MAX`).
pub const WATER_FULL: u8 = 8;
/// С этого уровня клетка — вода, одна порция остаётся невидимой плёнкой.
pub const VISIBLE: u8 = 2;
/// Разрыв в полу шире стольких клеток означает обрыв, а не дно ямы.
const GAP: u32 = 2;
/// Стенку ямы ищем не дальше этого расстояния.
const SCAN: usize = 64;
/// Ведро собирает воду со стольких соседних клеток.
const SCOOP: usize = 24;
/// Предел обхода водоёма, когда ищем место вытесненной воде.
const PUSH: usize = 6000;

/// Что ждёт воду за соседней клеткой, если берег замкнут.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Bank {
    Flat,
    Lower,
    Pit,
}

fn open(tile: u8) -> bool {
    matches!(tile, AIR | WATER)
}

fn same_row(n: usize, i: usize) -> bool {
    n / WIDTH == i / WIDTH
}

impl Cells {
    /// Уровни воды по клеткам.
    pub fn water(&self) -> &[u8] {
        &self.water
    }

    /// Клетки, ждущие пересчёта. Очередь входит в сохранение.
    pub fn water_queue(&self) -> &[u32] {
        &self.water_queue.cells
    }

    pub fn water_at(&self, x: i32, y: i32) -> u8 {
        cell(x, y).map_or(0, |i| self.water[i])
    }

    /// Ставит уровень в клетке, куда вода может попасть.
    pub fn set_water(&mut self, x: i32, y: i32, level: u8) {
        let Some(i) = cell(x, y).filter(|&i| open(self.tiles[i])) else {
            return;
        };
        self.water[i] = level.min(WATER_FULL);
        self.show_water(i);
        self.wake_water(i, [LEFT, RIGHT, UP, DOWN]);
    }

    /// Поднимает воду из клеток взрывом: соседи узнают о ней, когда она вернётся.
    pub fn lift_water(&mut self, cells: &[u32]) {
        for &i in cells {
            self.water[i as usize] = 0;
            self.show_water(i as usize);
        }
    }

    /// Черпает ровно `amount` порций с поверхности водоёма. Мало воды — не берёт ничего.
    pub fn scoop(&mut self, x: i32, y: i32, amount: i32) -> i32 {
        let Some(start) = cell(x, y).filter(|&i| self.water[i] > 0 && amount > 0) else {
            return 0;
        };
        let mut pool = [0; SCOOP + 4];
        pool[0] = start;
        let mut size = 1;
        let mut head = 0;
        let mut have = 0;
        while head < size && size <= SCOOP {
            let at = pool[head];
            head += 1;
            have += i32::from(self.water[at]);
            for next in [UP, LEFT, RIGHT, DOWN]
                .into_iter()
                .filter_map(|d| near(at, d))
            {
                if self.water[next] > 0 && !pool[..size].contains(&next) {
                    pool[size] = next;
                    size += 1;
                }
            }
        }
        if have < amount {
            return 0;
        }
        // Сверху вниз, в ряду от ближних к дальним. Слева и справа расстояния равны,
        // и очерёдность таких клеток даёт сама сортировка.
        sort_custom(&mut pool[..size], |&a, &b| {
            let ((ax, ay), (bx, by)) = (place(a), place(b));
            (ay, (ax - x).abs()) < (by, (bx - x).abs())
        });
        let mut left = amount;
        for &i in &pool[..size] {
            if left == 0 {
                break;
            }
            let taken = left.min(i32::from(self.water[i]));
            self.water[i] -= taken as u8;
            left -= taken;
            self.show_water(i);
            self.wake_water(i, [UP, LEFT, RIGHT, DOWN]);
        }
        amount
    }

    /// Выливает воду в клетку, лишнее расходится по соседним. Занята ли клетка
    /// машиной, проверяет вызывающий.
    pub fn pour(&mut self, x: i32, y: i32, amount: i32) -> i32 {
        let Some(i) = cell(x, y).filter(|&i| open(self.tiles[i]) && amount > 0) else {
            return 0;
        };
        let added = amount.min(i32::from(WATER_FULL - self.water[i]));
        if added > 0 {
            self.water[i] += added as u8;
            self.show_water(i);
            self.wake_water(i, [UP, LEFT, RIGHT, DOWN]);
        }
        self.push_water_out(i, amount - added, |_, _, _| {});
        // Лава рядом отвечает сразу, пока вода не растеклась.
        for lava in [DOWN, LEFT, RIGHT, UP]
            .into_iter()
            .filter_map(|d| near(i, d))
        {
            if self.tiles[i] == WATER && self.tiles[lava] == LAVA {
                self.quench(lava, i);
            }
        }
        amount
    }

    /// Раздаёт воду связанному водоёму: доливает неполные клетки, у поверхности
    /// переходит в пустые. Пропадает она, только если вокруг сплошной камень.
    pub(super) fn push_water_out(
        &mut self,
        start: usize,
        mut amount: i32,
        mut pushed_to: impl FnMut(usize, u8, u8),
    ) {
        if amount <= 0 {
            return;
        }
        let mut front = core::mem::take(&mut self.front);
        front.push(start as u32);
        self.seen.start();
        self.seen.visit(start);
        let mut head = 0;
        while head < front.len() && head < PUSH && amount > 0 {
            let at = front[head] as usize;
            head += 1;
            for next in [UP, LEFT, RIGHT, DOWN]
                .into_iter()
                .filter_map(|d| near(at, d))
            {
                if amount <= 0 {
                    break;
                }
                // Воздух, в который попала вода, дальше её не проводит.
                let tile = self.tiles[next];
                if !self.seen.visit(next) || !open(tile) {
                    continue;
                }
                let added = amount.min(i32::from(WATER_FULL - self.water[next]));
                if added > 0 {
                    pushed_to(next, tile, self.water[next]);
                    self.water[next] += added as u8;
                    amount -= added;
                    self.show_water(next);
                    self.water_queue.push(next);
                }
                if tile == WATER {
                    front.push(next as u32);
                }
            }
        }
        front.clear();
        self.front = front;
    }

    pub(super) fn wake_water(&mut self, i: usize, around: [Dir; 4]) {
        self.water_queue.push(i);
        for next in around.into_iter().filter_map(|d| near(i, d)) {
            self.water_queue.push(next);
        }
    }

    /// В старых сохранениях водяной горб мог уснуть с пустой очередью. Будим перепады.
    pub(super) fn wake_slopes(&mut self) {
        for i in 0..AREA - WIDTH {
            if self.tiles[i] == WATER && self.supported(i + WIDTH) && self.drop_beside(i, 2) {
                self.water_queue.push(i);
            }
        }
    }

    /// Тайл следует за уровнем. Лава рядом с пришедшей водой застынет на своём шаге.
    pub(super) fn show_water(&mut self, i: usize) {
        self.stirred.0[i / WIDTH] = true;
        let tile = if self.water[i] >= VISIBLE { WATER } else { AIR };
        if self.tiles[i] != tile {
            self.tiles[i] = tile;
            self.wake_lava(i);
        }
    }

    /// Пересчитывает клетки, где или рядом с которыми что-то изменилось.
    pub fn flow_water(&mut self) {
        if self.water_queue.is_empty() {
            return;
        }
        let batch = self.water_queue.take();
        let mut moved = core::mem::take(&mut self.moved);
        self.seen.start();
        for &cell in &batch {
            let i = cell as usize;
            self.water_queue.release(i);
            if i + WIDTH < AREA && self.water[i] >= VISIBLE && self.supported(i + WIDTH) {
                self.level_surface(i, &mut moved);
            }
            if i >= WIDTH && (1..WATER_FULL).contains(&self.water[i]) && open(self.tiles[i - WIDTH])
            {
                self.drain_film(i, &mut moved);
            }
            if self.flow_cell(i) {
                moved.push(cell);
            }
        }
        for &cell in &moved {
            self.wake_water(cell as usize, [LEFT, RIGHT, UP, DOWN]);
        }
        self.stats.water_ticks += 1;
        self.stats.water_steps += batch.len() as u32;
        self.water_queue.recycle(batch);
        moved.clear();
        self.moved = moved;
    }

    fn supported(&self, i: usize) -> bool {
        !open(self.tiles[i]) || self.water[i] >= WATER_FULL
    }

    fn over_water(&self, i: usize) -> bool {
        self.water[i + WIDTH] == WATER_FULL && open(self.tiles[i])
    }

    /// Рядом над полной водой уровень ниже хотя бы на `step`.
    fn drop_beside(&self, i: usize, step: u8) -> bool {
        let x = i % WIDTH;
        let lower = |n: usize| self.water[n] + step <= self.water[i] && self.over_water(n);
        (x > 0 && lower(i - 1)) || (x + 1 < WIDTH && lower(i + 1))
    }

    /// Гладь над сплошной водой делит верхний слой поровну до самых берегов.
    fn level_surface(&mut self, i: usize, moved: &mut Vec<u32>) {
        if self.seen.has(i) || !self.drop_beside(i, 1) {
            return;
        }
        let row = i - i % WIDTH;
        // Вода на блоке, поставленном вровень с гладью, тоже её часть. Сухой островок — нет.
        let surface =
            |n: usize| self.over_water(n) || (self.water[n] > 0 && !open(self.tiles[n + WIDTH]));
        let mut first = i;
        while first > row && surface(first - 1) {
            first -= 1;
        }
        let mut end = i + 1;
        while end < row + WIDTH && surface(end) {
            end += 1;
        }
        let mut total = 0;
        let mut low = WATER_FULL;
        let mut high = 0;
        for n in first..end {
            self.seen.visit(n);
            let level = self.water[n];
            total += usize::from(level);
            low = low.min(level);
            high = high.max(level);
        }
        let width = end - first;
        self.stats.scanned += width as u32;
        if high - low <= 1 {
            return; // Неделимый остаток не гоняем туда и обратно.
        }
        let (share, extra) = (total / width, total % width);
        let mut carry = width / 2;
        for n in first..end {
            // Остаток ложится через равные промежутки, без уклона к одному берегу.
            carry += extra;
            let mut level = share;
            if carry >= width {
                carry -= width;
                level += 1;
            }
            if usize::from(self.water[n]) != level {
                self.water[n] = level as u8;
                self.show_water(n);
                moved.push(n as u32);
            }
        }
    }

    /// В неполную клетку под гладью стекает плёнка даже с дальнего берега.
    fn drain_film(&mut self, i: usize, moved: &mut Vec<u32>) {
        let above = i - WIDTH;
        for step in [-1, 1] {
            let mut n = above.wrapping_add_signed(step);
            while same_row(n, above) && self.over_water(n) {
                self.stats.scanned += 1;
                if self.water[n] == 1 {
                    self.water[n] = 0;
                    self.water[i] += 1;
                    self.show_water(n);
                    self.show_water(i);
                    moved.extend([n as u32, i as u32]);
                    if self.water[i] == WATER_FULL {
                        return;
                    }
                }
                n = n.wrapping_add_signed(step);
            }
        }
    }

    /// Один ход клетки: сначала вниз, потом к обрыву, потом по дну ямы.
    fn flow_cell(&mut self, i: usize) -> bool {
        let level = self.water[i];
        let below = i + WIDTH;
        if level == 0 || below >= AREA {
            return false;
        }
        if !self.supported(below) {
            let moved = level.min(WATER_FULL - self.water[below]);
            self.water[i] -= moved;
            self.water[below] += moved;
            self.show_water(i);
            self.show_water(below);
            return true;
        }
        let x = i % WIDTH;
        let lower = |n: usize| open(self.tiles[n]) && self.water[n] < level;
        let left = (x > 0 && lower(i - 1)).then(|| i - 1);
        let right = (x + 1 < WIDTH && lower(i + 1)).then(|| i + 1);
        for next in [left, right].into_iter().flatten() {
            if !self.supported(next + WIDTH) {
                self.move_side(i, next);
                return true;
            }
        }
        if left.is_none() && right.is_none() {
            return false;
        }
        let Some(left_bank) = self.scan(i, -1, level) else {
            return false;
        };
        let Some(right_bank) = self.scan(i, 1, level) else {
            return false;
        };
        let left = left.filter(|&n| self.may_spread(i, n, left_bank));
        let right = right.filter(|&n| self.may_spread(i, n, right_bank));
        let steep = |cells: &Self, n: usize| level >= cells.water[n] + 2;
        // Из двух пологих сторон первая — левая, но крутой правый склон важнее.
        let next = match (left, right) {
            (Some(l), Some(r)) if steep(self, r) && !steep(self, l) => r,
            (Some(l), _) => l,
            (None, Some(r)) => r,
            (None, None) => return false,
        };
        self.move_side(i, next);
        true
    }

    fn move_side(&mut self, i: usize, next: usize) {
        self.water[i] -= 1;
        self.water[next] += 1;
        self.show_water(i);
        self.show_water(next);
    }

    /// Можно ли шагнуть на соседнюю клетку дна. На сухое твёрдое место лужа идёт,
    /// только если после этого останется видимой.
    fn may_spread(&mut self, i: usize, next: usize, bank: Bank) -> bool {
        let level = self.water[next];
        if self.water[i] < level + 2 && bank == Bank::Flat {
            return false;
        }
        if level > 0 || bank == Bank::Pit || open(self.tiles[next + WIDTH]) {
            return true;
        }
        let mut volume = u32::from(self.water[i]);
        let mut width = 1;
        for step in [-1, 1] {
            let mut n = i;
            for _ in 0..SCAN {
                n = n.wrapping_add_signed(step);
                if !same_row(n, i) {
                    break;
                }
                self.stats.scanned += 1;
                if self.water[n] == 0 || !open(self.tiles[n]) {
                    break;
                }
                volume += u32::from(self.water[n]);
                width += 1;
            }
        }
        volume >= u32::from(VISIBLE) * (width + 1)
    }

    /// Ищет стенку ямы в ряду клетки. `None` означает ровную землю: пол
    /// обрывается раньше стенки либо стенка слишком далеко.
    fn scan(&mut self, i: usize, step: isize, level: u8) -> Option<Bank> {
        let mut n = i;
        let mut beside = 0;
        let mut bank = Bank::Flat;
        let mut climbing = false;
        let mut gap = 0;
        for k in 0..SCAN {
            n = n.wrapping_add_signed(step);
            if !same_row(n, i) {
                return Some(bank);
            }
            self.stats.scanned += 1;
            if !open(self.tiles[n]) {
                return Some(bank);
            }
            let hole = !self.supported(n + WIDTH);
            gap = if hole { gap + 1 } else { 0 };
            if gap > GAP {
                return None;
            }
            if k == 0 {
                beside = self.water[n];
                continue;
            }
            // За горкой низину уже не ищем, но пол проверяем до самой стенки.
            if climbing || bank == Bank::Pit {
                continue;
            }
            if hole {
                bank = Bank::Pit;
            } else if self.water[n] + 2 <= level {
                bank = Bank::Lower;
            } else if self.water[n] > beside {
                climbing = true;
            }
        }
        None
    }
}
