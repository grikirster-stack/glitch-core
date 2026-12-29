//! Деревня в файлах до 0.22.1 (`Save._fit_village`, `World.refit_ruin_signs`, `World.refit_village_signs`).
//! Тогда Мурград всегда стоял на траве, а до 29 ноября 2026 его не было вовсе, и файл о нём ничего не пишет.

use super::{GameWorld, Patch};
use crate::{
    cells::Cells,
    terrain::{
        tile::{AIR, TERMINAL},
        HEIGHT,
    },
    world::place,
    worldgen::{Cell, Place, World},
};
/// Главы журнала до первой руины: их терминалы стоят в лагере.
const CAMP_CHAPTERS: u8 = 2;

/// Найти деревню по клеткам файла: сперва там, где её ставит генератор, потом в остальных местах. Нет её
/// нигде — она приходит в этот мир, и вместе с ним возвращаются её клетки: чем мир с деревней отличается
/// от такого же без неё.
pub(super) fn find(
    cells: &Cells,
    refuge: Place,
    build: impl Fn(Option<Place>) -> World,
) -> (World, Option<Patch>) {
    let land = build(Some(refuge));
    let Some(village) = land.village.as_ref().filter(|village| !village.fits(cells)) else {
        return (land, None);
    };
    let others = [Place::Surface, Place::Deep, Place::Sky];
    for place in others.into_iter().filter(|&place| place != village.place) {
        let other = build(Some(place));
        // В выбранном месте деревня могла не поместиться и встать проще.
        let stands = other.village.as_ref();
        if stands.is_some_and(|village| village.place == place && village.fits(cells)) {
            return (other, None);
        }
    }
    let bare = build(None);
    let tiles = land.tiles.iter().zip(&bare.tiles).enumerate();
    let own = tiles.filter(|(_, (tile, bare))| tile != bare);
    let own = own.map(|(i, (&tile, _))| (place(i), tile)).collect();
    let patch = Patch::of(&land, own);
    (land, Some(patch))
}

impl GameWorld {
    /// Таблички и тайники руин — туда, где руины стоят в этом мире. С тех пор генератор часть их
    /// передвинул, а сами они приходят клетками из файла. Руину узнаём по терминалу с её главой журнала.
    pub(super) fn find_ruins(&mut self) {
        for i in 0..self.land.ruins.len() {
            let ruin = self.land.ruins[i];
            let is_buried = ruin.sign.is_some_and(|sign| self.is_wall(sign));
            let is_robbed = !self.has_chest(ruin.chest, false);
            if !is_buried && !is_robbed {
                continue;
            }
            let chapter = CAMP_CHAPTERS + i as u8;
            let mut desks = self.land.chapters.iter();
            let desk = desks.find(|&&(_, saved)| saved == chapter);
            let desk = desk.map(|&(desk, _)| desk);
            let desk = desk.filter(|desk| self.cells.tile(desk.x, desk.y) == TERMINAL);
            if let Some(desk) = desk.filter(|_| is_robbed) {
                let room = (desk.x - 14..=desk.x + 14).map(|x| Cell { x, ..desk });
                let chest = room.into_iter().find(|&cell| self.has_chest(cell, true));
                self.land.ruins[i].chest = chest.unwrap_or(ruin.chest);
            }
            if is_buried {
                let spot = desk.and_then(|desk| self.sign_spot(desk));
                let ruin = &mut self.land.ruins[i];
                ruin.sign = spot;
                ruin.floor = desk
                    .filter(|_| spot.is_some())
                    .map_or(ruin.floor, |desk| desk.y + 1);
            }
        }
    }

    /// Стоит ли в клетке сундук, а с `is_treasure` — неразборный.
    fn has_chest(&self, cell: Cell, is_treasure: bool) -> bool {
        self.building_at(cell).is_some_and(|i| {
            let building = &self.buildings[i];
            building.chest.is_some() && (building.permanent || !is_treasure)
        })
    }

    /// Пол комнаты у её левой стены. Обломок на полу табличке не мешает: она встаёт на него.
    fn sign_spot(&self, desk: Cell) -> Option<Cell> {
        let mut spot = None;
        for x in (desk.x - 13..desk.x).rev() {
            let floor = Cell { x, ..desk };
            let above = Cell {
                y: desk.y - 1,
                ..floor
            };
            let cell = match self.is_wall(floor) {
                true if self.is_wall(above) => break,
                true => above,
                false => floor,
            };
            if self.holds_sign(cell) && self.building_at(cell).is_none() {
                spot = Some(cell);
            }
        }
        spot
    }

    /// Дорожные таблички — на землю этого мира: их ставят по траве генератора, а здесь столбец бывает
    /// другим. Табличка в породе или в воздухе съезжает по своему столбцу. Места не нашлось — её нет.
    pub(super) fn settle_signs(&mut self) {
        let volcano = self.land.volcano_sign.take();
        let signs = core::mem::take(&mut self.land.signs);
        for (i, mut sign) in signs.into_iter().enumerate() {
            // Эти две стоят у своих домов.
            if !matches!(&*sign.title, "Мурград" | "Пекарня") {
                let Some(cell) = self.ground_sign(sign.cell) else {
                    continue;
                };
                sign.cell = cell;
            }
            if volcano == Some(i) {
                self.land.volcano_sign = Some(self.land.signs.len());
            }
            self.land.signs.push(sign);
        }
    }

    fn ground_sign(&self, cell: Cell) -> Option<Cell> {
        if self.holds_sign(cell) {
            return Some(cell);
        }
        let rows = (1..20).flat_map(|k| [cell.y + k, cell.y - k]);
        let mut spots = rows.map(|y| Cell { y, ..cell });
        spots.find(|&spot| {
            (2..HEIGHT as i32 - 1).contains(&spot.y)
                && self.cells.tile(spot.x, spot.y) == AIR
                && self.holds_sign(spot)
        })
    }
}
