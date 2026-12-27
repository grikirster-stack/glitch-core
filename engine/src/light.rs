//! Свет мира: светящиеся клетки, вентиляция, терминалы и машины. Раздел «СВЕТ»
//! из scripts/autoload/world.gd. Им пользуются тени, черви и задания, ореолы
//! и темноту на экране рисует клиент.

use crate::catalog::{Catalog, Tile};
use crate::state::State;
use crate::terrain::{HEIGHT, WIDTH};
use crate::worldgen::Cell;
use alloc::vec::Vec;

/// Сторона клетки и чанка в пикселях. В чанке 8 × 8 клеток.
const TILE: i32 = 16;
const CHUNK: f64 = 128.;
const ACROSS: i32 = WIDTH.div_ceil(8) as i32;
const DOWN: i32 = HEIGHT.div_ceil(8) as i32;
/// Клетка светится, если она ярче.
const DIMMEST: f64 = 0.05;
pub(crate) const RADIUS: f64 = 46.;
pub(crate) const RADIUS_PER_POWER: f64 = 60.;
/// Радиус и сила света у вентиляции и терминала.
const VENT: (f64, f64) = (26., 0.35);
const TERMINAL: (f64, f64) = (40., 0.4);

/// Источник света, положение и радиус в пикселях мира.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Light {
    pub x: f32,
    pub y: f32,
    pub radius: f64,
    pub power: f64,
}

/// Ручка источника, по ней машина гасит свой свет.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct LightId {
    number: u32,
    /// None — источник дальнобойный.
    chunk: Option<usize>,
}

#[derive(Clone, Copy, PartialEq, State)]
enum Owner {
    Cell { index: usize, tile: u8 },
    Fixed,
    Machine(u32),
}

#[derive(State)]
struct Source {
    light: Light,
    owner: Owner,
}

impl Source {
    /// Квадрат расстояния до середины клетки.
    fn gap(&self, x: i32, y: i32) -> f64 {
        let dx = f64::from(center(x)) - f64::from(self.light.x);
        let dy = f64::from(center(y)) - f64::from(self.light.y);
        dx * dx + dy * dy
    }

    /// Сила света в игре лежит в f32, от этого зависит последний бит суммы.
    fn power(&self) -> f64 {
        f64::from(self.light.power as f32)
    }

    fn touches(&self, [left, top, right, bottom]: [f64; 4]) -> bool {
        let (x, y) = (f64::from(self.light.x), f64::from(self.light.y));
        let dx = (left - x).max(x - right).max(0.);
        let dy = (top - y).max(y - bottom).max(0.);
        dx * dx + dy * dy <= self.light.radius * self.light.radius
    }
}

#[derive(State)]
pub struct Lights {
    /// Сила света клеток по номеру IDs.T.
    glow: [f32; 256],
    /// Порядок в чанке — порядок появления: от него зависит последний бит суммы.
    chunks: Vec<Vec<Source>>,
    /// Прожекторы и маяки. В чанках они заставили бы каждый запрос смотреть
    /// на два чанка в сторону вместо одного.
    far: Vec<Source>,
    widest: f64,
    last: u32,
}

impl Lights {
    /// Свет готового мира: клетки по рядам, потом вентиляция и терминалы.
    pub fn new(
        catalog: &Catalog,
        tiles: &[u8],
        vents: &[Cell],
        terminals: impl IntoIterator<Item = Cell>,
    ) -> Self {
        let mut lights = Self {
            glow: core::array::from_fn(|id| catalog.tile(Tile(id as u8)).light as f32),
            chunks: Vec::new(),
            far: Vec::new(),
            widest: 0.,
            last: 0,
        };
        lights
            .chunks
            .resize_with((ACROSS * DOWN) as usize, Vec::new);
        for (index, &tile) in tiles.iter().enumerate() {
            if catalog.tile(Tile(tile)).light > DIMMEST {
                lights.light_cell(index, tile);
            }
        }
        for (cells, (radius, power)) in [
            (vents.to_vec(), VENT),
            (terminals.into_iter().collect(), TERMINAL),
        ] {
            for Cell { x, y } in cells {
                lights.register(Light::in_cell(x, y, radius, power), Owner::Fixed);
            }
        }
        lights
    }

    /// Клетка сменилась. Источник остаётся на месте, если яркость прежняя.
    pub fn set_tile(&mut self, x: i32, y: i32, tile: u8) {
        if !(0..WIDTH as i32).contains(&x) || !(0..HEIGHT as i32).contains(&y) {
            return;
        }
        let index = y as usize * WIDTH + x as usize;
        let chunk = &mut self.chunks[chunk_of(x, y)];
        let here =
            |source: &Source| matches!(source.owner, Owner::Cell { index: i, .. } if i == index);
        let place = chunk.iter().position(here);
        let power = f64::from(self.glow[usize::from(tile)]);
        if place.map_or(0., |i| chunk[i].light.power) == power {
            if let Some(i) = place {
                chunk[i].owner = Owner::Cell { index, tile };
            }
            return;
        }
        if let Some(i) = place {
            chunk.remove(i);
        }
        if power > DIMMEST {
            self.light_cell(index, tile);
        }
    }

    /// Свет машины или луча.
    pub fn add(&mut self, light: Light) -> LightId {
        self.last += 1;
        let number = self.last;
        let owner = Owner::Machine(number);
        let chunk = if light.radius > CHUNK {
            self.far.push(Source { light, owner });
            None
        } else {
            Some(self.register(light, owner))
        };
        LightId { number, chunk }
    }

    /// Погасить. Ручка прошлого мира ничего не делает.
    pub fn remove(&mut self, id: LightId) {
        let list = match id.chunk {
            Some(chunk) => &mut self.chunks[chunk],
            None => &mut self.far,
        };
        list.retain(|source| source.owner != Owner::Machine(id.number));
    }

    /// Сколько света в клетке: сумма источников, до которых она ближе их радиуса.
    pub fn at(&self, x: i32, y: i32) -> f64 {
        let lit = |source: &&Source| {
            let radius = source.light.radius;
            source.gap(x, y) < f64::from((radius * radius) as f32)
        };
        let sources = self.around(x, y).chain(&self.far).filter(lit);
        sources.fold(0., |sum, source| sum + source.power())
    }

    /// Сколько из [`Lights::at`] дают клетки вида tile. Огненный червь не боится
    /// света своей лавы.
    pub fn from_tile(&self, x: i32, y: i32, tile: u8) -> f64 {
        // Квадрат радиуса здесь в f64, а не в f32, как в at. Для клетки ровно
        // на границе ответы разные: гель за четыре клетки виден только здесь.
        let lit = |source: &&Source| {
            let radius = source.light.radius;
            matches!(source.owner, Owner::Cell { tile: t, .. } if t == tile)
                && source.gap(x, y) < radius * radius
        };
        let sources = self.around(x, y).filter(lit);
        sources.fold(0., |sum, source| sum + source.power())
    }

    /// Источники, чей круг касается рамки: левый, верхний, правый и нижний край в пикселях.
    pub fn near(&self, frame: [f64; 4]) -> impl Iterator<Item = &Light> {
        let [left, top, right, bottom] = frame;
        let first = |edge: f64| (((edge - self.widest) / CHUNK) as i32).max(0);
        let last = |edge: f64, count: i32| (((edge + self.widest) / CHUNK) as i32).min(count - 1);
        let columns = first(left)..=last(right, ACROSS);
        (first(top)..=last(bottom, DOWN))
            .flat_map(move |row| columns.clone().map(move |column| row * ACROSS + column))
            .flat_map(|chunk| &self.chunks[chunk as usize])
            .chain(&self.far)
            .filter(move |source| left < right && top < bottom && source.touches(frame))
            .map(|source| &source.light)
    }

    /// Сколько источников в мире. Тени по этому числу замечают, что свет сменился.
    pub fn count(&self) -> usize {
        self.far.len() + self.chunks.iter().map(Vec::len).sum::<usize>()
    }

    /// Источники чанков, из которых свет достаёт до клетки.
    fn around(&self, x: i32, y: i32) -> impl Iterator<Item = &Source> {
        // Округление вверх без libm.
        let reach = self.widest / CHUNK;
        let reach = (reach as i32 + i32::from(f64::from(reach as i32) < reach)).max(1);
        let (cx, cy) = (x >> 3, y >> 3);
        let columns = (cx - reach).max(0)..(cx + reach + 1).min(ACROSS);
        ((cy - reach).max(0)..(cy + reach + 1).min(DOWN))
            .flat_map(move |row| columns.clone().map(move |column| row * ACROSS + column))
            .flat_map(|chunk| &self.chunks[chunk as usize])
    }

    fn light_cell(&mut self, index: usize, tile: u8) {
        let power = f64::from(self.glow[usize::from(tile)]);
        let (x, y) = ((index % WIDTH) as i32, (index / WIDTH) as i32);
        let radius = RADIUS + power * RADIUS_PER_POWER;
        self.register(
            Light::in_cell(x, y, radius, power),
            Owner::Cell { index, tile },
        );
    }

    fn register(&mut self, light: Light, owner: Owner) -> usize {
        let cell = |place: f32, size: usize| (place as i32 / TILE).clamp(0, size as i32 - 1);
        let chunk = chunk_of(cell(light.x, WIDTH), cell(light.y, HEIGHT));
        self.chunks[chunk].push(Source { light, owner });
        self.widest = self.widest.max(light.radius);
        chunk
    }
}

impl Light {
    /// Источник в середине клетки.
    pub fn in_cell(x: i32, y: i32, radius: f64, power: f64) -> Self {
        Self {
            x: center(x),
            y: center(y),
            radius,
            power,
        }
    }
}

fn center(cell: i32) -> f32 {
    (cell * TILE + TILE / 2) as f32
}

fn chunk_of(x: i32, y: i32) -> usize {
    ((y >> 3) * ACROSS + (x >> 3)) as usize
}
