//! Странные существа Мурры (scripts/entities/strange_folk.gd, docs/strange_folk.md). Пыхтуны Пых и Пух живут
//! под землёй: изредка вылезают поодаль от котика, смотрят на него, пыхтят и ныряют обратно. С ними бывает
//! надувашка, Мак или Роза: лежит сдутая, пока пыхтуны не надуют её своим воздухом. А у каждого гнезда сидит
//! сторож и греет кладку.
//!
//! У каждого экрана они свои, как козы и белки: ничего в мире не меняют, и друзьям о них ничего не известно.
//! Смотрителя, колесо воды и струи ставит съёмка, сами они не приходят, и здесь их нет.

mod air;
mod paint;

use crate::{
    body::{cell_of, Walker, TILE},
    campaign::Chapter,
    catalog::Tile,
    cells::WATER_FULL,
    math::{move_toward, sin, Vec2},
    terrain::WIDTH,
    world::GameWorld,
    worldgen::{Cell, PlantKind},
};
use air::Air;
use alloc::vec::Vec;

/// Впервые приходят не раньше стольких секунд, потом — раз в столько. Негде встать — попробуют скорее.
const FIRST: [f64; 2] = [80.0, 160.0];
const EVERY: [f64; 2] = [170.0, 340.0];
const RETRY: f64 = 20.0;
/// Столько секунд смотрят на котика. Подойдёт ближе — прячутся.
const STAY: [f64; 2] = [9.0, 16.0];
const SHY: f64 = 60.0;
/// Вылезают не ближе и не дальше стольких столбцов от него.
const NEAR: i32 = 8;
const FAR: i32 = 13;
/// Как часто пыхтунов двое и как часто с ними надувашка.
const BOTH: f64 = 0.6;
const WITH_BLOAT: f64 = 0.3;
/// Второй пыхтун дальше от котика, а надувашка — ближе, на столько точек.
const BEHIND: f64 = 22.0;
const AHEAD: f64 = 20.0;
/// Через столько секунд пыхтун набрал воздуха и столько секунд дует.
const BREATH: f64 = 1.4;
const BLOWS: f64 = 1.6;
/// Гнёзда дальше этого от котика не стерегут: их и не видно. Сторож сидит сбоку, чтобы не заслонить кладку.
const NEST_VIEW: f64 = 560.0;
const NEST_SIDE: f64 = 28.0;

/// За столько секунд вылезают из земли.
const RISE: f64 = 0.75;
const GRAVITY: f64 = 520.0;
const MAX_FALL: f64 = 280.0;
const PUFFER_SIZE: Vec2 = Vec2 { x: 10.0, y: 8.0 };
const BLOAT_SIZE: Vec2 = Vec2 { x: 10.0, y: 10.0 };
/// Поверхность воды ищут не выше стольких клеток.
const DEEP: i32 = 48;

/// Кто это.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Kind {
    /// Гладкий пыхтун с усиком-шлангом.
    Pyh,
    /// Пыхтун с гребнем.
    Puh,
    /// Красная надувашка с колпаком.
    Mak,
    /// Розовая надувашка-купол.
    Roza,
}

impl Kind {
    fn is_bloat(self) -> bool {
        matches!(self, Self::Mak | Self::Roza)
    }
}

/// Одно существо.
#[derive(Clone, Debug)]
pub struct Being {
    pub kind: Kind,
    /// Растение, у которого сидит сторож. `None` — пришёл посмотреть на котика.
    nest: Option<usize>,
    /// Ступни: низ по центру.
    pub at: Vec2,
    velocity: Vec2,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    facing: i32,
    /// На что смотрит. `None` — на котика.
    look: Option<Vec2>,
    /// 0 — под землёй, 1 — вылез целиком. И вылезает ли.
    out: f64,
    shows: bool,
    /// Надувашка: 0 — сдута, 1 — надута. К чему идёт и как быстро.
    air: f64,
    air_to: f64,
    air_rate: f64,
    /// Пыхтун дует ещё столько секунд, туда, и новое облачко вылетит через столько.
    blows: f64,
    blows_at: Vec2,
    next_puff: f64,
    /// Надувашка на воде: 0 — стоит, 1 — лежит.
    lies: f64,
    /// Дрожит, пока её надувают: от 1 до 0.
    shiver: f64,
    age: f64,
    /// Гость смотрит ещё столько секунд. Насмотрелся или испугался — уходит.
    left: f64,
    leaves: bool,
    is_gone: bool,
    on_ground: bool,
    is_wet: bool,
}

impl Being {
    /// Пока под землёй и вылезать не собирается.
    fn new(kind: Kind, at: Vec2) -> Self {
        Self {
            kind,
            nest: None,
            at,
            velocity: Vec2::default(),
            facing: 1,
            look: None,
            out: 0.0,
            shows: false,
            air: 1.0,
            air_to: 1.0,
            air_rate: 0.6,
            blows: 0.0,
            blows_at: Vec2::default(),
            next_puff: 0.0,
            lies: 0.0,
            shiver: 0.0,
            age: 0.0,
            left: 0.0,
            leaves: false,
            is_gone: false,
            on_ground: false,
            is_wet: false,
        }
    }

    /// Существо в числах: по ним его сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 18] {
        let one = |is: bool| f64::from(u8::from(is));
        [
            f64::from(self.kind as u8),
            self.at.x(),
            self.at.y(),
            self.velocity.y(),
            self.facing.into(),
            self.out,
            one(self.shows),
            self.air,
            self.air_to,
            self.air_rate,
            self.blows,
            self.lies,
            self.shiver,
            self.age,
            self.left,
            one(self.leaves),
            one(self.on_ground),
            one(self.is_wet),
        ]
    }

    /// Шаг существа, когда котик этого экрана в `hero`.
    fn live(&mut self, world: &GameWorld, hero: Option<Vec2>, dt: f64, air: &mut Air) {
        self.age += dt;
        self.shiver = (self.shiver - dt * 1.6).max(0.0);
        if let Some(aim) = self.look.or(hero) {
            if (aim.x() - self.at.x()).abs() > 3.0 {
                self.facing = if aim.x > self.at.x { 1 } else { -1 };
            }
        }
        if self.kind.is_bloat() {
            self.swell(dt);
        }
        let was = self.out;
        self.out = move_toward(was, if self.shows { 1.0 } else { 0.0 }, dt / RISE);
        let crumb = |age: f64| (age * 12.0) as i64;
        if !self.kind.is_bloat() && self.out != was && crumb(self.age) != crumb(self.age - dt) {
            air.dust(self.at, 1);
        }
        if self.out < 1.0 {
            self.velocity = Vec2::default();
        } else if self.kind.is_bloat() {
            self.float(world, dt, air);
        } else {
            self.fall(1.0, dt);
            self.slide(world, PUFFER_SIZE, dt);
            self.blow(dt, air);
        }
    }

    fn swell(&mut self, dt: f64) {
        let was = self.air;
        self.air = move_toward(was, self.air_to, self.air_rate * dt);
        if self.air != was {
            self.shiver = 1.0;
        }
    }

    /// Надутая не тонет: всплывает, ложится и качается на воде. А по земле не катится.
    fn float(&mut self, world: &GameWorld, dt: f64, air: &mut Air) {
        let depth = depth(world, self.at.offset(0.0, -5.0)).filter(|&depth| depth > -1.0);
        let was_wet = core::mem::replace(&mut self.is_wet, depth.is_some());
        if self.is_wet && !was_wet && self.velocity.y() > 120.0 {
            air.splash(self.at.offset(0.0, -4.0));
        }
        let floats = depth.filter(|_| self.air > 0.3);
        if let Some(depth) = floats {
            let lift = (-(depth - 3.0) * 9.0).clamp(-110.0, 70.0) + sin(self.age * 2.6) * 5.0;
            self.velocity.y = move_toward(self.velocity.y(), lift, 520.0 * dt) as f32;
        } else {
            self.fall(if self.is_wet { 0.35 } else { 1.0 }, dt);
        }
        let lies = if floats.is_some() { 1.0 } else { 0.0 };
        self.lies = move_toward(self.lies, lies, dt * 2.2);
        self.slide(world, BLOAT_SIZE, dt);
    }

    fn fall(&mut self, weight: f64, dt: f64) {
        let speed = self.velocity.y() + GRAVITY * weight * dt;
        self.velocity.y = speed.min(MAX_FALL) as f32;
    }

    fn slide(&mut self, world: &GameWorld, size: Vec2, dt: f64) {
        let half = size.y() * 0.5;
        let (from, motion) = (self.at.offset(0.0, -half), self.velocity * dt);
        let moved = world.space().move_body(Walker::Thing, from, motion, size);
        self.at = moved.position.offset(0.0, half);
        self.on_ground = moved.on_ground;
        if moved.hit_y {
            self.velocity.y = 0.0;
        }
    }

    /// Набрал ли пыхтун воздуха на этом шаге.
    fn takes_breath(&self, dt: f64) -> bool {
        let is_time = self.age > BREATH && self.age - dt <= BREATH;
        is_time && self.out >= 1.0 && self.blows <= 0.0 && !self.leaves && !self.kind.is_bloat()
    }

    /// Пыхтун дует: изо рта одно за другим летят облачка.
    fn blow(&mut self, dt: f64, air: &mut Air) {
        if self.blows <= 0.0 {
            return;
        }
        self.blows -= dt;
        self.next_puff -= dt;
        if self.next_puff <= 0.0 {
            self.next_puff = 0.11;
            let mouth = Vec2::new(11.0 * f64::from(self.facing), -14.0) * paint::PUFFER_ZOOM;
            air.puff(self.at + mouth, self.blows_at);
        }
    }

    /// Пора прятаться: пыхтун ныряет, а надувашка сперва сдувается.
    fn leave(&mut self, air: &mut Air) {
        self.leaves = true;
        if self.kind.is_bloat() {
            (self.air_to, self.air_rate) = (0.0, 1.4);
        } else {
            air.dust(self.at, 6);
        }
    }
}

/// Все, кто сейчас рядом с котиком, и воздух вокруг них.
#[derive(Clone, Debug)]
pub struct Strange {
    pub beings: Vec<Being>,
    air: Air,
    /// Через сколько секунд придут посмотреть.
    wait: f64,
}

impl Strange {
    /// Пока никого. Кто и когда придёт, решает случай `seed`.
    pub fn new(seed: i64) -> Self {
        let mut air = Air::new(seed);
        let wait = air.rng.span(FIRST);
        Self {
            beings: Vec::new(),
            air,
            wait,
        }
    }

    /// Гости уже идут. В игре их ждут, а проверкам и съёмке некогда.
    pub fn hurry(&mut self) {
        self.wait = 0.0;
    }

    /// Состояние случая и сколько секунд ещё ждать гостей: по ним сверяют с игрой.
    pub fn luck(&self) -> (i64, f64) {
        (self.air.rng.state(), self.wait)
    }

    /// Прошло столько секунд. `hero` — где котик этого экрана, `None` — его не видно.
    pub fn step(&mut self, world: &GameWorld, hero: Option<Vec2>, dt: f64) {
        self.invite(world, hero, dt);
        self.guard(world, hero);
        for i in 0..self.beings.len() {
            self.beings[i].live(world, hero, dt, &mut self.air);
            if self.beings[i].nest.is_none() {
                self.watch(i, hero, dt);
            }
        }
        self.beings.retain(|being| !being.is_gone);
        self.air.step(world, dt);
    }

    /// Днём неподалёку от котика изредка вылезают посмотреть, что он делает (`_tick_watchers`). В шестой главе кампании
    /// он ищет, кто стучит, и мордочку из-под земли принял бы за ответ: там их нет.
    fn invite(&mut self, world: &GameWorld, hero: Option<Vec2>, dt: f64) {
        let mission = world.mission.as_ref();
        let is_search = mission.is_some_and(|mission| mission.chapter == Chapter::Mine);
        let is_welcome = world.hero.is_outside() && !world.clock.is_night() && !is_search;
        let Some(hero) = hero.filter(|_| is_welcome) else {
            return;
        };
        if self.beings.iter().any(|being| being.nest.is_none()) {
            return;
        }
        self.wait -= dt;
        if self.wait > 0.0 {
            return;
        }
        let rng = &mut self.air.rng;
        self.wait = rng.span(EVERY);
        let first = if rng.chance(0.5) { 1 } else { -1 };
        let (x, y) = cell_of(hero);
        for side in [first, -first] {
            let x = x + side * self.air.rng.int(NEAR, FAR);
            if let Some(feet) = footing(world, x, y) {
                return self.send(feet, side.into());
            }
        }
        self.wait = RETRY;
    }

    /// Один пыхтун или оба, а с ними, бывает, и надувашка (`_send_watchers`).
    fn send(&mut self, feet: Vec2, side: f64) {
        let rng = &mut self.air.rng;
        let stay = rng.span(STAY);
        let mut kinds = [Kind::Pyh, Kind::Puh];
        if rng.chance(0.5) {
            kinds.reverse();
        }
        let count = if rng.chance(BOTH) { 2 } else { 1 };
        let brings = rng.chance(WITH_BLOAT);
        for (i, kind) in kinds.into_iter().take(count).enumerate() {
            let i = i as f64;
            let puffer = Being {
                shows: true,
                left: stay + i * 0.4,
                ..Being::new(kind, feet.offset(i * BEHIND * side, 0.0))
            };
            self.air.dust(puffer.at, 6);
            self.beings.push(puffer);
        }
        if brings {
            let kind = [Kind::Mak, Kind::Roza][self.air.rng.int(0, 1) as usize];
            self.beings.push(Being {
                out: 1.0,
                shows: true,
                air: 0.0,
                air_to: 0.0,
                left: stay + 1.2,
                ..Being::new(kind, feet.offset(-AHEAD * side, 0.0))
            });
        }
    }

    /// Гость смотрит на котика, пока не насмотрится или пока тот не подойдёт (`_live_ambient`).
    fn watch(&mut self, i: usize, hero: Option<Vec2>, dt: f64) {
        if self.beings[i].takes_breath(dt) {
            self.inflate(i, hero);
        }
        let being = &mut self.beings[i];
        being.left -= dt;
        let is_scared = hero.is_some_and(|hero| hero.distance_to(being.at) < SHY);
        if !being.leaves && (is_scared || being.left <= 0.0) {
            being.leave(&mut self.air);
        }
        if being.leaves && (being.air <= 0.0 || !being.kind.is_bloat()) {
            being.shows = false;
            being.is_gone = being.out <= 0.0;
        }
    }

    /// Пыхтун дует на надувашку рядом, и она растёт. А нет её — просто пыхтит на котика.
    fn inflate(&mut self, i: usize, hero: Option<Vec2>) {
        let Being { at, facing, .. } = self.beings[i];
        let mut aim = hero.unwrap_or(at.offset(40.0 * f64::from(facing), -10.0));
        let bloats = self.beings.iter_mut();
        for bloat in bloats.filter(|being| being.kind.is_bloat() && !being.leaves) {
            (bloat.air_to, bloat.air_rate) = (1.0, 0.55);
            aim = bloat.at.offset(0.0, -8.0);
        }
        let puffer = &mut self.beings[i];
        (puffer.blows, puffer.blows_at) = (BLOWS, aim);
    }

    /// У каждого гнезда неподалёку от котика сидит сторож и смотрит на кладку (`tick_sitters`). Котик подошёл или
    /// пришла ночь — сторож под землёй.
    fn guard(&mut self, world: &GameWorld, hero: Option<Vec2>) {
        let nests = world.plants.iter().enumerate();
        let nests = nests.filter(|(_, plant)| plant.kind == PlantKind::Nest && plant.alive);
        let near = nests.filter_map(|(number, plant)| {
            let gap = plant.root.distance_to(hero?);
            (gap <= NEST_VIEW).then_some((number, plant.root, gap))
        });
        let near: Vec<_> = near.collect();
        self.beings.retain(|being| {
            let is_near = |nest| near.iter().any(|&(number, ..)| number == nest);
            being.nest.is_none_or(is_near)
        });
        for (number, nest, gap) in near {
            let mut beings = self.beings.iter();
            let guard = beings.position(|being| being.nest == Some(number));
            let guard = guard.or_else(|| {
                let side = nest_side(world, nest, number)?;
                let kind = [Kind::Pyh, Kind::Puh][number % 2];
                self.beings.push(Being {
                    nest: Some(number),
                    look: Some(nest.offset(0.0, -6.0)),
                    facing: -side,
                    ..Being::new(kind, nest.offset(NEST_SIDE * f64::from(side), 0.0))
                });
                Some(self.beings.len() - 1)
            });
            let Some(guard) = guard else {
                continue;
            };
            let guard = &mut self.beings[guard];
            let shows = gap >= SHY && !world.clock.is_night();
            if core::mem::replace(&mut guard.shows, shows) != shows {
                self.air.dust(guard.at, 5);
            }
        }
    }
}

/// Можно ли встать на эту клетку: она твёрдая, а в двух над ней пусто.
fn is_firm(world: &GameWorld, x: i32, y: i32) -> bool {
    let space = world.space();
    let is_open = |up: i32| space.tile(x, y - up) == Tile::AIR;
    let is_built = world.building_at(Cell { x, y: y - 1 }).is_some();
    space.def(x, y).solid && is_open(1) && is_open(2) && !is_built
}

/// Ступни на земле в столбце `x` возле ряда `near`.
fn footing(world: &GameWorld, x: i32, near: i32) -> Option<Vec2> {
    if !(2..WIDTH as i32 - 2).contains(&x) {
        return None;
    }
    let space = world.space();
    let y = (near - 5..near + 7).find(|&y| space.def(x, y).solid)?;
    let feet = Vec2::new(f64::from(x) * TILE + 8.0, f64::from(y) * TILE);
    is_firm(world, x, y).then_some(feet)
}

/// С какой стороны от гнезда сядет сторож: 1 — справа, −1 — слева. Два столбца там должны быть вровень с
/// гнездом. Чётные гнёзда сторожат справа. `None` — сесть негде.
fn nest_side(world: &GameWorld, nest: Vec2, number: usize) -> Option<i32> {
    let (x, y) = cell_of(nest);
    let first = if number % 2 == 0 { 1 } else { -1 };
    let mut sides = [first, -first].into_iter();
    sides.find(|side| (1..=2).all(|step| is_firm(world, x + side * step, y)))
}

/// На сколько точек это место ниже поверхности воды. `None` — оно не в воде.
fn depth(world: &GameWorld, at: Vec2) -> Option<f64> {
    let space = world.space();
    let (x, y) = cell_of(at);
    let is_water = |y: i32| space.tile(x, y) == Tile::WATER;
    if !is_water(y) {
        return None;
    }
    let mut top = y;
    while is_water(top - 1) && y - top < DEEP {
        top -= 1;
    }
    let level = match world.cells.water_at(x, top) {
        0 => WATER_FULL,
        level => level,
    };
    let share = f64::from(level) / f64::from(WATER_FULL);
    Some(at.y() - (f64::from(top + 1) * TILE - share * TILE))
}
