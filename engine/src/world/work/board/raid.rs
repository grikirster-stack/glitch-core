//! Что помяли тени (`FarmBoard.dented` из scripts/world/farm_board.gd). Пока оно не починено, новых налётов
//! нет, а сама постройка может стоять, и раньше об этом не говорил никто.

use super::{Mark, Row, Section};
use crate::world::{Building, GameWorld, Work};
use alloc::vec::Vec;

impl GameWorld {
    /// Помятые налётом постройки слева направо. Росток света говорит о себе сам, а в общем мире каждый
    /// чинит своё.
    pub(in crate::world) fn ruins(&self) -> Vec<usize> {
        let is_shared = self.is_open_to_friends();
        let is_ruin = |&i: &usize| {
            let building = &self.buildings[i];
            let is_ours = !is_shared || self.owner(i) == Some(self.uid);
            let is_bud = matches!(building.work, Work::Bud(_));
            building.broken && is_ours && !is_bud && !self.is_off_limits(building.cell)
        };
        let mut ruins: Vec<usize> = (0..self.buildings.len()).filter(is_ruin).collect();
        ruins.sort_by_key(|&i| (self.buildings[i].cell.x, self.buildings[i].cell.y));
        ruins
    }

    /// Помятое зовёт, пока его не починят. Причина зова та же, что у ростка.
    pub(super) fn ruins_section(&self) -> Section {
        let rows = self.ruins().into_iter().filter_map(|i| {
            let Building { kind, cell, .. } = self.buildings[i];
            let item = kind.item()?;
            let words = "помяли тени: почини камнем";
            Some(Row {
                why: Some("помят"),
                ..Row::new(item, self.catalog.item_name(item), words, Mark::Asks).at(cell)
            })
        });
        Section::new("ПОСЛЕ НАЛЁТА", "", rows.collect())
    }
}
