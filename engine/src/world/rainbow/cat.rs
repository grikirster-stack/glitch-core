//! Радужный кот — страж, который полторы минуты летает по ночи и касанием рассеивает теней
//! (scripts/entities/rainbow_cat.gd). Летит напрямик, а у стены ищет дорогу по клеткам. За ним
//! тянется радужный след, и след светит.

use super::{GameWorld, RainbowEvent, STEP};
use crate::{
    body::{cell_of, center, Walker},
    catalog::balance::{
        CAT_QUIET, CAT_SPEED, CAT_TIME, CAT_TRAIL_LIFE, CAT_TRAIL_LIGHT, CAT_TRAIL_POINTS,
        CAT_TRAIL_STEP,
    },
    light::{Light, LightId},
    math::{sin, Vec2},
    night::Shadow,
    sound::Sound,
    state::State,
    world::{inside, Phantom},
    worldgen::Cell,
};
use alloc::{collections::VecDeque, vec::Vec};

const SIZE: Vec2 = Vec2 { x: 12.0, y: 12.0 };
/// На таком расстоянии кот рассеивает тень, а с роем — и всю его стаю рядом.
const TOUCH: f64 = 14.0;
const PACK_TOUCH: f64 = 24.0;
/// Ближе стольких пикселей — уже дома, а клетка дороги пройдена ещё раньше.
const ARRIVE: f64 = 10.0;
const NEXT: f64 = 8.0;
/// Впереди смотрит на столько пикселей: нет ли стены.
const AHEAD: f64 = 12.0;
/// Дорогу ищет заново раз в столько секунд и дальше стольких клеток не запоминает.
const STUCK: f64 = 0.35;
const LONGEST: usize = 48;
const ACCEL: f64 = 1400.0;
/// Покачивается на столько пикселей в секунду.
const SWAY: f64 = 12.0;
const MEOW: f64 = 2.4;
/// Радиус света у точки следа.
const GLOW: f64 = 24.0;

/// Точка следа.
#[derive(Debug, State)]
pub struct Dot {
    pub at: Vec2,
    /// Сколько секунд ей уже.
    pub age: f64,
    light: LightId,
}

#[derive(Debug, State)]
pub struct RainbowCat {
    pub position: Vec2,
    pub velocity: Vec2,
    /// Ядро, из которого он вылетел.
    home: Vec2,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Летит домой и на теней больше не смотрит.
    pub returns: bool,
    /// Часы рисунка, они же возраст.
    pub age: f64,
    /// Сколько секунд подряд теней нет.
    quiet: f64,
    /// Тень, за которой гонится.
    prey: Option<i64>,
    route: Vec<Cell>,
    next: usize,
    stuck: f64,
    /// На прошлом шаге упёрся в стену.
    blocked: bool,
    /// С какой стороны обойдёт стену, если дороги нет.
    flank: f64,
    meow: f64,
    drip: f64,
    pub trail: VecDeque<Dot>,
}

impl RainbowCat {
    pub(super) fn new(at: Vec2) -> Self {
        Self {
            position: at,
            velocity: Vec2::default(),
            home: at,
            facing: 1,
            returns: false,
            age: 0.0,
            quiet: 0.0,
            prey: None,
            route: Vec::new(),
            next: 0,
            stuck: 0.0,
            blocked: false,
            flank: 1.0,
            meow: 0.0,
            drip: 0.0,
            trail: VecDeque::new(),
        }
    }

    /// Кот в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> [f64; 8] {
        [
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.facing.into(),
            u8::from(self.returns).into(),
            self.quiet,
            self.trail.len() as f64,
        ]
    }

    /// `false` — кот долетел до ядра.
    fn step(&mut self, world: &mut GameWorld, shades: &mut [Phantom]) -> bool {
        self.age += STEP;
        self.meow -= STEP;
        if self.meow <= 0.0 {
            self.meow = MEOW;
            world.hear_from(self.position, Sound::CatMeow, -10.0, 1.05);
        }
        self.drop_dot(world);
        if self.returns {
            self.fly(world, self.home);
            return self.position.distance_to(self.home) > ARRIVE;
        }
        if self.age >= CAT_TIME {
            self.go_home();
            return true;
        }
        let Some(prey) = self.choose(shades) else {
            self.quiet += STEP;
            if self.quiet >= CAT_QUIET {
                self.go_home();
            } else {
                self.fly(world, self.home);
            }
            return true;
        };
        self.quiet = 0.0;
        let at = shades[prey].position;
        if self.position.distance_to(at) < TOUCH {
            self.dispel(world, shades, prey);
        } else {
            self.fly(world, at);
        }
        true
    }

    fn go_home(&mut self) {
        self.returns = true;
        self.prey = None;
        self.route.clear();
        self.next = 0;
    }

    /// Гонится за той же тенью, пока она жива, потом — за ближайшей.
    fn choose(&mut self, shades: &[Phantom]) -> Option<usize> {
        let alive = || shades.iter().enumerate().filter(|(_, shade)| shade.alive);
        let known = self.prey;
        let same = alive().find(|(_, shade)| Some(shade.number) == known);
        let gap = |shade: &Phantom| {
            let Vec2 { x, y } = self.position - shade.position;
            x * x + y * y
        };
        let nearest = || alive().min_by(|(_, a), (_, b)| gap(a).total_cmp(&gap(b)));
        let (i, shade) = same.or_else(nearest)?;
        self.prey = Some(shade.number);
        Some(i)
    }

    /// Рой рассыпается весь, кто рядом.
    fn dispel(&mut self, world: &mut GameWorld, shades: &mut [Phantom], prey: usize) {
        const ALL: f64 = 9999.0;
        let (kind, pack) = (shades[prey].kind, shades[prey].pack);
        world.hurt_phantom(&mut shades[prey], ALL, self.position, false);
        if kind == Shadow::Swarm && pack != 0 {
            for shade in shades.iter_mut().filter(|shade| shade.alive) {
                let near = self.position.distance_to(shade.position) <= PACK_TOUCH;
                if shade.pack == pack && near {
                    world.hurt_phantom(shade, ALL, self.position, false);
                }
            }
        }
        self.prey = None;
    }

    fn fly(&mut self, world: &mut GameWorld, goal: Vec2) {
        if world.space().blocked(Walker::Phantom, self.position, SIZE) {
            // Стена выросла прямо в коте.
            if let Some(cell) = world.free_near(self.position) {
                self.position = center((cell.x, cell.y));
                self.velocity = Vec2::default();
                self.route.clear();
                self.next = 0;
            }
        }
        let mut way = self.steer(world, goal);
        if way.x * way.x + way.y * way.y < 0.0001 {
            way = Vec2::new(1.0, 0.0);
        }
        let mut want = way * CAT_SPEED;
        want.y = (want.y() + sin(self.age * 7.0) * SWAY) as f32;
        self.velocity = self.velocity.move_toward(want, ACCEL * STEP);
        let motion = self.velocity * STEP;
        let space = world.space();
        let moved = space.move_body(Walker::Phantom, self.position, motion, SIZE);
        self.position = moved.position;
        self.blocked = moved.hit_x || moved.hit_y;
        if moved.hit_x {
            self.velocity.x = 0.0;
        }
        if moved.hit_y {
            self.velocity.y = 0.0;
        }
        if self.velocity.x() < -8.0 {
            self.facing = -1;
        } else if self.velocity.x() > 8.0 {
            self.facing = 1;
        }
    }

    /// Напрямик, пока впереди свободно, иначе дорогой по клеткам, а без неё — боком вдоль стены.
    fn steer(&mut self, world: &mut GameWorld, goal: Vec2) -> Vec2 {
        let to = goal - self.position;
        let straight = to.normalized();
        if to.length() < ARRIVE {
            self.route.clear();
            return if to.length() > 0.5 {
                straight
            } else {
                Vec2::default()
            };
        }
        let (x, y) = cell_of(self.position + straight * AHEAD);
        let free = inside(x.into(), y.into()).is_some() && !world.space().def(x, y).solid;
        if free && !self.blocked && self.route.is_empty() {
            self.stuck = 0.0;
            return straight;
        }
        self.stuck += STEP;
        if self.stuck > STUCK || self.next >= self.route.len() {
            self.route = world.air_route(self.position, goal);
            self.next = 0;
            self.stuck = 0.0;
        }
        let middle = |cell: &Cell| center((cell.x, cell.y));
        if let Some(cell) = self.route.get(self.next) {
            if self.position.distance_to(middle(cell)) >= NEXT {
                return (middle(cell) - self.position).normalized();
            }
            self.next += 1;
            let after = self.route.get(self.next);
            return after.map_or(straight, |cell| (middle(cell) - self.position).normalized());
        }
        let aside = Vec2 { x: -to.y, y: to.x }.normalized() * self.flank;
        self.flank = -self.flank;
        (aside + straight * 0.35).normalized()
    }

    fn drop_dot(&mut self, world: &mut GameWorld) {
        self.drip -= STEP;
        if self.drip > 0.0 {
            return;
        }
        self.drip = CAT_TRAIL_STEP;
        let light = world.lights.add(Light {
            x: self.position.x,
            y: self.position.y,
            radius: GLOW,
            power: CAT_TRAIL_LIGHT,
        });
        self.trail.push_back(Dot {
            at: self.position,
            age: 0.0,
            light,
        });
        if self.trail.len() > CAT_TRAIL_POINTS as usize {
            self.trail
                .pop_front()
                .into_iter()
                .for_each(|dot| world.lights.remove(dot.light));
        }
    }
}

impl GameWorld {
    /// Ход радужного кота. Долетевший садится в ядро и пьёт свет заново.
    pub(in super::super) fn move_cat(&mut self) {
        let Some(mut cat) = self.rainbow.cat.take() else {
            return;
        };
        let mut shades = core::mem::take(&mut self.phantoms);
        // Поёт семёрка: теней кот не трогает, а летит к ядру и слушает.
        let is_hushed = self.song_at().is_some();
        let prey = if is_hushed { &mut [] } else { &mut shades[..] };
        let flies = cat.step(self, prey);
        self.phantoms = shades;
        if flies {
            self.rainbow.cat = Some(cat);
            return;
        }
        for dot in cat.trail {
            self.lights.remove(dot.light);
        }
        self.rainbow.charge = 0.0;
        self.rainbow.events.push(RainbowEvent::CatHome);
    }

    /// След кота гаснет.
    pub(in super::super) fn fade_trail(&mut self) {
        let Some(cat) = &mut self.rainbow.cat else {
            return;
        };
        for dot in &mut cat.trail {
            dot.age += STEP;
        }
        // Точки ложатся по очереди, поэтому и гаснут с начала.
        while cat
            .trail
            .front()
            .is_some_and(|dot| dot.age >= CAT_TRAIL_LIFE)
        {
            let dot = cat.trail.pop_front();
            dot.into_iter()
                .for_each(|dot| self.lights.remove(dot.light));
        }
    }

    /// Ближайшая клетка, где нет стены.
    fn free_near(&self, at: Vec2) -> Option<Cell> {
        let (x, y) = cell_of(at);
        let free =
            |x: i32, y: i32| inside(x.into(), y.into()).filter(|&cell| !self.paths.is_solid(cell));
        free(x, y).or_else(|| {
            (1..6).find_map(|r: i32| {
                let ring = (-r..=r).flat_map(|dy| (-r..=r).map(move |dx| (dx, dy)));
                let mut ring = ring.filter(|(dx, dy)| dx.abs().max(dy.abs()) == r);
                ring.find_map(|(dx, dy)| free(x + dx, y + dy))
            })
        })
    }

    /// Дорога по воздуху: клетки после начальной.
    fn air_route(&mut self, from: Vec2, to: Vec2) -> Vec<Cell> {
        let ends = self.free_near(from).zip(self.free_near(to));
        let route = ends.map(|(from, to)| self.paths.find(from, to));
        let route = route.unwrap_or_default().into_iter();
        route.take(LONGEST).skip(1).collect()
    }
}
