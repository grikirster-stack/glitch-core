//! Базовый рельеф мира до размещения руин и выравнивания лагеря (ADR-037).
//! Вход — сид конкретного мира, как у World.generate, и его биом.
//! Из WorldPack поддержана ровная площадка мастерской.

mod deposits;
mod noise;
pub mod tile;

pub(crate) use self::noise::{Noise, Value};
use self::tile::*;
use crate::state::State;
use crate::{hash, rng::Rng};
use alloc::{boxed::Box, format, vec, vec::Vec};

pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 180;
pub(crate) const SEA_LEVEL: usize = 52;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Biome {
    Meadow,
    Snow,
    Mushroom,
    City,
    Mountains,
    Hell,
    Forest,
    Bones,
}

impl Biome {
    /// Порядок перелётов и идентификаторы из Biomes.ORDER.
    pub const ALL: [Self; 8] = [
        Self::Meadow,
        Self::Snow,
        Self::Mushroom,
        Self::City,
        Self::Mountains,
        Self::Hell,
        Self::Forest,
        Self::Bones,
    ];

    pub fn id(self) -> &'static str {
        match self {
            Self::Meadow => "meadow",
            Self::Snow => "snow",
            Self::Mushroom => "mushroom",
            Self::City => "city",
            Self::Mountains => "mountains",
            Self::Hell => "hell",
            Self::Forest => "forest",
            Self::Bones => "bones",
        }
    }

    /// Сид этого края в игре, которая началась в мире `home` (`Biomes.world_seed`).
    pub fn seed(self, home: i64) -> i64 {
        if self == Self::Meadow {
            return home;
        }
        i64::from(hash::text(&format!("{home}/{}", self.id()))) % 2_000_000_000
    }

    pub(crate) fn relief(self) -> Relief {
        let (height, hills, caves, trees) = match self {
            Self::Mountains => (40., 2.6, 1.25, 0.5),
            Self::Hell => (46., 1.3, 1.15, 0.),
            Self::City => (44., 0.25, 0.7, 0.3),
            Self::Forest => (42., 1.5, 0.9, 0.),
            Self::Bones => (44., 1.8, 1.3, 0.),
            _ => (44., 1., 1., 1.),
        };
        let lava = if self == Self::Hell { 2.6 } else { 1. };
        Relief {
            height,
            hills,
            caves,
            trees,
            lava,
            tunnels: 4,
            ores: [1.; ORES.len()],
        }
    }

    fn richness(self, ore: u8) -> f64 {
        match (self, ore) {
            (Self::Mountains, COAL_ORE | COPPER_ORE) => 1.4,
            (Self::Mountains, IRON_ORE) => 1.7,
            (Self::Mountains, CRYSTAL_ORE) => 1.3,
            (Self::Hell, COAL_ORE) | (Self::City, SCRAP_ORE) => 1.6,
            (Self::Hell, CRYSTAL_ORE) => 1.5,
            (Self::Hell, SULFUR_ORE) => 2.2,
            (Self::Hell | Self::Bones, IRON_ORE)
            | (Self::City, COPPER_ORE)
            | (Self::Forest, COAL_ORE) => 1.2,
            (Self::Bones, COAL_ORE) => 0.8,
            (Self::Bones, COPPER_ORE) => 1.1,
            _ => 1.,
        }
    }
}

/// Рельеф (`Biomes.GEN`): средняя высота, холмы, пещеры, деревья и лава. У своего мира сервера он из файла мира, а край
/// на него не влияет.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Relief {
    pub height: f64,
    pub hills: f64,
    pub caves: f64,
    pub trees: f64,
    pub lava: f64,
    /// Сколько длинных ходов прорыто под землёй.
    pub tunnels: i32,
    /// Во сколько раз больше жил каждой руды, по порядку [`ORES`]. Край богат рудой сам по себе, это — сверх того.
    pub ores: [f64; ORES.len()],
}

/// Руды и как их зовут в файле мира. Порядок — приоритет при пересечении жил.
pub(crate) const ORES: [(&str, u8); 6] = [
    ("coal", COAL_ORE),
    ("scrap", SCRAP_ORE),
    ("copper", COPPER_ORE),
    ("iron", IRON_ORE),
    ("crystal", CRYSTAL_ORE),
    ("sulfur", SULFUR_ORE),
];
/// Место кристаллов в [`ORES`].
const CRYSTAL: usize = 4;

/// Порог шума для жилы: её больше в `times` раз — порог ниже, а на нуле он выше любого шума (`World.ore_threshold`).
fn threshold(usual: f64, times: f64, step: f64) -> f64 {
    if times <= 0. {
        2.
    } else {
        usual + (1. - times) * step
    }
}

/// Набор краёв. По биту на край, в порядке [`Biome::ALL`].
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Lands(pub u8);

impl Lands {
    pub fn has(self, biome: Biome) -> bool {
        self.0 & 1 << biome as u8 != 0
    }

    pub fn note(&mut self, biome: Biome) {
        self.0 |= 1 << biome as u8;
    }

    pub fn count(self) -> usize {
        self.0.count_ones() as usize
    }

    pub fn is_full(self) -> bool {
        self.count() == Biome::ALL.len()
    }
}

impl FromIterator<Biome> for Lands {
    fn from_iter<T: IntoIterator<Item = Biome>>(biomes: T) -> Self {
        let mut lands = Self::default();
        biomes.into_iter().for_each(|biome| lands.note(biome));
        lands
    }
}

pub struct Terrain {
    pub seed: i64,
    pub biome: Biome,
    /// Идентификаторы IDs.T, индекс y * WIDTH + x.
    pub tiles: Box<[u8]>,
    pub surface: [u8; WIDTH],
    pub tree_spots: Vec<u16>,
    /// Следующий этап получит ту же последовательность, что и руины в Godot.
    pub rng_state: i64,
}

impl Terrain {
    pub fn generate(seed: i64, biome: Biome) -> Self {
        Self::shaped(seed, biome, biome.relief())
    }

    pub(crate) fn shaped(seed: i64, biome: Biome, relief: Relief) -> Self {
        Self::build(seed, biome, Some(relief))
    }

    /// Ровная площадка мастерской (`Creative.canvas_text("flat", biome)`).
    pub fn flat(seed: i64, biome: Biome) -> Self {
        Self::build(seed, biome, None)
    }

    fn build(seed: i64, biome: Biome, relief: Option<Relief>) -> Self {
        let mut map = Self {
            seed,
            biome,
            tiles: vec![AIR; WIDTH * HEIGHT].into_boxed_slice(),
            surface: [0; WIDTH],
            tree_spots: Vec::new(),
            rng_state: 0,
        };
        let mut rng = Rng::new(seed);
        map.rock(&mut rng, relief);
        if let Some(relief) = relief {
            map.caves(&mut rng, relief);
            map.veins(relief.ores);
        }
        // Песчаные карманы, глина и кости не зависят от богатства руд WorldPack.
        map.deposits();
        // Ровная площадка целиком выше моря, без пещер и лавы.
        if let Some(relief) = relief {
            map.liquids(relief.lava);
            if biome == Biome::Hell {
                map.obsidian();
            }
        }
        map.plants(&mut rng, relief.map_or(0., |relief| relief.trees));
        map.rng_state = rng.state();
        map
    }

    fn noise(&self, offset: i32, frequency: f32, octaves: u8, smooth: bool) -> Noise {
        Noise::new(
            (self.seed as i32).wrapping_add(offset),
            frequency,
            octaves,
            smooth,
        )
    }

    fn rock(&mut self, rng: &mut Rng, relief: Option<Relief>) {
        let height = self.noise(0, 0.0065, 4, true);
        let hill = self.noise(11, 0.021, 2, false);
        let crystal = self.noise(51, 0.0085, 2, true);
        let (base, hills) = relief.map_or((44., 0.), |relief| (relief.height, relief.hills));
        for (x, top) in self.surface.iter_mut().enumerate() {
            let h = base
                + f64::from(height.line(x as f32)) * 15.0 * hills
                + f64::from(hill.line(x as f32)) * 5.0 * hills;
            *top = ((h + 0.5) as u8).clamp(16, 160);
            if self.biome == Biome::Bones {
                *top = ((*top + 1) / 3 * 3).clamp(16, 160);
            }
        }
        let peaks = if self.biome == Biome::Mountains {
            30.max(*self.surface.iter().min().unwrap() + 6)
        } else {
            0
        };
        // Кристаллы расходуют общий ГСЧ даже у нижней границы и при нулевом шансе.
        let chance = relief.map_or(0., |relief| 0.05 * relief.ores[CRYSTAL]);
        for (x, &row) in self.surface.iter().enumerate() {
            let top = usize::from(row);
            let rich = f64::from(crystal.line(x as f32)) > 0.34;
            for y in top..HEIGHT {
                let mut t = if row < peaks && y <= top + 3 {
                    STONE
                } else if y == top {
                    GRASS
                } else if self.biome == Biome::Bones && y <= top + 6 {
                    SANDSTONE
                } else if y <= top + 3 {
                    DIRT
                } else if y >= HEIGHT - 3 {
                    BEDROCK
                } else if y == HEIGHT - 4 {
                    SCRAP_ORE
                } else {
                    STONE
                };
                if rich && y > top + 2 && f64::from(rng.randf()) < chance {
                    t = CRYSTAL_ORE;
                }
                if top >= SEA_LEVEL && y <= top + 3 && matches!(t, STONE | DIRT) {
                    t = SAND;
                }
                self.tiles[y * WIDTH + x] = t;
            }
        }
    }

    fn caves(&mut self, rng: &mut Rng, Relief { caves, tunnels, .. }: Relief) {
        let large = self.noise(23, 0.042, 3, true);
        let small = self.noise(37, 0.075, 2, false);
        let threshold = 0.40 + (1.0 - caves) * 0.25;
        let second = 0.55 + (1.0 - caves) * 0.20;
        let columns = if caves > 0. { WIDTH } else { 0 };
        for (x, &top) in self.surface.iter().enumerate().take(columns) {
            for y in usize::from(top) + 4..HEIGHT - 3 {
                // Координаты в GDScript имеют двойную точность вплоть до вызова шума.
                let fy = y as f64 * 1.55;
                if f64::from(large.at(x as f32, fy as f32)) > threshold
                    || f64::from(small.at((x as f64 * 1.3) as f32, (fy * 1.1) as f32)) > second
                {
                    self.tiles[y * WIDTH + x] = AIR;
                }
            }
        }
        for tunnel in 0..tunnels {
            let base = 92.0 + f64::from(tunnel) * 16.0 + f64::from(rng.range(-6., 6.));
            let freq = f64::from(rng.range(0.018, 0.032));
            let phase = f64::from(rng.range(0., 10.));
            for (x, &top) in self.surface.iter().enumerate() {
                let center = (base + wave(x as f64 * freq + phase) * 9.0) as usize;
                for y in center - 2..=center + 2 {
                    if y > usize::from(top) + 5 && y < HEIGHT - 4 {
                        self.tiles[y * WIDTH + x] = AIR;
                    }
                }
            }
        }
    }

    fn veins(&mut self, times: [f64; ORES.len()]) {
        // Лом лежит выше порога глубины.
        let layers = [
            (71, 0.13, 0.60, 0.03),
            (131, 0.11, 0.66, 0.35),
            (83, 0.15, 0.63, 0.06),
            (97, 0.16, 0.66, 0.22),
            (109, 0.14, 0.70, 0.45),
            (163, 0.15, 0.66, 0.55),
        ];
        let layers: [_; ORES.len()] = core::array::from_fn(|i| {
            let ((_, ore), (salt, freq, base, depth)) = (ORES[i], layers[i]);
            let threshold = threshold(base, times[i] * self.biome.richness(ore), 0.07);
            (ore, self.noise(salt, freq, 2, false), threshold, depth)
        });
        for (x, &row) in self.surface.iter().enumerate() {
            let top = usize::from(row);
            for y in top + 2..HEIGHT - 3 {
                let t = &mut self.tiles[y * WIDTH + x];
                if !matches!(*t, STONE | DIRT | SAND) {
                    continue;
                }
                let depth = (y - top) as f64 / (HEIGHT - top) as f64;
                for (ore, noise, threshold, limit) in &layers {
                    let allowed = match *ore {
                        SCRAP_ORE => depth < *limit,
                        SULFUR_ORE => depth > *limit && *t == STONE,
                        _ => depth > *limit,
                    };
                    if allowed && f64::from(noise.at(x as f32, y as f32)) > *threshold {
                        *t = *ore;
                        break;
                    }
                }
            }
        }
    }

    fn liquids(&mut self, amount: f64) {
        let sea = if self.biome == Biome::Hell {
            LAVA
        } else {
            WATER
        };
        let lava = self.noise(149, 0.06, 2, false);
        let threshold = threshold(0.55, amount, 0.15);
        for (x, &row) in self.surface.iter().enumerate() {
            for y in SEA_LEVEL..usize::from(row) {
                self.tiles[y * WIDTH + x] = sea;
            }
            for y in 126..HEIGHT - 3 {
                let t = &mut self.tiles[y * WIDTH + x];
                if *t == AIR && f64::from(lava.at(x as f32, y as f32)) > threshold {
                    *t = LAVA;
                }
            }
        }
    }

    fn plants(&mut self, rng: &mut Rng, trees: f64) {
        use Biome::*;
        if matches!(self.biome, Meadow | City) {
            // На ровной площадке деревьев нет, но броски по-прежнему сдвигают ГСЧ перед мхом.
            let chance = 0.10 * trees;
            let mut last = -6;
            for x in 2..WIDTH - 2 {
                let top = usize::from(self.surface[x]);
                if x.abs_diff(WIDTH / 2) <= 18
                    || self.tiles[top * WIDTH + x] != GRASS
                    || x as i32 - last < 6
                    || f64::from(rng.randf()) >= chance
                {
                    continue;
                }
                last = x as i32;
                if self.tiles[(top - 1) * WIDTH + x] != AIR {
                    continue;
                }
                let radius = rng.int(1, 2) as usize;
                if (x - radius..=x + radius).all(|c| {
                    (1..WIDTH - 1).contains(&c) && self.surface[c].abs_diff(self.surface[x]) <= 1
                }) {
                    rng.int(5, 8);
                    self.tree_spots.push(x as u16);
                }
            }
        }
        let chance = if self.biome == Forest { 0.09 } else { 0.045 };
        for x in 2..WIDTH - 2 {
            let top = usize::from(self.surface[x]);
            let i = top * WIDTH + x;
            if self.tiles[i] == GRASS
                && self.tiles[i - WIDTH] == AIR
                && f64::from(rng.randf()) < chance
                && !matches!(self.biome, Snow | Hell | Bones)
            {
                self.tiles[i - WIDTH] = MOSS;
            }
        }
    }
}

// Приводим положительный угол к [-π/2, π/2] и считаем синус до члена x^21 без системной libm.
pub(crate) fn wave(angle: f64) -> f64 {
    use crate::math::PI_TAIL as TAIL;
    use core::f64::consts::{FRAC_PI_2, PI, TAU};
    // Без хвоста синус π выходит ровно нулём.
    let rest = angle % TAU;
    // У тона звука сотни оборотов, и хвост набегает за каждый.
    let mut x = rest - (angle - rest) / TAU * 2. * TAIL;
    if x > PI {
        x = x - TAU - 2. * TAIL;
    }
    if x > FRAC_PI_2 {
        x = PI - x + TAIL;
    }
    if x < -FRAC_PI_2 {
        x = -PI - x - TAIL;
    }
    // Мелкие члены ряда складываем первыми, тогда ошибка округления не копится.
    let square = x * x;
    let mut sum = 0.;
    for n in (1..=10).rev() {
        sum = (1. + sum) * -square / f64::from((2 * n) * (2 * n + 1));
    }
    x + x * sum
}
