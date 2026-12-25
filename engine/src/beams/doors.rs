//! Двери на луче — `World.update_light_doors`.

use super::{DOOR, DOOR_OPEN};
use crate::{
    catalog::balance::LIGHT_DOOR_GROUP_MAX,
    terrain::{HEIGHT, WIDTH},
};
use alloc::{collections::BTreeSet, vec, vec::Vec};

/// Двери, которые открыл луч.
#[derive(Debug, Default)]
pub struct Doors {
    open: BTreeSet<usize>,
    /// Открытые двери уже найдены. После генерации и загрузки их ищут в мире заново.
    known: bool,
    waiting: bool,
}

impl Doors {
    /// Луч перестроен. Возвращает клетки, которые надо изменить, и их новые номера. Створка
    /// открывается целиком. Клетку, где кто-то стоит (`busy`), дверь не прихлопнет.
    pub fn update(
        &mut self,
        lit: &[usize],
        tiles: &[u8],
        busy: impl Fn(usize) -> bool,
    ) -> Vec<(usize, u8)> {
        if !self.known {
            self.known = true;
            self.open
                .extend((0..tiles.len()).filter(|&cell| tiles[cell] == DOOR_OPEN));
        }
        let mut want = BTreeSet::new();
        for &cell in lit {
            if !want.contains(&cell) {
                want.extend(leaf(cell, tiles));
            }
        }
        self.waiting = false;
        let mut changes = Vec::new();
        for &cell in want.iter().filter(|&&cell| tiles[cell] == DOOR) {
            changes.push((cell, DOOR_OPEN));
        }
        self.open.retain(|&cell| {
            if tiles[cell] != DOOR_OPEN || want.contains(&cell) {
                return false;
            }
            if busy(cell) {
                self.waiting = true;
                return true;
            }
            changes.push((cell, DOOR));
            false
        });
        self.open.extend(want);
        changes
    }

    /// В проёме кто-то стоит: дверь стоит проверить снова, не дожидаясь перестроения.
    pub fn is_waiting(&self) -> bool {
        self.waiting
    }
}

/// Связные клетки двери, закрытые и открытые.
fn leaf(start: usize, tiles: &[u8]) -> Vec<usize> {
    let mut queue = vec![start];
    let mut found = Vec::new();
    let mut next = 0;
    while next < queue.len() && found.len() < LIGHT_DOOR_GROUP_MAX as usize {
        let cell = queue[next];
        next += 1;
        if !matches!(tiles[cell], DOOR | DOOR_OPEN) {
            continue;
        }
        found.push(cell);
        let (x, y) = (cell % WIDTH, cell / WIDTH);
        for (inside, beside) in [
            (y > 0, cell.wrapping_sub(WIDTH)),
            (y + 1 < HEIGHT, cell + WIDTH),
            (x > 0, cell.wrapping_sub(1)),
            (x + 1 < WIDTH, cell + 1),
        ] {
            if inside && !queue.contains(&beside) {
                queue.push(beside);
            }
        }
    }
    found
}
