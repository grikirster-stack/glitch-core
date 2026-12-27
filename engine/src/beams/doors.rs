//! Двери на луче — `World.update_light_doors`.

use super::{DOOR, DOOR_OPEN};
use crate::{
    catalog::balance::LIGHT_DOOR_GROUP_MAX,
    state::State,
    terrain::{HEIGHT, WIDTH},
};
use alloc::{vec, vec::Vec};

/// Двери, которые открыл луч.
#[derive(Debug, Default, State)]
pub struct Doors {
    /// Клетки в том порядке, в каком открылись: так игра их и закрывает.
    open: Vec<usize>,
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
        let mut want = Vec::new();
        for &cell in lit {
            if !want.contains(&cell) {
                join(&mut want, leaf(cell, tiles));
            }
        }
        let shut = want.iter().filter(|&&cell| tiles[cell] == DOOR);
        let mut changes: Vec<_> = shut.map(|&cell| (cell, DOOR_OPEN)).collect();
        join(&mut self.open, want.iter().copied());
        self.waiting = false;
        self.open.retain(|&cell| {
            if want.contains(&cell) {
                return true;
            } else if tiles[cell] != DOOR_OPEN {
                return false;
            } else if busy(cell) {
                self.waiting = true;
                return true;
            }
            changes.push((cell, DOOR));
            false
        });
        changes
    }

    /// В проёме кто-то стоит: дверь стоит проверить снова, не дожидаясь перестроения.
    pub fn is_waiting(&self) -> bool {
        self.waiting
    }
}

/// Дописать клетки, которых в списке ещё нет.
fn join(list: &mut Vec<usize>, cells: impl IntoIterator<Item = usize>) {
    for cell in cells {
        if !list.contains(&cell) {
            list.push(cell);
        }
    }
}

/// Связные клетки двери, закрытые и открытые.
pub(crate) fn leaf(start: usize, tiles: &[u8]) -> Vec<usize> {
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
