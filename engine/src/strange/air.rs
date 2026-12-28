//! Воздух вокруг странных существ: облачка изо рта пыхтуна, пыль из его норы и брызги от надувашки.

use crate::{
    canvas::{Canvas, Rect},
    catalog::{Rgba, Tile},
    math::{round, Vec2},
    rng::Rng,
    world::GameWorld,
};
use alloc::vec::Vec;

const PUFF: Rgba = Rgba::opaque(0xFFFFFF);
const DUST: Rgba = Rgba::opaque(0xE6CF9A);
const DROP: Rgba = Rgba::opaque(0xDFF4FF);
/// Сколько капель в брызгах и как быстро их тянет вниз.
const DROPS: usize = 16;
const GRAVITY: f64 = 520.0;
/// Первые секунды капля летит и сквозь воду, из которой вылетела.
const FREE: f64 = 0.12;

#[derive(Clone, Debug)]
struct Puff {
    at: Vec2,
    velocity: Vec2,
    color: Rgba,
    age: f64,
    /// Живёт столько секунд.
    life: f64,
}

impl Puff {
    /// Капля падает и гаснет в воде или о землю, а облачко растёт и тает на месте.
    fn is_drop(&self) -> bool {
        self.color == DROP
    }

    /// `false` — растаяло.
    fn step(&mut self, world: &GameWorld, dt: f64) -> bool {
        self.age += dt;
        if self.is_drop() {
            self.velocity = self.velocity.offset(0.0, GRAVITY * dt);
        }
        self.at = self.at + self.velocity * dt;
        if self.is_drop() {
            let is_free = self.age <= FREE || world.space().tile_at(self.at) == Tile::AIR;
            return is_free && self.age < self.life;
        }
        self.velocity = self.velocity * (1.0 - 1.8 * dt).max(0.0);
        self.age < self.life
    }

    fn draw(&self, canvas: &mut Canvas) {
        let share = self.age / self.life;
        let (half, alpha) = match self.is_drop() {
            true if share < 0.8 => (2, 0.9),
            true => (2, (1.0 - share) * 4.5),
            false => (round(1.0 + 3.0 * share), (1.0 - share) * 0.85),
        };
        let (at, half) = (self.at.rounded(), half as f32);
        let rect = Rect::new(at.x - half, at.y - half, half * 2.0, half * 2.0);
        canvas.rect(rect, self.color.alpha(alpha));
    }
}

/// Всё, что летает, и случай, один на всех существ этого экрана.
#[derive(Clone, Debug)]
pub(super) struct Air {
    pub rng: Rng,
    puffs: Vec<Puff>,
}

impl Air {
    pub fn new(seed: i64) -> Self {
        Self {
            rng: Rng::new(seed),
            puffs: Vec::new(),
        }
    }

    pub fn step(&mut self, world: &GameWorld, dt: f64) {
        self.puffs.retain_mut(|puff| puff.step(world, dt));
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        self.puffs.iter().for_each(|puff| puff.draw(canvas));
    }

    fn add(&mut self, color: Rgba, at: Vec2, velocity: Vec2, [from, to]: [f32; 2]) {
        self.puffs.push(Puff {
            at,
            velocity,
            color,
            age: 0.0,
            life: self.rng.between(from, to),
        });
    }

    /// Облачко изо рта в сторону этой точки.
    pub fn puff(&mut self, mouth: Vec2, aim: Vec2) {
        let way = (aim - mouth).normalized();
        let way = way.rotated(self.rng.between(-0.22, 0.22));
        let velocity = way * self.rng.between(70.0, 110.0);
        self.add(PUFF, mouth, velocity, [0.55, 0.9]);
    }

    /// Пыль: кто-то вылезает из земли или ныряет в неё.
    pub fn dust(&mut self, feet: Vec2, count: usize) {
        for _ in 0..count {
            let at = feet.offset(self.rng.between(-8.0, 8.0), -1.0);
            let aside = self.rng.between(-26.0, 26.0);
            let velocity = Vec2::new(aside, self.rng.between(-46.0, -14.0));
            self.add(DUST, at, velocity, [0.35, 0.7]);
        }
    }

    /// Надувашка упала в воду.
    pub fn splash(&mut self, at: Vec2) {
        for _ in 0..DROPS {
            let at = at.offset(self.rng.between(-7.0, 7.0), 0.0);
            let aside = self.rng.between(-70.0, 70.0);
            let velocity = Vec2::new(aside, self.rng.between(-190.0, -80.0));
            self.add(DROP, at, velocity, [0.5, 0.9]);
        }
    }
}
