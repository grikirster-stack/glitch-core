//! Починки миров, которые записала прежняя версия игры (`World.refit_*`, `Save.apply`).
//! Генератор уже поставил всё по-новому, а клетки пришли из файла, и новой дороги в них нет.

use super::{building, place, GameWorld};
use crate::{
    catalog::{balance::CORE_HP, Machine as Kind, Tile},
    cells::Cells,
    godot::Variant,
    terrain::tile::{AIR, STONE},
    worldgen::{Cell, Resort, Well},
};
use alloc::{vec, vec::Vec};

/// С этих номеров перестройка уже есть в самом файле (`World.VILLAGE_WAY`, `SKI_ARCHES`).
pub(super) const VILLAGE_WAY: i64 = 1;
pub(super) const SKI_ARCHES: i64 = 1;
/// Радужное ядро когда-то было тайлом.
const CORE: u8 = Tile::RELAY_CORE.0;

/// Клетки, где ядро ещё тайл.
fn cores(cells: &Cells) -> Vec<Cell> {
    let tiles = cells.tiles().iter().enumerate();
    let cores = tiles.filter(|&(_, &tile)| tile == CORE);
    cores.map(|(i, _)| place(i)).collect()
}

/// Записи построек вместо таких ядер. Занятую клетку постройка из файла не уступит.
pub(super) fn core_records(cells: &Cells) -> impl Iterator<Item = Variant> {
    cores(cells).into_iter().map(|cell| {
        let hp = Variant::Float(CORE_HP);
        let own = vec![("hp", hp.clone()), ("max_hp", hp)];
        building::record(Kind::RainbowCore, cell, own)
    })
}

impl GameWorld {
    pub(super) fn refit(&mut self, file: &Variant) {
        if file.int("village_way", 0) < VILLAGE_WAY {
            self.dig_well();
        }
        if file.int("ski_arches", 0) < SKI_ARCHES {
            self.open_arches();
        }
        for Cell { x, y } in cores(&self.cells) {
            self.set_tile(x, y, AIR);
        }
    }

    /// Колодец в пещерный Мурград. Постройки игрока остаются на местах.
    fn dig_well(&mut self) {
        let Some(Well { x, top, bottom }) = self.land.way.well else {
            return;
        };
        for y in top..=bottom {
            let taken = self.cells.tile(x, y) == AIR
                || self.land.is_protected(x, y)
                || self.buildings.iter().any(|b| b.cell == Cell { x, y });
            if !taken {
                self.set_tile(x, y, AIR);
            }
        }
    }

    /// Проходы под столбами курорта. Столб, который игрок уже перестроил, не трогаем.
    fn open_arches(&mut self) {
        let Some(Resort { x, floor }) = self.land.resort else {
            return;
        };
        for post in Resort::POSTS {
            let (x, arch) = (x + post, floor - Resort::ARCH);
            if (arch - 1..floor).all(|y| self.cells.tile(x, y) == STONE) {
                (arch..floor).for_each(|y| self.set_tile(x, y, AIR));
            }
        }
    }
}
