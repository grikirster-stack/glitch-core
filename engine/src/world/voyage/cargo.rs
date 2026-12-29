//! Груз на рейс в каждый край (scripts/world/biomes.gd).

use super::super::quests::local;
use crate::{catalog::Item, terrain::Biome};
use alloc::vec::Vec;

/// Обратный рейс в открытый край просит такую долю груза: каждого — хоть одну штуку.
const RETURN: u32 = 4;

/// Что пригодится в этом краю: в Снегу — дрова и уголь, в Грибном лесу — свет, в горах — кокосы.
fn full(land: Biome) -> &'static [(Item, u32)] {
    match land {
        Biome::Meadow => &[
            (Item::LOG, 30),
            (Item::STONE, 60),
            (Item::COAL, 20),
            (Item::APPLE, 8),
        ],
        Biome::Snow => &[
            (Item::LOG, 30),
            (Item::STONE, 80),
            (Item::COAL, 20),
            (Item::COPPER_ORE, 15),
            (Item::IRON_ORE, 8),
            (Item::APPLE, 8),
            (Item::FLOWER, 5),
        ],
        Biome::Mushroom => &[
            (Item::LOG, 30),
            (Item::LAMP, 14),
            (Item::SPORE_FIBER, 24),
            (Item::GLASS, 16),
            (Item::CRYSTAL, 14),
            (Item::IRON_INGOT, 8),
            (Item::SEED_BUSH, 4),
        ],
        Biome::City => &[
            (Item::STONE, 100),
            (Item::GLASS, 20),
            (Item::COPPER_INGOT, 10),
            (Item::IRON_INGOT, 10),
            (Item::PANEL, 20),
            (Item::CHERRY, 8),
        ],
        Biome::Mountains => &[
            (Item::STONE, 120),
            (Item::IRON_ORE, 20),
            (Item::COAL, 25),
            (Item::LOG, 20),
            (Item::LAMP, 8),
            (Item::COCONUT, 4),
        ],
        Biome::Hell => &[
            (Item::STONE, 140),
            (Item::CRYSTAL, 16),
            (Item::IRON_INGOT, 14),
            (Item::GLASS, 14),
            (Item::COCONUT, 6),
        ],
        Biome::Forest => &[
            (Item::STONE, 100),
            (Item::LAMP, 12),
            (Item::IRON_INGOT, 18),
            (Item::GLASS, 14),
            (Item::COAL, 24),
            (Item::CRYSTAL, 10),
        ],
        Biome::Bones => &[
            (Item::LOG, 60),
            (Item::LAMP, 16),
            (Item::IRON_INGOT, 28),
            (Item::GLASS, 16),
            (Item::COAL, 36),
            (Item::CRYSTAL, 10),
            (Item::APPLE, 10),
        ],
    }
}

/// Гостинцы котёнку со звезды: угощение, свет и брёвна, из которых выйдут и ступеньки, и крыша. По прилёте
/// они ждут в сундуке у котолёта.
const TREATS: [(Item, u32); 3] = [(Item::LOG, 12), (Item::LAMP, 2), (Item::APPLE, 4)];

pub(super) fn treats(here: Biome) -> Vec<(Item, u32)> {
    let treats = TREATS.map(|(item, count)| (local(item, here), count));
    treats.to_vec()
}

/// Список груза в край `to`. Собирают его здесь, поэтому плод, который тут не растёт, заменяет
/// местный. `known` — там уже были.
pub(super) fn list(to: Biome, known: bool, here: Biome) -> Vec<(Item, u32)> {
    let mut list: Vec<(Item, u32)> = Vec::new();
    for &(item, count) in full(to) {
        let item = local(item, here);
        match list.iter_mut().find(|(other, _)| *other == item) {
            Some((_, total)) => *total += count,
            None => list.push((item, count)),
        }
    }
    if known {
        for (_, count) in &mut list {
            *count = count.div_ceil(RETURN);
        }
    }
    list
}
