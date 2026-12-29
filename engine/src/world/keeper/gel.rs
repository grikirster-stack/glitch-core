//! Шахта соседа зарастает: пустоты, которые он выкопал, он засевает гелем, и в геле прорастает то, что там было. Чужих
//! пустот — пещер, ходов и комнат — он не трогает.

use super::{
    super::Omen,
    rules::{Print, DEEP, MINES, WIDE},
    trip::{REACH, SKIPS},
    Job, Keeper, Post,
};
use crate::{
    catalog::{
        balance::{GEL_EVERY, GEL_GROW, GEL_TRIP},
        Tile,
    },
    keeper::Case,
    sort::sort_custom,
    sound::Sound,
    world::GameWorld,
    worldgen::Cell,
};
use alloc::vec::Vec;

const SIDES: [(i32, i32); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];
/// Столько выкопанных клеток он помнит.
pub(super) const MOST: usize = (MINES * WIDE * DEEP) as usize;

impl GameWorld {
    /// Можно ли посеять в эту клетку: она пуста, никто в ней не стоит, это не его постройка, и гелю есть к чему прилипнуть.
    fn takes_gel(&self, keeper: &Keeper, print: &Print, cell @ Cell { x, y }: Cell) -> bool {
        let is_solid = |(dx, dy): (i32, i32)| self.cells.solid(self.cells.tile(x + dx, y + dy));
        self.cells.tile(x, y) == Tile::AIR.0
            && !keeper.gel.iter().any(|&(known, _)| known == cell)
            && self.building_at(cell).is_none()
            && !print.holds(cell)
            && !self.is_someone_in(cell)
            && SIDES.into_iter().any(is_solid)
    }

    /// Куда сеять: сначала самая глубокая из выкопанных клеток, а с ней — соседние, до которых он дотянется с того же места.
    fn gel_beds(&self, keeper: &Keeper, post: &Post, print: &Print) -> Vec<Cell> {
        let dug = keeper.dug.iter().map(|&(cell, _)| cell);
        let fits = |&cell: &Cell| self.takes_gel(keeper, print, cell);
        let mut free: Vec<Cell> = dug.filter(fits).collect();
        // Равные стоят в том порядке, в каком их оставит сортировка игры.
        let aside = |cell: &Cell| (cell.x - post.cell.x).abs();
        sort_custom(&mut free, |a, b| {
            a.y > b.y || a.y == b.y && aside(a) < aside(b)
        });
        let Some(&first) = free.first() else {
            return Vec::new();
        };
        let near =
            |cell: &Cell| (cell.x - first.x).abs() <= REACH && (cell.y - first.y).abs() <= REACH;
        free.into_iter()
            .filter(near)
            .take(GEL_TRIP as usize)
            .collect()
    }

    /// Пойти сеять, если пора. `true` — пошёл.
    pub(super) fn go_sowing(&mut self, keeper: &mut Keeper, post: &Post) -> bool {
        if keeper.sow_wait > 0.0 || keeper.dug.is_empty() {
            return false;
        }
        let print = self.keeper_print(keeper, post);
        let beds = self.gel_beds(keeper, post, &print);
        let Some(&first) = beds.first() else {
            return false;
        };
        keeper.sow_wait = GEL_EVERY;
        keeper.job = Job::Sow;
        keeper.todo = beds;
        keeper.skips.clear();
        self.set_keeper_out(keeper, post, first);
        keeper.cargo = Tile::GEL;
        self.keeper_says(keeper, post, Case::Sow);
        true
    }

    /// Посеять в одну клетку. `false` — на этом месте дел больше нет.
    pub(super) fn sow_bed(&mut self, keeper: &mut Keeper, print: &Print) -> bool {
        while !keeper.todo.is_empty() {
            let cell @ Cell { x, y } = keeper.todo.remove(0);
            if !keeper.dug.iter().any(|&(known, _)| known == cell) {
                continue;
            }
            if self.cells.tile(x, y) == Tile::AIR.0 && self.is_someone_in(cell) {
                if keeper.skip(cell) <= SKIPS {
                    keeper.todo.push(cell);
                    return true;
                }
                continue;
            }
            if !self.takes_gel(keeper, print, cell) {
                continue;
            }
            self.set_tile(x, y, Tile::GEL.0);
            keeper.gel.push((cell, keeper.clock + GEL_GROW));
            keeper.tally.sown += 1;
            keeper.cargo = Tile::GEL;
            self.chip_at(cell, Tile::GEL, 1.3);
            return !keeper.todo.is_empty();
        }
        false
    }

    /// Гель, которому вышел срок, твердеет тем, что здесь было. Кто-то его выкопал — сосед посеет снова.
    pub(super) fn grow_gel(&mut self, keeper: &mut Keeper) {
        let clock = keeper.clock;
        for (cell @ Cell { x, y }, due) in core::mem::take(&mut keeper.gel) {
            if self.cells.tile(x, y) != Tile::GEL.0 {
                continue;
            } else if clock < due {
                keeper.gel.push((cell, due));
                continue;
            }
            let dug = keeper.dug.iter().position(|&(known, _)| known == cell);
            let tile = dug.map_or(Tile::STONE.0, |i| keeper.dug.remove(i).1);
            self.set_tile(x, y, tile);
            keeper.tally.grown += 1;
            self.omens.push(Omen::Smashed {
                cell,
                tile: Tile(tile),
            });
        }
    }

    /// Крошка и стук там, где он поработал.
    pub(super) fn chip_at(&mut self, cell: Cell, tile: Tile, pitch: f64) {
        self.omens.push(Omen::Smashed { cell, tile });
        self.hear_at(cell, Sound::Place, -12.0, pitch);
    }
}

impl Keeper {
    /// Запомнить, что было в клетке: её пустоту он потом засеет. Больше клеток, чем во всех его шахтах, помнить незачем.
    pub(super) fn note_dug(&mut self, cell: Cell, tile: u8) {
        match self.dug.iter_mut().find(|(known, _)| *known == cell) {
            Some((_, known)) => *known = tile,
            None => {
                if self.dug.len() >= MOST {
                    self.dug.remove(0);
                }
                self.dug.push((cell, tile));
            }
        }
    }
}
