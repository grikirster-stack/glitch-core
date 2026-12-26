//! Лишайник на траве, завесы и грибки в пещерах, стебли в просвете шляпок: scripts/world/decor.gd.
//! Что где растёт, решают сид мира и клетки того же столбца. Слой нигде не хранится: ответ
//! заново считается для каждой видимой клетки.

use crate::{
    terrain::{tile::*, HEIGHT, WIDTH},
    view::View,
    worldgen::World,
};

/// Виды декора в порядке картинок, у каждого по две фактуры.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Kind {
    /// Пузырник: внизу нити и низкий пузырь, выше связка пузырей.
    BubbleLow,
    BubbleHigh,
    Shelf,
    Puff,
    /// Завеса гиф с потолка: длинная из двух клеток или короткая.
    HyphaeTop,
    HyphaeLow,
    HyphaeShort,
    Polypore,
    Sacs,
    Tubes,
    /// Стебель свечника в просвете его шляпок.
    Stem,
}

impl Kind {
    pub const ALL: [Self; 11] = [
        Self::BubbleLow,
        Self::BubbleHigh,
        Self::Shelf,
        Self::Puff,
        Self::HyphaeTop,
        Self::HyphaeLow,
        Self::HyphaeShort,
        Self::Polypore,
        Self::Sacs,
        Self::Tubes,
        Self::Stem,
    ];
}

/// Фактур на вид.
pub const TEXTURES: usize = 2;

/// На скольких клетках из 1024 что-то растёт.
const ON_GRASS: u32 = 190;
const IN_CAVES: u32 = 40;
const IN_MIDDLE: u32 = 110;
const IN_DEEP: u32 = 120;
/// Завеса висит гроздьями по четыре столбца: доля гроздей и нитей внутри них.
const CLUSTERS: u32 = 560;
const THREADS: u32 = 600;

/// Соли хэша: у каждого вопроса к клетке свой поток.
const STEM: u32 = 1;
const FLOOR: u32 = 4;
const CLUSTER: u32 = 5;
const CEILING: u32 = 6;

pub struct Decor<'a> {
    land: &'a World,
    tiles: &'a [u8],
    view: &'a View,
    mix: u32,
}

impl<'a> Decor<'a> {
    /// `tiles` — клетки мира сейчас, `land` помнит только те, с которых он начался.
    pub fn new(land: &'a World, tiles: &'a [u8], view: &'a View) -> Self {
        Self {
            land,
            tiles,
            view,
            mix: scatter(land.seed as u32, 0x4445_4352, 7, 0),
        }
    }

    /// Номер картинки в [`crate::art::decor`] или `None`, если в клетке пусто.
    pub fn at(&self, x: usize, y: usize) -> Option<usize> {
        if !(2..HEIGHT - 2).contains(&y) {
            return None;
        }
        match self.tile(x, y) {
            AIR => {}
            LEAVES => {
                let mut under = (y + 1..HEIGHT.min(y + 6)).map(|row| self.tile(x, row));
                let trunk = under.find(|&tile| tile != LEAVES) == Some(TREE);
                return trunk.then(|| picture(Kind::Stem, self.hash(x, y, STEM)));
            }
            _ => return None,
        }
        let (above, below) = (self.tile(x, y - 1), self.tile(x, y + 1));
        if is_rock(below) {
            let hash = self.hash(x, y, FLOOR);
            if let Some(kind) = self.on_floor(x, y, hash) {
                return Some(picture(kind, hash));
            }
        } else if below == AIR && self.tile(x, y + 2) == GRASS {
            let hash = self.hash(x, y + 1, FLOOR);
            if self.on_floor(x, y + 1, hash) == Some(Kind::BubbleLow) {
                return Some(picture(Kind::BubbleHigh, hash));
            }
        }
        if is_rock(above) {
            let is_long = below == AIR && self.tile(x, y + 2) == AIR;
            let kind = if is_long {
                Kind::HyphaeTop
            } else {
                Kind::HyphaeShort
            };
            return self.hanging(x, y, kind);
        }
        // Низ завесы, которая свисает с потолка клеткой выше.
        let ends_here = above == AIR && below == AIR && is_rock(self.tile(x, y - 2));
        ends_here
            .then(|| self.hanging(x, y - 1, Kind::HyphaeLow))
            .flatten()
    }

    fn tile(&self, x: usize, y: usize) -> u8 {
        self.tiles[y * WIDTH + x]
    }

    fn hash(&self, x: usize, y: usize, salt: u32) -> u32 {
        scatter(x as u32, y as u32, salt, self.mix)
    }

    /// Что растёт на полу в пустой клетке.
    fn on_floor(&self, x: usize, y: usize, hash: u32) -> Option<Kind> {
        let (share, pick) = (hash & 1023, hash >> 10 & 1023);
        if self.tile(x, y + 1) == GRASS {
            // На мостовой Города котиков лишайник не растёт.
            if share >= ON_GRASS || self.view.is_paved(x) {
                return None;
            }
            return Some(match pick {
                0..380 if self.tile(x, y - 1) == AIR => Kind::BubbleLow,
                0..700 => Kind::Shelf,
                _ => Kind::Puff,
            });
        }
        let (dense, kind) = match self.view.depth_at(x, y) {
            0 if y <= usize::from(self.land.surface[x]) => return None,
            0 => (IN_CAVES, Kind::Shelf),
            1 => (IN_MIDDLE, Kind::Polypore),
            _ if pick < 640 => (IN_DEEP, Kind::Sacs),
            _ => (IN_DEEP, Kind::Tubes),
        };
        (share < dense).then_some(kind)
    }

    /// Завеса с потолка над клеткой (x, y): только в средних пещерах.
    fn hanging(&self, x: usize, y: usize, kind: Kind) -> Option<usize> {
        let hash = self.hash(x, y, CEILING);
        let hangs = hash & 1023 < THREADS
            && self.hash(x >> 2, y, CLUSTER) & 1023 < CLUSTERS
            && self.view.depth_at(x, y) == 1;
        hangs.then(|| picture(kind, hash))
    }
}

/// Порода и руда. На постройках и мебели ничего не растёт.
fn is_rock(tile: u8) -> bool {
    matches!(
        tile,
        STONE
            | DIRT
            | GRASS
            | SAND
            | SANDSTONE
            | COPPER_ORE
            | IRON_ORE
            | CRYSTAL_ORE
            | COAL_ORE
            | SCRAP_ORE
            | BEDROCK
            | SULFUR_ORE
    )
}

fn picture(kind: Kind, hash: u32) -> usize {
    kind as usize * TEXTURES + (hash >> 20 & 1) as usize
}

/// Хэш клетки. Случайных чисел мира декор не тратит, поэтому на рельеф не влияет.
fn scatter(x: u32, y: u32, salt: u32, mix: u32) -> u32 {
    const BITS: u32 = 0x7fff_ffff;
    let sum = x
        .wrapping_mul(0x27d4_eb2d)
        .wrapping_add(y.wrapping_mul(0x1656_67b1))
        .wrapping_add(salt.wrapping_mul(0x61c8_8647))
        .wrapping_add(mix);
    let hash = sum & BITS;
    let hash = (hash ^ hash >> 15).wrapping_mul(0x2c1b_3c6d) & BITS;
    let hash = (hash ^ hash >> 12).wrapping_mul(0x297a_2d39) & BITS;
    hash ^ hash >> 15
}
