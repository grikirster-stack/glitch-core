//! Что увидит экран (`WorldFX.capture_atom_ground`, `Blast._rock_sample`): старая кромка земли и воды, по
//! которой пробежит фронт волны, и блоки, которые полетят из воронки. Правила сюда не смотрят.

use super::{
    atom::{Move, Plan},
    site::mix,
};
use crate::{
    body::{center, TILE},
    catalog::Tile,
    cells::{VISIBLE, WATER_FULL},
    math::{ceil, floor, sqrt, Vec2},
    terrain::{HEIGHT, WIDTH},
    view::open_sides,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// За столько секунд фронт волны добегает до края круга.
pub const WAVE: f64 = 1.18;
const START: f64 = 0.055;
/// С каждой стороны кромку берём самое большее в стольких столбцах.
const TRACKS: i32 = 18;
/// Настолько выше бомбы ищем потолок: под ним гриб не растёт.
const ROOF: i32 = 36;
/// Больше стольких блоков не летит, остальные уже лежат на месте.
const FLYING: usize = 80;

/// Точка старой кромки земли или воды.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shore {
    pub cell: Cell,
    pub at: Vec2,
    /// Через сколько секунд сюда дойдёт фронт.
    pub arrives: f64,
    pub is_wet: bool,
    /// Взрыв сменил здесь блок.
    pub is_changed: bool,
    /// Случай этой клетки, от нуля до единицы.
    pub seed: f64,
}

/// Блок, который летит в завал или на вал.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Flung {
    pub from: Cell,
    pub to: Cell,
    pub tile: Tile,
    /// Какие стороны у него открыты: с ними выбирают картинку.
    pub sides: u8,
    /// Когда его сорвёт.
    pub arrives: f64,
    pub seed: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Scenery {
    pub cell: Cell,
    /// Докуда достала волна: в стороны и вверх с вниз.
    pub radius: i32,
    pub depth: i32,
    pub shores: Vec<Shore>,
    /// По одной кромке на столбец: та, до которой фронт дойдёт раньше.
    pub profile: Vec<Option<Shore>>,
    pub flung: Vec<Flung>,
    /// Над бомбой открытое небо.
    pub is_open: bool,
}

impl Scenery {
    /// Во сколько раз круг волны сплющен.
    pub fn aspect(&self) -> f64 {
        f64::from(self.depth) / f64::from(self.radius)
    }
}

/// Когда фронт дойдёт до точки, если от середины до неё столько. У сплющенного круга высота растянута.
pub fn arrival(way: Vec2, radius: f64, aspect: f64) -> f64 {
    let way = Vec2::new(way.x(), way.y() / aspect);
    START + (WAVE - START) * (way.length() / radius).clamp(0., 1.)
}

/// Столько записей, взятых равномерно по всему списку.
fn spread(list: &[Move], count: usize) -> impl Iterator<Item = Move> + '_ {
    let count = count.min(list.len());
    (0..count).map(move |i| list[i * list.len() / count])
}

impl Plan<'_> {
    /// Снимок до того, как план лёг в мир. `rim` — блоки, которые чаша уже бросила на вал, `pond` —
    /// клетки поднятого пруда: воды в мире сейчас нет, а брызги от неё будут.
    pub fn scenery(&self, rim: &[Move], pond: impl Iterator<Item = Cell> + Clone) -> Scenery {
        let (middle, across) = (self.oval.middle, self.oval.across);
        let step = ceil(f64::from(across) / f64::from(TRACKS)).max(1);
        let mut shores = Vec::new();
        let mut profile = Vec::new();
        for x in (middle.x - across..=middle.x + across).step_by(step as usize) {
            if !(1..WIDTH as i32 - 1).contains(&x) {
                continue;
            }
            let pond = pond.clone().filter(|cell| cell.x == x);
            let (rock, water) = self.shore(x, pond.map(|cell| cell.y).min());
            let dry = rock.map(|cell| self.sample(cell, false));
            let wet = water.map(|cell| self.sample(cell, true));
            shores.extend(dry.into_iter().chain(wet));
            profile.push(match (dry, wet) {
                (Some(dry), Some(wet)) if dry.arrives >= wet.arrives => Some(wet),
                _ => dry.or(wet),
            });
        }
        let cells = &self.site.world.cells;
        let mut roof = (middle.y - ROOF).max(0) + 1..middle.y;
        Scenery {
            cell: middle,
            radius: across,
            depth: self.oval.down,
            shores,
            profile,
            flung: self.flung(rim),
            is_open: !roof.any(|y| cells.solid(cells.tile(middle.x, y))),
        }
    }

    /// Ближайший к бомбе верх породы в столбце и верх воды. Под потолком кромки нет.
    fn shore(&self, x: i32, pond: Option<i32>) -> (Option<Cell>, Option<Cell>) {
        let cells = &self.site.world.cells;
        let middle = self.oval.middle;
        let share = f64::from(x - middle.x) / f64::from(self.oval.across);
        let tall = floor(f64::from(self.oval.down) * sqrt((1. - share * share).max(0.)));
        let far = |y: i32| (y - middle.y).abs();
        let (mut rock, mut water) = (None, pond);
        for y in (middle.y - tall).max(1)..=(middle.y + tall).min(HEIGHT as i32 - 2) {
            if cells.solid(cells.tile(x, y - 1)) {
                continue;
            }
            let above = cells.water_at(x, y - 1);
            if water.is_none() && above == 0 && cells.water_at(x, y) >= VISIBLE {
                water = Some(y);
            }
            let is_nearer = rock.is_none_or(|rock| far(y) < far(rock));
            if is_nearer && above < VISIBLE && cells.solid(cells.tile(x, y)) {
                rock = Some(y);
            }
        }
        let cell = |y| Cell { x, y };
        (rock.map(cell), water.map(cell))
    }

    fn sample(&self, cell: Cell, is_wet: bool) -> Shore {
        let mut at = center((cell.x, cell.y));
        if is_wet {
            let level = self.site.world.cells.water_at(cell.x, cell.y);
            at = at.offset(0., TILE * (0.5 - f64::from(level) / f64::from(WATER_FULL)));
        }
        let middle = self.oval.middle;
        let way = Vec2::new((cell.x - middle.x).into(), (cell.y - middle.y).into());
        Shore {
            cell,
            at,
            arrives: arrival(way, self.oval.across.into(), self.aspect()),
            is_wet,
            is_changed: !is_wet && self.is_touched(cell),
            seed: f64::from(mix(cell) % 100) * 0.01,
        }
    }

    fn aspect(&self) -> f64 {
        f64::from(self.oval.down) / f64::from(self.oval.across)
    }

    /// Летит только то, что вылетело из пустой теперь клетки и легло на твёрдое. Половина блоков — вал,
    /// половина — пролом.
    fn flung(&self, rim: &[Move]) -> Vec<Flung> {
        let lies = |rock: &&Move| self.is_solid(rock.to);
        let left = |rock: &&Move| self.is_touched(rock.from) && self.tile(rock.from) == Tile::AIR;
        let torn: Vec<Move> = self
            .moves
            .iter()
            .filter(left)
            .filter(lies)
            .copied()
            .collect();
        let rim: Vec<Move> = rim.iter().filter(lies).copied().collect();
        let from_rim = FLYING
            .saturating_sub(torn.len())
            .max(FLYING / 2)
            .min(rim.len());
        let flying = spread(&rim, from_rim).chain(spread(&torn, FLYING - from_rim));
        let place = |Cell { x, y }: Cell| center((x, y));
        let origin = place(self.oval.middle);
        let radius = f64::from(self.oval.across) * TILE;
        let flung = |Move { from, to, tile }: Move| Flung {
            from,
            to,
            tile,
            sides: open_sides(&self.site.world.cells, tile.0, from.x, from.y),
            arrives: arrival(place(from) - origin, radius, self.aspect()),
            seed: f64::from(mix(from) % 113) / 113.,
        };
        flying.map(flung).collect()
    }
}
