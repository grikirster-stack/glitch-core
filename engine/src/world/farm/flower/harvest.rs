//! Что услышит сорвавший цветок (LightBud.interact, Herbarium.news и LightThreads.harvest_note).
use super::{LightThread, COLORS, RAINBOW};
use crate::{
    catalog::{balance::LIGHT_BUD_PETALS, Catalog, Item},
    state::State,
};
use alloc::{format, string::String, vec::Vec};

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct PickedFlower {
    pub item: Item,
    /// Сколько цветов стало в гербарии, если этот увидели впервые.
    pub found: Option<usize>,
    /// Сразу после сбора, до притягивания лежавших на земле вещей на том же шаге.
    pub have: u32,
    /// Именно подарок за гербарий впервые попал в рюкзак.
    pub first_rocket: bool,
}

impl PickedFlower {
    pub fn news(self, catalog: &Catalog, light_threads: u8) -> Vec<String> {
        let Some(thread) = LightThread::from_petal(self.item) else {
            return Vec::new();
        };
        let name = catalog.item_name(self.item).to_lowercase();
        let mut lines = Vec::new();
        if self.found.is_some() {
            lines.push(catalog.first_line(self.item));
        }
        lines.push(format!(
            "Сорвано: {name} × {LIGHT_BUD_PETALS}. Цветок снова бутон: посвети — раскроется ещё раз."
        ));
        if let Some(count) = self.found {
            let color = COLORS[usize::from(thread.color())][0];
            lines.push(format!(
                "В гербарии света новый цветок: {color}. Собрано {count} из 8."
            ));
        }
        if light_threads & thread.bit() == 0 {
            lines.push(thread.harvest(self.have));
        }
        if self.found == Some(RAINBOW.into()) {
            lines.push("Гербарий света собран: все восемь цветков выросли у тебя! Держи салют в честь сада.".into());
        }
        lines
    }
}
