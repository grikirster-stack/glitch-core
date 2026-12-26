//! Лава: уровни от 0 до 4. Вниз стекает сразу, вбок ползёт по порции
//! и густо стоит. От воды становится камнем, а вода уходит паром.

use super::{cell, near, place, Cells, AREA, DOWN, LEFT, RIGHT, UP, VISIBLE};
use crate::{
    sort::sort_custom,
    terrain::{tile::*, WIDTH},
};

/// Порций в полной клетке (`LAVA_MAX`).
pub const LAVA_FULL: u8 = 4;
/// Столько порций воды уходит паром на клетку камня (`Balance.LAVA_QUENCH_WATER`).
const QUENCH_WATER: u8 = 2;
/// Дальше стольких клеток лавы от места встречи вода не достаёт.
const QUENCH_SCAN: usize = 48;

impl Cells {
    /// Уровни лавы по клеткам.
    pub fn lava(&self) -> &[u8] {
        &self.lava
    }

    pub fn lava_queue(&self) -> &[u32] {
        &self.lava_queue.cells
    }

    pub fn lava_at(&self, x: i32, y: i32) -> u8 {
        cell(x, y).map_or(0, |i| self.lava[i])
    }

    /// Ставит уровень в клетке, где уже есть лава.
    pub fn set_lava(&mut self, x: i32, y: i32, level: u8) {
        if let Some(i) = cell(x, y).filter(|&i| self.tiles[i] == LAVA) {
            self.lava[i] = level.clamp(1, LAVA_FULL);
            self.lava_queue.push(i);
        }
    }

    pub(super) fn wake_lava(&mut self, i: usize) {
        for n in [(0, 0), LEFT, RIGHT, UP, DOWN]
            .into_iter()
            .filter_map(|d| near(i, d))
        {
            if self.tiles[n] == LAVA {
                self.lava_queue.push(n);
            }
        }
    }

    pub fn flow_lava(&mut self) {
        if self.lava_queue.is_empty() {
            return;
        }
        self.stats.lava_ticks += 1;
        let batch = self.lava_queue.take();
        for &i in &batch {
            self.lava_queue.release(i as usize);
        }
        for &i in &batch {
            self.lava_cell(i as usize);
        }
        self.lava_queue.recycle(batch);
    }

    fn lava_cell(&mut self, i: usize) {
        if self.tiles[i] != LAVA || self.lava[i] == 0 {
            return;
        }
        let wet = [UP, LEFT, RIGHT, DOWN]
            .into_iter()
            .filter_map(|d| near(i, d))
            .find(|&n| self.tiles[n] == WATER);
        if let Some(water) = wet {
            self.quench(i, water);
            return;
        }
        let (x, y) = place(i);
        let below = i + WIDTH;
        if below < AREA {
            let have = self.lava_in(below);
            if have.is_some_and(|have| have < LAVA_FULL) {
                let have = have.unwrap_or(0);
                let moved = self.lava[i].min(LAVA_FULL - have);
                self.lava[i] -= moved;
                self.fill(below, have + moved);
                if self.lava[i] == 0 {
                    self.set_tile(x, y, AIR);
                    return;
                }
                self.lava_queue.push(i);
            }
        }
        // Чтобы лава не клонилась к одному берегу, стороны меняются через такт.
        let sides = if self.stats.lava_ticks % 2 == 0 {
            [LEFT, RIGHT]
        } else {
            [RIGHT, LEFT]
        };
        for next in sides.into_iter().filter_map(|d| near(i, d)) {
            let Some(have) = self.lava_in(next) else {
                continue;
            };
            if have + 2 > self.lava[i] {
                continue;
            }
            self.lava[i] -= 1;
            self.fill(next, have + 1);
            self.lava_queue.push(i);
        }
    }

    /// Сколько лавы в клетке, куда она может попасть. Водой и породой не занята.
    fn lava_in(&self, i: usize) -> Option<u8> {
        match self.tiles[i] {
            AIR => Some(0),
            LAVA => Some(self.lava[i]),
            _ => None,
        }
    }

    fn fill(&mut self, i: usize, level: u8) {
        self.lava[i] = level;
        if self.tiles[i] == LAVA {
            self.lava_queue.push(i);
        } else {
            let (x, y) = place(i);
            self.set_tile(x, y, LAVA);
        }
    }

    /// Вода встретила лаву: каждые две порции превращают в камень одну клетку.
    /// Сначала застывает ряд встречи, ближние клетки раньше, потом то, что глубже.
    pub(super) fn quench(&mut self, lava: usize, water: usize) {
        let have = self.water[water];
        let mut pool = [0; QUENCH_SCAN + 4];
        pool[0] = lava;
        let mut size = 1;
        let mut head = 0;
        while head < size && size < QUENCH_SCAN {
            let at = pool[head];
            head += 1;
            for next in [LEFT, RIGHT, DOWN, UP]
                .into_iter()
                .filter_map(|d| near(at, d))
            {
                if self.tiles[next] == LAVA && !pool[..size].contains(&next) {
                    pool[size] = next;
                    size += 1;
                }
            }
        }
        let (x0, y0) = place(lava);
        // Клетки над рядом и под ним равны, их очерёдность даёт сама сортировка.
        sort_custom(&mut pool[..size], |&a, &b| {
            let ((ax, ay), (bx, by)) = (place(a), place(b));
            ((ay - y0).abs(), (ax - x0).abs(), ax) < ((by - y0).abs(), (bx - x0).abs(), bx)
        });
        let count = usize::from((have / QUENCH_WATER).max(1)).min(size);
        if have > 0 {
            let mut used = have.min(count as u8 * QUENCH_WATER);
            if have - used < VISIBLE {
                used = have; // Последние капли тоже испаряются.
            }
            self.water[water] -= used;
            self.stats.boiled += u32::from(used);
            self.show_water(water);
            self.wake_water(water, [UP, LEFT, RIGHT, DOWN]);
        }
        for &i in &pool[..count] {
            self.lava[i] = 0;
            let (x, y) = place(i);
            self.set_tile(x, y, STONE);
        }
    }
}
