//! Починки миров, которые записала прежняя версия игры (`World.refit_*`, `Save.apply`).
//! Генератор уже поставил всё по-новому, а клетки пришли из файла, и новой дороги в них нет.

mod city;
pub(super) mod factory;
mod village;

use super::{place, rainbow, GameWorld};
use crate::{
    catalog::Tile,
    cells::Cells,
    godot::Variant,
    inventory::Stack,
    terrain::{
        tile::{AIR, STONE},
        WIDTH,
    },
    worldgen::{Cell, Place, Resort, Well, World},
};
use alloc::vec::Vec;

/// С этих номеров перестройка уже есть в самом файле (`World.VILLAGE_WAY`, `SKI_ARCHES`).
pub(super) const VILLAGE_WAY: i64 = 1;
pub(super) const SKI_ARCHES: i64 = 1;
/// Раскладка Города котиков (`World.CITY_LAYOUT`): кварталы у площадки — со второй, канатка — с третьей.
pub(super) const CITY_LAYOUT: i64 = 3;
const CITY_STREETS: i64 = 2;
/// Радужное ядро когда-то было тайлом.
const CORE: u8 = Tile::RELAY_CORE.0;

/// Что игра достроила в мире прежней версии.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Renewal {
    /// Деревня пришла в мир, где её ещё не было.
    Village,
    /// Город котиков собрался в кварталы.
    City,
    /// Над городом пошла канатка.
    Cableway,
}

impl Renewal {
    /// Как игра говорит об этом тому, кто открыл мир.
    pub fn words(self) -> &'static str {
        match self {
            Self::Village => {
                "В этот мир пришёл Мурград — деревня котиков. Ищи её по табличкам «Мурград →»."
            }
            Self::City => {
                "Город котиков вырос: кварталы стоят у самой площадки котолёта, а на ратуше идут часы."
            }
            Self::Cableway => {
                "В городе построили канатку: гондола ходит над крышами от площади котолёта."
            }
        }
    }
}

/// Клетки генератора, которые лягут поверх клеток из файла.
struct Patch {
    cells: Vec<(Cell, u8)>,
    /// Высота травы по столбцам у того же генератора.
    grass: [u8; WIDTH],
}

impl Patch {
    fn of(land: &World, cells: Vec<(Cell, u8)>) -> Self {
        Self {
            cells,
            grass: land.surface,
        }
    }
}

/// Чего не хватает миру из файла. Клетки генератора надо взять, пока их не сменили клетки файла.
pub(super) struct Gaps {
    /// Файл не помнит, где стояла деревня, поэтому и таблички с руинами в нём на прежних местах.
    is_lost: bool,
    village: Option<Patch>,
    streets: Option<Patch>,
}

/// Мир по сиду, на который лягут клетки файла. Деревня в нём стоит там, где стояла, когда файл писали;
/// `refuge` — где её поставил бы генератор, `build` строит мир с деревней в этом месте.
pub(super) fn settle(
    file: &Variant,
    cells: &Cells,
    refuge: Place,
    build: impl Fn(Option<Place>) -> World,
) -> (World, Gaps) {
    let known = match file.int("village_mode", -1) {
        0 => Some(Place::Surface),
        1 => Some(Place::Sky),
        2 => Some(Place::Deep),
        _ => None,
    };
    let (land, village) = match known {
        Some(place) => (build(Some(place)), None),
        None => village::find(cells, refuge, build),
    };
    let is_new = land.city.is_none() || file.int("city", 1) >= CITY_STREETS;
    let streets = (!is_new).then(|| Patch::of(&land, land.city_cells()));
    let gaps = Gaps {
        is_lost: known.is_none(),
        village,
        streets,
    };
    (land, gaps)
}

impl Gaps {
    /// Этап цели в файлах до ноября 2026. Тогда их было четыре, все про сигнал, а теперь перед ними ещё три
    /// (`Game.load_state`). Файл, который помнит деревню, всегда новее: счёта ночей и руды в нём нет,
    /// пока считать нечего.
    pub(super) fn move_goal(&self, game: &mut Variant) {
        const LAST: i64 = 6;
        let mut counters = ["nights_survived", "stats_ore"].iter();
        if !self.is_lost || counters.any(|key| game.get(key).is_some()) {
            return;
        }
        let stage = match game.int("objective_stage", 0) {
            stage if stage >= 4 || game.flag("relay_active", false) => LAST,
            stage if stage > 0 => (stage + 3).min(LAST - 1),
            _ => return,
        };
        game.set("objective_stage", stage);
    }
}

/// Клетки, где ядро ещё тайл.
fn cores(cells: &Cells) -> Vec<Cell> {
    let tiles = cells.tiles().iter().enumerate();
    let cores = tiles.filter(|&(_, &tile)| tile == CORE);
    cores.map(|(i, _)| place(i)).collect()
}

/// Записи построек вместо таких ядер. Занятую клетку постройка из файла не уступит.
pub(super) fn core_records(cells: &Cells) -> impl Iterator<Item = Variant> {
    cores(cells).into_iter().map(rainbow::record)
}

impl GameWorld {
    /// `refund` — вещи вместо снятых построек, см. [`factory`].
    pub(super) fn refit(&mut self, file: &Variant, gaps: Gaps, refund: &[Stack]) {
        if let Some(patch) = &gaps.village {
            if self.stamp(file, patch, |_| true) {
                self.renewals.push(Renewal::Village);
            }
        }
        if gaps.is_lost {
            self.find_ruins();
            self.settle_signs();
        }
        if let Some(patch) = &gaps.streets {
            if self.stamp(file, patch, city::is_wild) {
                self.renewals.push(Renewal::City);
            }
            self.drop_stray_lanterns();
        }
        if file.int("city", 1) < CITY_LAYOUT && self.raise_city_cable() {
            self.renewals.push(Renewal::Cableway);
        }
        if file.int("village_way", 0) < VILLAGE_WAY {
            self.dig_well();
        }
        if file.int("ski_arches", 0) < SKI_ARCHES {
            self.open_arches();
        }
        if !refund.is_empty() {
            self.wall_up_factory();
        }
        for Cell { x, y } in cores(&self.cells) {
            self.set_tile(x, y, AIR);
        }
    }

    /// Положить клетки генератора поверх мира из файла (`World.stamp_cells`). Под постройками и там, где
    /// `yields` не отдаёт клетку, всё остаётся как было. Ответ — изменилось ли что-нибудь.
    fn stamp(&mut self, file: &Variant, patch: &Patch, yields: impl Fn(Tile) -> bool) -> bool {
        let mut changed = false;
        for &(cell @ Cell { x, y }, tile) in &patch.cells {
            self.land.surface[x as usize] = patch.grass[x as usize];
            let old = self.cells.tile(x, y);
            if old != tile && yields(Tile(old)) && self.building_at(cell).is_none() {
                self.set_tile(x, y, tile);
                changed = true;
            }
        }
        self.cut_walls(file);
        changed
    }

    /// Твёрдая ли клетка.
    fn is_wall(&self, Cell { x, y }: Cell) -> bool {
        self.cells.solid(self.cells.tile(x, y))
    }

    /// Встанет ли сюда табличка: место свободно, а под ним твёрдо.
    fn holds_sign(&self, cell: Cell) -> bool {
        let below = Cell {
            y: cell.y + 1,
            ..cell
        };
        !self.is_wall(cell) && self.is_wall(below)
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
