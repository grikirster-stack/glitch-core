//! Город котиков прежней раскладки (`World.CITY_LAYOUT`). До 0.73.0 домики стояли одной линией в стороне от
//! площадки, а канатки не было. Нынешний город ложится поверх клеток файла, постройки игрока остаются.

use super::GameWorld;
use crate::{
    catalog::Tile,
    terrain::{tile::AIR, WIDTH},
    world::{
        building::{self, Building},
        cable, index,
    },
    worldgen::{Cell, HEADROOM, LANTERN},
};

/// Тайл — природа, а не то, что поставил игрок (`World._wild_tile`).
pub(super) fn is_wild(tile: Tile) -> bool {
    matches!(
        tile,
        Tile::AIR
            | Tile::STONE
            | Tile::DIRT
            | Tile::GRASS
            | Tile::SAND
            | Tile::SANDSTONE
            | Tile::MOSS
            | Tile::TREE
            | Tile::LEAVES
            | Tile::WATER
            | Tile::COPPER_ORE
            | Tile::IRON_ORE
            | Tile::COAL_ORE
            | Tile::CRYSTAL_ORE
            | Tile::SCRAP_ORE
            | Tile::SULFUR_ORE
            | Tile::GEL
            | Tile::FOSSIL
            | Tile::OBSIDIAN
    )
}

impl GameWorld {
    /// Фонари прежних домиков висели бы в воздухе: их столбиков больше нет (`World.drop_stray_city_lanterns`).
    /// Фонарь у стены, на блоке или на земле повесил игрок, он остаётся.
    pub(super) fn drop_stray_lanterns(&mut self) {
        const LAMP: u8 = Tile::LIGHT_CRYSTAL.0;
        for x in 1..WIDTH as i32 - 1 {
            let street = i32::from(self.land.surface[x as usize]);
            for y in (street - HEADROOM).max(1)..street {
                let cell = Cell { x, y };
                let mut lamps = self.land.lamps.iter();
                let is_stray = self.cells.tile(x, y) == LAMP
                    && [(-1, 0), (1, 0), (0, -1), (0, 1)]
                        .iter()
                        .all(|(dx, dy)| self.cells.tile(x + dx, y + dy) == AIR)
                    && self.backs[index(cell)] == 0
                    && self.building_at(cell).is_none()
                    && !lamps
                        .any(|lamp| (lamp.post.x + lamp.side, lamp.post.y - LANTERN) == (x, y));
                if is_stray {
                    self.set_tile(x, y, AIR);
                }
            }
        }
    }

    /// Канатка над крышами (`World.ensure_city_cable`). Не встаёт, если место опоры занято или под канатом
    /// стена.
    pub(super) fn raise_city_cable(&mut self) -> bool {
        let city = self.land.city.as_ref();
        let Some(plan) = city.and_then(|city| city.cable.clone()) else {
            return false;
        };
        let machines = plan.machines();
        let is_free = machines.iter().all(|&(cell, _)| self.is_free(cell, (0, 0)));
        let space = self.space();
        let mut spans = plan.pylons.windows(2);
        if !is_free || !spans.all(|pair| cable::is_clear(&space, pair[0], pair[1])) {
            return false;
        }
        for record in building::records(machines) {
            let building = Building::read(record, &self.catalog, |cell| self.is_open(cell));
            self.install(building.expect("своя запись читается"));
        }
        for pair in plan.pylons.windows(2) {
            self.cable.tie(pair[0], pair[1]);
        }
        self.cable.hang(plan.pylons[0])
    }
}
