//! Салют: ракета уходит вверх и рассыпается шаром искр. Движение, рисунок и порядок случайных
//! чисел — из scripts/ui/firework_fx.gd, поэтому по одному сиду у всех один и тот же салют.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{cos, round, sin, Vec2},
    rng::Rng,
    sound::{Cue, Sound},
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

/// Больше в небе не помещается, лишние вытесняют старые.
const SPARKS_MAX: usize = 420;
const ROCKETS_MAX: usize = 12;
/// Скорость ракеты, секунды до хлопка и доля скорости, которую за секунду съедает воздух.
const ROCKET_SPEED: f64 = 170.0;
const ROCKET_FUSE: f64 = 0.85;
const ROCKET_DRAG: f64 = 0.6;
/// Искр в шаре и их скорость.
const BURST: usize = 56;
const BURST_SPEED: f64 = 105.0;
const GRAVITY: f64 = 70.0;
const DRAG: f64 = 2.2;

/// Пары цветов салюта, основной и второй.
const PALETTES: [[Rgba; 2]; 6] = [
    [Rgba::opaque(0xFF5A6E), Rgba::opaque(0xFFD34D)],
    [Rgba::opaque(0x5AD8FF), Rgba::WHITE],
    [Rgba::opaque(0xB48CFF), Rgba::opaque(0xFF8AD8)],
    [Rgba::opaque(0x7CFF7A), Rgba::opaque(0xFFE680)],
    [Rgba::opaque(0xFFA13D), Rgba::opaque(0xFF5A6E)],
    [Rgba::WHITE, Rgba::opaque(0x7FD4FF)],
];
const TRAIL: Rgba = Rgba::opaque(0xFFE27A);
const FLAME_CORE: Rgba = Rgba::opaque(0xFFFBE8);
const FLAME: Rgba = Rgba::opaque(0xFFB23D);
/// Искры следа остывают до оранжевого, потом до красного.
const COOL_MID: Rgba = Rgba::opaque(0xFF7A2E);
const COOL_END: Rgba = Rgba::opaque(0xB8322A);

struct Rocket {
    at: Vec2,
    velocity: Vec2,
    age: f64,
    seed: i64,
}

struct Spark {
    at: Vec2,
    velocity: Vec2,
    age: f64,
    life: f64,
    color: Rgba,
    size: f64,
    /// Искра следа остывает, искра салюта держит свой цвет.
    cools: bool,
}

/// Всё, что летит и гаснет в небе.
pub struct Fireworks {
    rockets: Vec<Rocket>,
    sparks: Vec<Spark>,
    /// Случай для следа ракет, у каждого экрана свой.
    rng: Rng,
}

fn round_point(Vec2 { x, y }: Vec2) -> Vec2 {
    Vec2::new(round(x.into()).into(), round(y.into()).into())
}

/// Квадрат вокруг точки.
fn square(at: Vec2, side: f64) -> Rect {
    let corner = at - Vec2::new(side, side) * 0.5;
    Rect::new(corner.x, corner.y, side as f32, side as f32)
}

impl Fireworks {
    pub fn new(seed: i64) -> Self {
        Self {
            rockets: Vec::new(),
            sparks: Vec::new(),
            rng: Rng::new(seed),
        }
    }

    /// Случайный вид для следующего салюта.
    pub fn look(&mut self) -> i64 {
        self.rng.pick(256) as i64
    }

    /// В небе пусто.
    pub fn is_over(&self) -> bool {
        self.rockets.is_empty() && self.sparks.is_empty()
    }

    /// Ракета из точки `at`. Сид выбирает цвета и узор.
    pub fn launch(&mut self, at: Vec2, seed: i64) {
        if self.rockets.len() >= ROCKETS_MAX {
            self.rockets.remove(0);
        }
        let drift = Rng::new(seed).between(-40.0, 40.0);
        self.rockets.push(Rocket {
            at: at.offset(0.0, -6.0),
            velocity: Vec2::new(drift, -ROCKET_SPEED),
            age: 0.0,
            seed,
        });
    }

    /// Хлопок: шар или кольцо искр, внутри второе поменьше, а в середине вспышка.
    pub fn burst(&mut self, at: Vec2, seed: i64) {
        let mut rng = Rng::new(seed);
        let colors = PALETTES[rng.pick(PALETTES.len())];
        let ring = rng.chance(0.4);
        let turn = |i: usize, count: usize| TAU * i as f64 / count as f64;
        for i in 0..BURST {
            let angle = turn(i, BURST) + rng.between(-0.08, 0.08);
            let share = if ring { 1.0 } else { rng.between(0.35, 1.0) };
            let velocity = Vec2::new(cos(angle), sin(angle)) * (BURST_SPEED * share);
            let life = rng.between(1.0, 1.7);
            let color = colors[usize::from(i % 3 == 0)];
            self.spark(at, velocity, life, color, 2.0, false);
        }
        let inner = BURST / 3;
        for i in 0..inner {
            let angle = turn(i, inner) + 0.2;
            let velocity = Vec2::new(cos(angle), sin(angle)) * BURST_SPEED * 0.45;
            let life = rng.between(0.8, 1.2);
            self.spark(at, velocity, life, colors[1], 1.0, false);
        }
        let flash = Rgba::rgb(1.0, 1.0, 0.9);
        self.spark(at, Vec2::default(), 0.16, flash, 8.0, false);
    }

    /// След: пламя у сопла и искры веером назад. `ahead` — куда летят.
    pub fn trail(&mut self, at: Vec2, ahead: Vec2) {
        let still = ahead.distance_to(Vec2::default()) <= 1.0;
        let back = if still {
            Vec2::new(0.0, 1.0)
        } else {
            ahead.normalized() * -1.0
        };
        let side = Vec2 {
            x: -back.y,
            y: back.x,
        };
        let sway = side * self.rng.between(-12.0, 12.0);
        self.spark(
            at + back * 2.0,
            back * 90.0 + sway,
            0.09,
            FLAME_CORE,
            3.0,
            false,
        );
        let sway = side * self.rng.between(-25.0, 25.0);
        self.spark(
            at + back * 4.0,
            back * 120.0 + sway,
            0.14,
            FLAME,
            2.0,
            false,
        );
        let speed = back * self.rng.between(70.0, 150.0);
        let sway = side * self.rng.between(-45.0, 45.0);
        let life = self.rng.between(0.35, 0.7);
        let size = if self.rng.chance(0.4) { 2.0 } else { 1.0 };
        self.spark(at, speed + sway, life, TRAIL, size, true);
    }

    /// Ракета за спиной вспыхнула: сразу целый пучок следа.
    pub fn puff(&mut self, at: Vec2, ahead: Vec2) {
        for _ in 0..10 {
            self.trail(at, ahead);
        }
    }

    fn spark(&mut self, at: Vec2, velocity: Vec2, life: f64, color: Rgba, size: f64, cools: bool) {
        if self.sparks.len() >= SPARKS_MAX {
            self.sparks.remove(0);
        }
        self.sparks.push(Spark {
            at,
            velocity,
            age: 0.0,
            life,
            color,
            size,
            cools,
        });
    }

    /// Прошло `delta` секунд. Возвращает хлопки ракет, которые рассыпались.
    pub fn step(&mut self, delta: f64) -> Vec<Cue> {
        let mut pops = Vec::new();
        for i in (0..self.rockets.len()).rev() {
            let rocket = &mut self.rockets[i];
            rocket.age += delta;
            rocket.velocity = rocket.velocity * (1.0 - ROCKET_DRAG * delta);
            rocket.at = rocket.at + rocket.velocity * delta;
            let (at, seed, done) = (rocket.at, rocket.seed, rocket.age >= ROCKET_FUSE);
            if self.rng.chance(0.8) {
                let velocity = Vec2::new(self.rng.between(-20.0, 20.0), 50.0);
                self.spark(at.offset(0.0, 3.0), velocity, 0.35, TRAIL, 1.0, true);
            }
            if done {
                self.burst(at, seed);
                self.rockets.remove(i);
                pops.push(Cue {
                    sound: Sound::FireworkPop,
                    at: Some(at),
                    volume: -4.0,
                    pitch: (0.9 + 0.2 * (seed % 5) as f64 / 4.0).into(),
                });
            }
        }
        let keep = (1.0 - DRAG * delta).max(0.0);
        self.sparks.retain_mut(|spark| {
            spark.age += delta;
            spark.velocity = (spark.velocity * keep).offset(0.0, GRAVITY * delta);
            spark.at = spark.at + spark.velocity * delta;
            spark.age < spark.life
        });
        pops
    }

    /// Салют светится сам, ночь его не гасит.
    pub fn draw(&self, canvas: &mut Canvas) {
        for rocket in &self.rockets {
            let Vec2 { x, y } = round_point(rocket.at);
            let mut part = |top: f32, tall: f32, color| {
                canvas.rect(Rect::new(x - 1.0, y + top, 2.0, tall), color);
            };
            part(-3.0, 5.0, Rgba::opaque(0xE8503A));
            part(-4.0, 1.0, Rgba::opaque(0xFFE680));
            part(2.0, 2.0, FLAME_CORE);
        }
        self.sparks.iter().for_each(|spark| spark.draw(canvas));
    }
}

impl Spark {
    fn draw(&self, canvas: &mut Canvas) {
        // Ноль — родилась, единица — погасла.
        let part = self.age / self.life;
        // Под конец искра мельчает и мерцает.
        let size = if part > 0.6 && self.size > 1.0 {
            self.size - 1.0
        } else {
            self.size
        };
        if part > 0.7 && (self.age * 24.0 + self.at.x()) as i64 % 3 == 0 {
            return;
        }
        let color = self.color_at(part);
        let at = round_point(self.at);
        if self.velocity.distance_to(Vec2::default()) > 40.0 {
            let back = self.velocity.normalized() * -1.0 * size.max(1.5);
            let tail = color.alpha(0.55 * (1.0 - part));
            canvas.rect(square(at + round_point(back), size), tail);
        }
        if size >= 6.0 {
            canvas.rect(square(at, size * 2.0), color.alpha(0.35 * (1.0 - part)));
        }
        let fade = if part < 0.7 { 1.0 } else { (1.0 - part) / 0.3 };
        canvas.rect(square(at, size), color.alpha(fade));
    }

    fn color_at(&self, part: f64) -> Rgba {
        if self.cools && part < 0.5 {
            self.color.lerp(COOL_MID, part * 2.0)
        } else if self.cools {
            COOL_MID.lerp(COOL_END, (part - 0.5) * 2.0)
        } else if part < 0.12 {
            Rgba::WHITE.lerp(self.color, part / 0.12)
        } else {
            self.color
        }
    }
}
