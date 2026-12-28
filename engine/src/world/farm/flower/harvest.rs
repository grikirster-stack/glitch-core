//! Что услышит сорвавший цветок (LightBud.interact, Herbarium.news и LightThreads.harvest_note).
use super::{color_of, COLORS, RAINBOW};
use crate::{
    catalog::{
        balance::{LIGHT_BUD_PETALS, LIGHT_THREAD_PETALS, LIGHT_THREAD_RAINBOW},
        Catalog, Item,
    },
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
        let color = color_of(self.item);
        if color == 0 {
            return Vec::new();
        }
        let name = catalog.item_name(self.item).to_lowercase();
        let mut lines = Vec::new();
        if self.found.is_some() {
            lines.push(catalog.first_line(self.item));
        }
        lines.push(format!(
            "Сорвано: {name} × {LIGHT_BUD_PETALS}. Цветок снова бутон: посвети — раскроется ещё раз."
        ));
        if let Some(count) = self.found {
            let color = COLORS[usize::from(color)][0];
            lines.push(format!(
                "В гербарии света новый цветок: {color}. Собрано {count} из 8."
            ));
        }
        if light_threads & (1 << (color - 1)) == 0 {
            lines.push(thread(color, self.have));
        }
        if self.found == Some(RAINBOW.into()) {
            lines.push("Гербарий света собран: все восемь цветков выросли у тебя! Держи салют в честь сада.".into());
        }
        lines
    }
}

fn thread(color: u8, have: u32) -> String {
    let which = [
        "",
        "красную",
        "зелёную",
        "жёлтую",
        "синюю",
        "пурпурную",
        "голубую",
        "белую",
        "радужную",
    ][usize::from(color)];
    let need = if color == RAINBOW {
        LIGHT_THREAD_RAINBOW
    } else {
        LIGHT_THREAD_PETALS
    };
    if have >= need as u32 {
        format!("Лепестков хватает на {which} нитку света: возьми их в лапу и поставь, как блок.")
    } else {
        format!("На {which} нитку света: {have} из {need} лепестков.")
    }
}
