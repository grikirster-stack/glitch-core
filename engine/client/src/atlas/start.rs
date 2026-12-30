//! Где начать новый мир: в крае Мурры или в «Звёздном саду» — мире, который построил автор файла (docs/world-packs.md).
use super::Map;
use crate::{
    title::{land_key, land_name},
    tr::Lang,
};
use mur_glitch_core::{
    catalog::Catalog,
    globe,
    terrain::{Biome, Terrain},
    world::{GameWorld, Player, WorldFile},
};

const GARDEN: &str = include_str!("../../../../worlds/star_garden.json");
/// Так сад назвал автор. По названию его узнаём и среди миров игрока.
const TITLE: &str = "Звёздный сад";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Start {
    Land(Biome),
    Garden,
}

impl Default for Start {
    fn default() -> Self {
        Self::Land(Biome::Meadow)
    }
}

impl From<Biome> for Start {
    fn from(land: Biome) -> Self {
        Self::Land(land)
    }
}

fn garden() -> WorldFile {
    WorldFile::read(GARDEN).expect("файл сада лежит в самой игре")
}

impl Start {
    /// С чего начинали этот мир.
    pub fn of(world: &GameWorld) -> Self {
        if world.host_title() == Some(TITLE) {
            Self::Garden
        } else {
            Self::Land(world.land.biome)
        }
    }

    /// Место в списке: сначала края Мурры, за ними сад.
    pub fn number(self) -> usize {
        match self {
            Self::Land(land) => land as usize,
            Self::Garden => Biome::ALL.len(),
        }
    }

    /// Сосед по списку. За последним снова первый.
    pub fn turn(self, step: i32) -> Self {
        let count = Biome::ALL.len() as i32 + 1;
        let next = (self.number() as i32 + step).rem_euclid(count) as usize;
        Biome::ALL
            .get(next)
            .map_or(Self::Garden, |&land| land.into())
    }

    /// Как место зовётся в каталоге: «Мурград», «Звёздный сад».
    pub fn key(self) -> String {
        match self {
            Self::Land(land) => land_key(land),
            Self::Garden => TITLE.into(),
        }
    }

    /// И на экране. По-русски — прописными.
    pub fn name(self, lang: Lang) -> String {
        match self {
            Self::Land(land) => land_name(lang, land),
            Self::Garden if lang == Lang::default() => lang.shout(TITLE),
            Self::Garden => lang.text(TITLE).into(),
        }
    }

    /// Цвет и значок 7 × 7, как у [`globe::emblem`]. У сада — розовая планета с кольцом.
    pub fn emblem(self) -> (u32, &'static str) {
        match self {
            Self::Land(land) => globe::emblem(land),
            Self::Garden => (
                0xF4A6C8,
                "..###.* .#*#### .####*# .##**## ##*###. *.###.. .......",
            ),
        }
    }

    /// Новый мир с этим номером. Сад и среди миров игрока зовётся садом, а не лугом, на котором он вырос.
    pub fn found(self, seed: i64, player: Player) -> GameWorld {
        match self {
            Self::Land(land) => GameWorld::new(seed, land, player),
            Self::Garden => {
                let mut world = garden().found(seed, player);
                world.title = TITLE.into();
                world
            }
        }
    }

    /// Его карта, пока в нём никого нет. У сада на ней уже стоит всё, что построил автор.
    pub(super) fn map(self, seed: i64) -> Map {
        match self {
            Self::Land(land) => {
                let ground = Terrain::generate(seed, land);
                Map::new(self, ground, &Catalog::new(land), None)
            }
            Self::Garden => {
                let garden = garden().land(seed);
                let catalog = garden.catalog();
                let ground = Terrain {
                    seed,
                    biome: garden.biome,
                    tiles: garden.tiles,
                    surface: garden.surface,
                    tree_spots: garden.tree_spots,
                    rng_state: 0,
                };
                Map::new(self, ground, &catalog, garden.dome)
            }
        }
    }
}
