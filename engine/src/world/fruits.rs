//! Плоды края (scripts/world/biomes.gd, `local_item`): вишни, яблоки и кокосы растут не везде, и где их нет, жители,
//! покупатели и котолёт просят вместо них местный плод. Файл мира может посадить сакуру и в Снегу (`world.plants.kinds`,
//! docs/world-packs.md) — тогда вишни там свои.

use super::GameWorld;
use crate::{catalog::Item, terrain::Biome, worldgen::PlantKind};

/// На чём растут плоды, которые бывают не везде.
const TREES: [(Item, PlantKind); 3] = [
    (Item::CHERRY, PlantKind::Sakura),
    (Item::APPLE, PlantKind::Apple),
    (Item::COCONUT, PlantKind::Palm),
];

/// Какие плоды в этом краю свои.
#[derive(Clone, Copy, Debug)]
pub struct Fruits {
    pub(super) biome: Biome,
    /// Эти деревья посадил файл мира, хотя краю они не положены.
    planted: [bool; TREES.len()],
}

impl From<Biome> for Fruits {
    fn from(biome: Biome) -> Self {
        Self::usual(biome)
    }
}

impl Fruits {
    /// Обычный край, без файла мира.
    pub(super) const fn usual(biome: Biome) -> Self {
        Self {
            biome,
            planted: [false; TREES.len()],
        }
    }

    /// Плод, который здесь не растёт, меняют на местный.
    pub(super) fn local(self, item: Item) -> Item {
        let tree = TREES.iter().position(|&(fruit, _)| fruit == item);
        if tree.is_none_or(|tree| self.planted[tree]) {
            return item;
        }
        match self.biome {
            Biome::Snow | Biome::Mountains | Biome::Forest => Item::SEED_SPRUCE,
            Biome::Mushroom | Biome::Hell => Item::MUSHROOM,
            Biome::Bones => Item::COCONUT,
            Biome::Meadow | Biome::City => item,
        }
    }

    /// Растёт ли здесь такой плод.
    pub(super) fn has(self, item: Item) -> bool {
        self.local(item) == item
    }
}

impl GameWorld {
    /// Плоды края, где сейчас котик.
    pub fn fruits(&self) -> Fruits {
        let is_planted = |(_, tree)| self.land.wild.contains(&tree);
        Fruits {
            biome: self.land.biome,
            planted: TREES.map(is_planted),
        }
    }
}
