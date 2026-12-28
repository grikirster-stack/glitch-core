//! Показ в Мурграде (FashionShow и VillageCat._outfit_notice).
use super::{
    guides::{WorldGuides, WORLDS},
    used, ConfigFile, Variant, SECTION,
};
use crate::world::NPCS;
use alloc::{format, string::String};

pub const SEE: f64 = 44.;
pub const MIN_CELLS: usize = 6;
const PRAISE: [&str; 6] = [
    "Ой, какой наряд! Сама бы такой вышила. Спасибо за показ!",
    "Клац! Красота, как из кузни. Спасибо за показ!",
    "Тс-с… вот это узор! В пещерах такого не видал. Спасибо!",
    "Мур-мур, как цветочек! Спасибо за показ!",
    "Звёзды так не сияют, как твой наряд! Спасибо!",
    "Бип-мяу! На моей звезде такого нет. Спасибо за показ!",
];

pub fn wears(cells: &[u8]) -> bool {
    cells.len() == 56 && used(cells) >= MIN_CELLS as i64
}

pub fn praise(index: i64) -> &'static str {
    PRAISE[index.rem_euclid(PRAISE.len() as i64) as usize]
}

pub fn shown_name(index: i64) -> &'static str {
    NPCS[index.clamp(0, NPCS.len() as i64 - 1) as usize].name
}

pub fn thanks_note(name: &str, seen: usize, all: usize) -> String {
    if seen >= all {
        format!("{name}: «Спасибо!» Наряд видел весь Мурград")
    } else {
        format!("{name}: «Спасибо за показ!» Видели {seen} из {all}")
    }
}

pub fn world_note(biome: &str, fresh: bool) -> String {
    let Some((_, guide)) = WORLDS.iter().find(|(id, _)| *id == biome) else {
        return String::new();
    };
    if fresh {
        format!("Наряд мира «{}» — в ателье, среди схем", guide.name)
    } else {
        format!("Наряд мира «{}» у тебя уже есть", guide.name)
    }
}

/// Память зрителей своя на каждом устройстве. За смену житель реагирует только раз,
/// даже если герой успеет сменить рисунок.
#[derive(Default)]
pub struct Show {
    seen: [Option<i64>; NPCS.len()],
}

impl Show {
    pub fn seen_on(&self, day: i64) -> usize {
        self.seen.iter().filter(|&&d| d == Some(day)).count()
    }

    pub fn notice(
        &mut self,
        npc: usize,
        cells: &[u8],
        day: i64,
        distance: f64,
        inside: bool,
        creative: bool,
    ) -> bool {
        if inside || creative || !(0.0..=SEE).contains(&distance) || !wears(cells) {
            return false;
        }
        let Some(last) = self.seen.get_mut(npc) else {
            return false;
        };
        if last.unwrap_or(-1) == day {
            return false;
        }
        *last = Some(day);
        true
    }
}

/// Счёт модельера и схемы, которые открылись за полные показы.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Score {
    pub thanks: i64,
    pub guides: WorldGuides,
}

impl Score {
    pub fn read(config: &ConfigFile) -> Self {
        let thanks = match config.get(SECTION, "thanks") {
            Some(Variant::Int(n)) => (*n).max(0),
            _ => 0,
        };
        Self {
            thanks,
            guides: WorldGuides::read(config),
        }
    }

    pub fn write(&self, config: &mut ConfigFile) {
        config.set(SECTION, "thanks", Variant::Int(self.thanks));
        self.guides.write(config);
    }

    pub fn text(&self) -> String {
        let mut cfg = ConfigFile::default();
        self.write(&mut cfg);
        cfg.album_text()
    }

    pub fn add(&mut self, n: i64) {
        self.thanks = self.thanks.saturating_add(n.max(0));
    }

    pub fn award(&mut self, biome: &str) -> bool {
        self.guides.unlock(biome)
    }
}
