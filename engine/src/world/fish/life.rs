//! Живность в воде (scripts/entities/water_life.gd): рыбки плавают и удирают от котика, рачки ходят по
//! дну боком. Озёра заселены по сиду мира, а в своём пруду рыбок видно столько, сколько их в запасе.
//! Над водой, у которой не стоит удочка, висит табличка запаса: «8/12».

use super::{flood, GameWorld, Water, SPREAD, STEP};
use crate::{
    body::{cell_of, center, TILE},
    cells::WATER_FULL,
    math::{floor, sin, Vec2},
    rng::Rng,
    state::State,
    worldgen::{Area, Cell, World},
};
use alloc::{vec, vec::Vec};
use core::{f64::consts::TAU, iter::repeat_n, mem::take};

/// Столько живёт в озере. В луже двора — одна рыбка (`HomeYard.POND_CRITTERS`).
const FISH: usize = 3;
const CRABS: usize = 2;
const PUDDLE_FISH: usize = 1;
/// В своём пруду показываем не больше.
const SHOWN: i32 = 5;
/// Живность и таблички сверяем с запасом раз в секунду.
const SYNC: f64 = 1.;
/// Пойманный снова в озере через столько секунд. Лужа двора каждые четыре смотрит, подросла ли в
/// ней рыба.
const RETURNS: f64 = 90.;
const LOOKS: f64 = 4.;
/// Ближе — E ловит. Лужа узкая, рыбка удирает к дальней стенке, и лапки достают и туда.
const REACH: f64 = 20.;
const PUDDLE_REACH: f64 = 30.;
/// От котика ближе этого рыбка удирает.
const SCARED: f64 = 40.;
/// Табличку видно не дальше стольких клеток от края воды, а по высоте — вдвое ближе.
const LABEL_NEAR: f64 = 12. * TILE;
/// На столько точек она выше середины верхнего ряда воды.
const LABEL_RISE: f64 = 30.;
/// Соль озёр (`World.LAKE_SALT`) и прудов.
const LAKES: i64 = 0x4c61_6b65;
const PONDS: i64 = 0x506f_6e64;

/// Рыбка или рачок.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Critter {
    pub is_crab: bool,
    pub at: Vec2,
    pub facing: i32,
    /// Озеро. `None` — свой пруд: оттуда лапками не ловят.
    pub lake: Option<usize>,
    speed: f64,
    /// Номер цвета рыбки.
    pub color: u8,
    /// Сколько секунд его ещё не видно.
    pub gone: f64,
    /// Сдвиг часов: все машут хвостами врозь.
    pub phase: f64,
    /// С какой скоростью он падает: воду из-под него вычерпали.
    falls: f64,
}

/// Табличка запаса над водой.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Label {
    /// Середина верхнего края плашки.
    pub at: Vec2,
    pub fish: i32,
    pub cap: i32,
    /// Половина ширины воды под ней, точек.
    half: f64,
}

/// Вся живность мира. В файл она не пишется.
#[derive(Debug, State)]
pub struct Critters {
    /// Сначала озёрные, за ними рыбки прудов.
    pub list: Vec<Critter>,
    pub labels: Vec<Label>,
    /// Часы рисунка.
    pub time: f64,
    sync: f64,
    lakes: Rng,
    ponds: Rng,
}

impl Critter {
    /// Новая живность: `at` — клетка, где она появится. Порядок бросков — как в игре.
    fn new(rng: &mut Rng, at: Vec2, is_crab: bool, lake: Option<usize>) -> Self {
        let facing = if rng.chance(0.5) { 1 } else { -1 };
        let (slow, fast) = match lake {
            _ if is_crab => (6., 10.),
            Some(_) => (14., 26.),
            None => (10., 20.),
        };
        Self {
            is_crab,
            at,
            facing,
            lake,
            speed: rng.between(slow, fast),
            color: rng.int(0, 3) as u8,
            gone: 0.,
            phase: f64::from(rng.randf()) * TAU,
            falls: 0.,
        }
    }

    /// Живность озера, вода которого лежит в `water`. В луже она в любой клетке, а в озере —
    /// подальше от берегов. `bottom` — где дно под столбцом.
    fn settle(
        rng: &mut Rng,
        water: Area,
        (number, is_puddle): (usize, bool),
        is_crab: bool,
        bottom: impl Fn(i32) -> i32,
    ) -> Self {
        let Area { x, y, w, h } = water;
        let column = if is_puddle {
            rng.int(0, w - 1)
        } else {
            rng.int(w / 4, w - w / 4)
        };
        let x = x + column;
        let mut at = center((x, y + h / 2));
        if is_crab {
            at = Vec2::new(at.x(), on_bottom(bottom(x)));
        }
        Self::new(rng, at, is_crab, Some(number))
    }

    /// Числа, по которым живность сверяют с игрой.
    pub fn numbers(&self) -> [f64; 11] {
        [
            u8::from(self.is_crab).into(),
            self.at.x(),
            self.at.y(),
            self.facing.into(),
            self.lake.map_or(-1., |lake| lake as f64),
            u8::from(self.lake.is_none()).into(),
            self.speed,
            self.color.into(),
            self.gone,
            self.phase,
            self.falls,
        ]
    }
}

impl Label {
    /// Числа, по которым табличку сверяют с игрой.
    pub fn numbers(&self) -> [f64; 5] {
        let [fish, cap] = [self.fish, self.cap].map(f64::from);
        [self.at.x(), self.at.y(), fish, cap, self.half]
    }
}

/// Лапки рачка на дне: `row` — первый ряд под водой.
fn on_bottom(row: i32) -> f64 {
    f64::from(row) * TILE - 1.
}

impl Critters {
    /// Живность озёр только что построенного мира.
    pub(in crate::world) fn new(land: &World) -> Self {
        let mut rng = Rng::new(land.seed ^ LAKES);
        let mut list = Vec::new();
        for (number, lake) in land.lakes.iter().enumerate() {
            let is_puddle = lake.fish.is_some();
            let (fish, crabs) = if is_puddle {
                (PUDDLE_FISH, 0)
            } else {
                (FISH, CRABS)
            };
            let kinds = repeat_n(false, fish).chain(repeat_n(true, crabs));
            let bottom = |x| lake.y + lake.depth_at(x);
            let who = (number, is_puddle);
            let settle = |is_crab| Critter::settle(&mut rng, lake.area(), who, is_crab, bottom);
            list.extend(kinds.map(settle));
        }
        Self {
            list,
            labels: Vec::new(),
            time: 0.,
            sync: 0.,
            lakes: rng,
            ponds: Rng::new(land.seed ^ LAKES ^ PONDS),
        }
    }

    /// Живность озера переплывает туда, куда взрыв перелил его воду (`WaterLife.follow`).
    pub(in crate::world) fn follow(&mut self, lake: usize, water: &[Cell]) {
        const SPREAD: usize = 8;
        let count = water.len();
        let at_home = |critter: &&mut Critter| critter.lake == Some(lake) && critter.gone <= 0.;
        for (k, critter) in self.list.iter_mut().filter(at_home).enumerate() {
            let Cell { x, y } = water[k * count / SPREAD % count];
            (critter.at, critter.falls) = (center((x, y)), 0.);
        }
    }

    /// Таблички, которые видно котику: вбок считаем от края воды, по высоте — от таблички.
    pub fn labels_near(&self, hero: Vec2) -> impl Iterator<Item = &Label> {
        self.labels.iter().filter(move |label| {
            let gap = label.at - hero;
            gap.x().abs() - label.half <= LABEL_NEAR && gap.y().abs() <= LABEL_NEAR * 0.5
        })
    }
}

/// Верхний ряд воды: левая клетка, правая и сам ряд.
fn surface(pool: &[Cell]) -> (i32, i32, i32) {
    let top = pool.iter().map(|cell| cell.y).min().unwrap_or(0);
    let row = pool.iter().filter(|cell| cell.y == top);
    let (mut left, mut right) = (i32::MAX, i32::MIN);
    for cell in row {
        (left, right) = (left.min(cell.x), right.max(cell.x));
    }
    (left, right, top)
}

impl GameWorld {
    /// Рыбки плывут, рачки ходят, раз в секунду их сверяют с запасом (`WaterLife._process`).
    pub(in crate::world) fn move_critters(&mut self) {
        self.critters.time += STEP;
        self.critters.sync -= STEP;
        if self.critters.sync <= 0. {
            self.critters.sync = SYNC;
            self.settle_waters();
            self.write_labels();
            self.stock_ponds();
        }
        let mut list = take(&mut self.critters.list);
        for critter in &mut list {
            self.move_critter(critter);
        }
        self.critters.list = list;
    }

    fn is_wet(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        self.is_water(Cell { x, y })
    }

    fn is_hard(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        self.cells.solid(self.cells.tile(x, y))
    }

    pub(in crate::world) fn is_puddle(&self, lake: usize) -> bool {
        let lake = self.land.lakes.get(lake);
        lake.is_some_and(|lake| lake.fish.is_some())
    }

    /// Дно под точкой: первый ряд без воды, считая от этого вниз.
    fn bottom(&self, x: i32, from: i32) -> i32 {
        const DEEPEST: i32 = 12;
        let mut rows = from..from + DEEPEST;
        rows.find(|&y| !self.is_water(Cell { x, y }))
            .unwrap_or(from + DEEPEST)
    }

    fn move_critter(&mut self, critter: &mut Critter) {
        if critter.gone > 0. {
            return self.bring_back(critter);
        }
        // Рыбка не живёт в камне: в озеро поставили блок.
        if self.is_hard(critter.at) {
            critter.gone = RETURNS;
            return;
        }
        let is_wet = self.is_wet(critter.at);
        if !is_wet && critter.lake.is_some_and(|lake| self.is_puddle(lake)) {
            critter.gone = LOOKS;
            return;
        }
        let clock = self.critters.time + critter.phase;
        if !is_wet {
            return self.drop_critter(critter, clock);
        }
        critter.falls = 0.;
        let at = critter.at;
        let ahead = f64::from(critter.facing);
        if critter.is_crab {
            let x = at.x() + ahead * critter.speed * STEP;
            let is_open = self.is_wet(Vec2::new(x + ahead * 4., at.y() - 4.));
            if !is_open || clock % 7. < STEP {
                critter.facing = -critter.facing;
            } else {
                let (column, row) = (cell_of(Vec2::new(x, 0.)).0, cell_of(at).1);
                critter.at = Vec2::new(x, on_bottom(self.bottom(column, row)));
            }
            return;
        }
        let (mut facing, mut speed) = (critter.facing, critter.speed);
        let hero = self.cat_beside(at);
        if hero.distance_to(at) < SCARED {
            facing = if at.x > hero.x { 1 } else { -1 };
            speed *= 2.2;
        }
        let ahead = f64::from(facing);
        let sway = sin(self.critters.time * 1.7 + critter.phase) * 6. * STEP;
        let next = at.offset(ahead * speed * STEP, sway);
        let is_open = self.is_wet(next.offset(ahead * 5., 0.)) && self.is_wet(next);
        if is_open {
            critter.at = next;
        }
        critter.facing = if is_open { facing } else { -facing };
    }

    /// Воды под ним нет: падает на землю, а рыбка на суше шлёпается.
    fn drop_critter(&self, critter: &mut Critter, clock: f64) {
        critter.falls += 600. * STEP;
        let feet = critter.at.offset(0., 3. + critter.falls * STEP);
        let y = if self.is_hard(feet) {
            let jumps = !critter.is_crab && clock % 1.3 < STEP;
            critter.falls = if jumps { -120. } else { 0. };
            f64::from(floor(feet.y() / TILE)) * TILE - 3.
        } else {
            critter.at.y() + critter.falls * STEP
        };
        critter.at = Vec2::new(critter.at.x(), y);
    }

    /// Пойманный возвращается в озеро. В луже двора — только когда рыба там подросла, а рыбку
    /// пруда вернёт сверка с запасом.
    fn bring_back(&mut self, critter: &mut Critter) {
        let Some(lake) = critter.lake else { return };
        critter.gone -= STEP;
        if critter.gone > 0. {
            return;
        }
        let is_puddle = self.is_puddle(lake);
        if is_puddle && !self.lake_water(lake).is_some_and(|water| water.bites()) {
            critter.gone = LOOKS;
            return;
        }
        let Some(water) = self.lake_place(lake) else {
            return;
        };
        let mut rng = Rng::resume(self.critters.lakes.state());
        let bottom = |x| self.bottom(x, water.y);
        let fresh = Critter::settle(&mut rng, water, (lake, is_puddle), critter.is_crab, bottom);
        critter.at = fresh.at;
        self.critters.lakes = rng;
    }

    /// Куда смотрят удочки: у их воды табличка своя.
    fn rod_waters(&self) -> impl Iterator<Item = (Cell, i32)> + '_ {
        let rods = (0..self.buildings.len()).filter_map(|i| Some((i, self.rod(i)?)));
        rods.filter(|(_, rod)| rod.water != (0, 0)).map(|(i, rod)| {
            let Cell { x, y } = self.buildings[i].cell;
            let cell = Cell {
                x: x + rod.water.0,
                y: y + rod.water.1,
            };
            (cell, rod.fish)
        })
    }

    fn write_labels(&mut self) {
        let rods: Vec<Cell> = self.rod_waters().map(|(cell, _)| cell).collect();
        let label = |water: &Water, middle: Vec2, wide: i32| Label {
            at: middle.offset(0., -LABEL_RISE),
            fish: water.count(),
            cap: water.cap,
            half: f64::from(wide) * TILE * 0.5,
        };
        let mut labels = Vec::new();
        for number in 0..self.land.lakes.len() {
            let mut waters = self.waters.list.iter();
            let water = waters.find(|water| water.lake == Some(number));
            let water = water.filter(|water| water.cap > 0);
            let place = self.lake_place(number);
            let (Some(water), Some(Area { x, y, w, .. })) = (water, place) else {
                continue;
            };
            if !rods.iter().any(|&rod| self.lake_at(rod, 0) == Some(number)) {
                labels.push(label(water, center((x + w / 2, y)), w));
            }
        }
        for water in &self.waters.list {
            let is_pond = water.lake.is_none() && water.count() > 0 && self.is_water(water.cell);
            if !is_pond {
                continue;
            }
            let pool = flood(&self.cells, water.cell);
            if pool.len() >= SPREAD || rods.iter().any(|rod| pool.contains(rod)) {
                continue;
            }
            let (left, right, top) = surface(&pool);
            let middle = (center((left, top)) + center((right, top))) * 0.5;
            labels.push(label(water, middle, right - left + 1));
        }
        self.critters.labels = labels;
    }

    /// Свои пруды с рыбой: клетки воды и сколько рыбок в них показать. «Море» — не пруд.
    fn ponds(&self) -> Vec<(Vec<Cell>, i32)> {
        let waters = self.waters.list.iter();
        let waters = waters.filter(|water| water.lake.is_none());
        let known = waters.map(|water| (water.cell, water.count()));
        let mut ponds: Vec<(Vec<Cell>, i32)> = Vec::new();
        for (cell, fish) in known.chain(self.rod_waters()) {
            let is_new = fish > 0
                && self.is_water(cell)
                && self.lake_at(cell, 0).is_none()
                && !ponds.iter().any(|(pool, _)| pool.contains(&cell));
            let pool = if is_new {
                flood(&self.cells, cell)
            } else {
                vec![]
            };
            if is_new && pool.len() < SPREAD {
                ponds.push((pool, fish.min(SHOWN)));
            }
        }
        ponds
    }

    /// Рыбок в прудах столько, сколько в запасе: лишние и оставшиеся без воды уходят, недостающие
    /// появляются в толще воды (`WaterLife._sync_ponds`).
    fn stock_ponds(&mut self) {
        let ponds = self.ponds();
        let mut have = vec![0; ponds.len()];
        for i in (0..self.critters.list.len()).rev() {
            let critter = self.critters.list[i];
            if critter.lake.is_some() {
                continue;
            }
            let (x, y) = cell_of(critter.at);
            let home = ponds
                .iter()
                .position(|(pool, _)| pool.contains(&Cell { x, y }));
            match home.filter(|&pond| critter.gone <= 0. && have[pond] < ponds[pond].1) {
                Some(pond) => have[pond] += 1,
                None => drop(self.critters.list.remove(i)),
            }
        }
        for ((pool, shown), have) in ponds.iter().zip(have) {
            let is_deep = |&&Cell { x, y }: &&Cell| {
                self.cells.water_at(x, y) >= WATER_FULL && self.is_water(Cell { x, y: y - 1 })
            };
            // В мелком пруду нет ни одной глубокой клетки, и годится любая.
            let deep: Vec<Cell> = pool.iter().filter(is_deep).copied().collect();
            let places = if deep.is_empty() { pool } else { &deep };
            for _ in have..*shown {
                let rng = &mut self.critters.ponds;
                let Cell { x, y } = places[rng.int(0, places.len() as i32 - 1) as usize];
                let critter = Critter::new(rng, center((x, y)), false, None);
                self.critters.list.push(critter);
            }
        }
    }

    /// Ближайшая озёрная живность, до которой достают лапки.
    pub(in crate::world) fn critter_near(&self) -> Option<usize> {
        let hero = self.hero.position;
        let near = |(i, critter): (usize, &Critter)| {
            let lake = critter.lake.filter(|_| critter.gone <= 0.)?;
            let reach = if self.is_puddle(lake) {
                PUDDLE_REACH
            } else {
                REACH
            };
            let away = critter.at.distance_to(hero);
            (away < reach).then_some((away, i))
        };
        let near = self.critters.list.iter().enumerate().filter_map(near);
        near.min_by(|(a, _), (b, _)| a.total_cmp(b)).map(|(_, i)| i)
    }

    /// Поймали: снова в озере он не скоро.
    pub(super) fn hide_critter(&mut self, i: usize) {
        self.critters.list[i].gone = RETURNS;
    }
}
