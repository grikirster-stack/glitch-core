//! Плоды принадлежат номеру растения даже при отмене и повторе разных мазков.
use super::History;
use crate::{
    terrain::Biome,
    world::{Barren, GameWorld},
    worldgen::PlantKind,
};
use alloc::collections::BTreeMap;

#[derive(Default)]
pub(super) struct Garden {
    fruit: BTreeMap<usize, u8>,
    told: bool,
    hint: bool,
}

impl History {
    /// Один раз за сеанс после посадки подписанной кистью без нашивки.
    pub fn take_dna_hint(&mut self) -> bool {
        core::mem::take(&mut self.garden.hint)
    }
}

impl Garden {
    pub(super) fn hint(&mut self) {
        if !self.told {
            self.told = true;
            self.hint = true;
        }
    }

    /// Растение повалит взрыв, а он плодов не считает.
    pub(super) fn remember(&mut self, i: usize, fruit: u8) {
        self.fruit.insert(i, fruit);
    }

    /// MapEditor._plant_alive. Во время прогулки котик мог собрать часть
    /// урожая. При каждом снятии запоминаем, сколько осталось на ветках.
    pub(super) fn set_alive(&mut self, world: &mut GameWorld, i: usize, alive: bool) {
        let Some(p) = world.plants.get_mut(i) else {
            return;
        };
        if alive {
            p.fruit = self.fruit.get(&i).copied().unwrap_or(0);
        } else {
            self.fruit.insert(i, core::mem::take(&mut p.fruit));
        }
        p.alive = alive;
    }
}

pub(super) fn denial(why: Barren) -> &'static str {
    match why {
        Barren::Filled => "Сажают в пустую клетку над землёй",
        Barren::NoSand => "Пальма растёт только на песке",
        Barren::NoSoil => "Сажают на траву или землю",
        Barren::Covered => "Над ростком нужно место",
        Barren::Taken => "Тут уже растёт — посади рядом",
        Barren::Close => "Слишком близко к другому растению",
        Barren::Crowded => "Дереву тесно: оставь клетку до соседнего дерева",
        Barren::Fountain => "Тут фонтан — посади в стороне",
    }
}

pub(super) fn protected(kind: PlantKind, biome: Biome) -> &'static str {
    use PlantKind::*;
    match kind {
        Sakura => "Сакура редактор не стирает.",
        Apple => "Яблоня редактор не стирает.",
        Bush => "Цветочный куст редактор не стирает.",
        Palm => "Пальма редактор не стирает.",
        Spruce if biome == Biome::Forest => "Ель редактор не стирает.",
        Spruce => "Ёлочка редактор не стирает.",
        Mushroom => "Гигантский гриб редактор не стирает.",
        Rubber => "Каучуковое дерево редактор не стирает.",
        Wheat => "Колоски редактор не стирает.",
        Nest => "Гнездо пыхтунов редактор не стирает.",
        Cow => "Коровка-котик редактор не стирает.",
        Boletus => "Боровики редактор не стирает.",
    }
}
