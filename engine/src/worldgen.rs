//! Мир после рельефа: руины, лагерь, вентиляция, деревня и город (ADR-037).
//! Порядок шагов и расход случайных чисел — как в World.generate.

mod camp;
mod city;
mod hidden;
pub mod house;
mod ruins;
mod vents;
mod village;

pub use city::{Cable, City};
pub use hidden::Place;
pub use ruins::Ruin;
pub use village::{Lamp, Liana, Lot, Village};

use crate::lore::Lore;
use crate::rng::Rng;
use crate::terrain::{tile::*, Biome, Terrain, HEIGHT, WIDTH};
use alloc::{boxed::Box, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Столбец лагеря, середина карты.
const CAMP: i32 = W / 2;
/// Ряд уровня моря.
const SEA: i32 = 52;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct Cell {
    pub x: i32,
    pub y: i32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Area {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

impl Area {
    pub fn contains(&self, x: i32, y: i32) -> bool {
        (self.x..self.x + self.w).contains(&x) && (self.y..self.y + self.h).contains(&y)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Stack {
    /// Номер IDs.I.
    pub item: u16,
    pub count: u16,
}

/// Сундук генератора. Разобрать его нельзя.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Chest {
    pub cell: Cell,
    pub items: Vec<Stack>,
}

/// Терминал открывает главу журнала: две в лагере, дальше по одной на руину.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Terminal {
    pub cell: Cell,
    pub chapter: u8,
}

pub struct World {
    pub seed: i64,
    pub biome: Biome,
    /// Идентификаторы IDs.T, индекс y * WIDTH + x.
    pub tiles: Box<[u8]>,
    pub surface: [u8; WIDTH],
    pub tree_spots: Vec<u16>,
    pub lore: Lore,
    pub ruins: Vec<Ruin>,
    pub terminals: Vec<Terminal>,
    pub chests: Vec<Chest>,
    pub vents: Vec<Cell>,
    /// Середина площадки лагеря, сюда игрок обычно ставит ядро.
    pub camp: Cell,
    /// Общая последовательность мира кончается на вентиляции. Дальше у каждого
    /// шага своя, от сида.
    pub rng_state: i64,
    /// Места нет, если деревне помешали все кандидаты.
    pub village: Option<Village>,
    pub city: Option<City>,
    pub houses: Vec<Lot>,
    pub lamps: Vec<Lamp>,
    pub lianas: Vec<Liana>,
    /// Фундаменты: эти клетки нельзя выкопать.
    pub protected: Vec<Area>,
}

impl World {
    pub fn generate(seed: i64, biome: Biome) -> Self {
        let Terrain {
            tiles,
            surface,
            tree_spots,
            rng_state,
            ..
        } = Terrain::generate(seed, biome);
        let mut world = Self {
            seed,
            biome,
            tiles,
            surface,
            tree_spots,
            lore: Lore::generate(seed),
            ruins: Vec::new(),
            terminals: Vec::new(),
            chests: Vec::new(),
            vents: Vec::new(),
            camp: Cell { x: CAMP, y: 0 },
            rng_state: 0,
            village: None,
            city: None,
            houses: Vec::new(),
            lamps: Vec::new(),
            lianas: Vec::new(),
            protected: Vec::new(),
        };
        let mut rng = Rng::resume(rng_state);
        world.place_ruins(&mut rng);
        world.place_camp();
        world.place_vents(&mut rng);
        world.rng_state = rng.state();
        world.place_village();
        world.place_city();
        world
    }

    pub fn is_protected(&self, x: i32, y: i32) -> bool {
        self.protected.iter().any(|area| area.contains(x, y))
    }

    fn protect(&mut self, x: i32, y: i32, w: i32, h: i32) {
        self.protected.push(Area { x, y, w, h });
    }

    /// За боковыми и нижним краями карты — коренная порода, выше неба пусто.
    pub fn tile(&self, x: i32, y: i32) -> u8 {
        if !(0..W).contains(&x) || y >= H {
            BEDROCK
        } else if y < 0 {
            AIR
        } else {
            self.tiles[index(x, y)]
        }
    }

    fn set(&mut self, x: i32, y: i32, id: u8) {
        if (0..W).contains(&x) && (0..H).contains(&y) {
            self.tiles[index(x, y)] = id;
        }
    }

    /// Ряд травы в столбце.
    fn top(&self, x: i32) -> i32 {
        i32::from(self.surface[x as usize])
    }

    // Как MachineBase.place_machine: постройка встаёт только в пустую клетку.
    fn place_chest(&mut self, cell: Cell, items: Vec<Stack>) {
        if self.tile(cell.x, cell.y) == AIR && self.chests.iter().all(|c| c.cell != cell) {
            self.chests.push(Chest { cell, items });
        }
    }
}

fn index(x: i32, y: i32) -> usize {
    (y * W + x) as usize
}

// clampi из Godot. При lo > hi побеждает нижняя граница, если число меньше неё.
fn clamp(n: i32, lo: i32, hi: i32) -> i32 {
    if n < lo {
        lo
    } else {
        n.min(hi)
    }
}
