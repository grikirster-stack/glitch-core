//! Хоровод звёзд над двором (docs/adr/0039-answer-me.md, глава 6). Та, что стучит, мигает своим ритмом, а с которыми
//! подружились, горят ровно, и от одной к другой тянется красная нитка: семь звёзд — картинка сказки. Стоят они на
//! пустом месте неба, между солнцем и луной, и дали их закрывают, как и остальные звёзды.

use super::Phase;
use crate::{
    afar::{tales::tale, ROUND},
    catalog::Rgba,
    echo::tone,
    math::floor,
    world::{GameWorld, StarPhase},
};
use alloc::vec::Vec;

/// Точка кадра, её цвет и какой долей он ложится на небо.
pub(super) type Dot = (i32, i32, Rgba, f32);

/// Середина картинки в долях кадра и сколько точек в её шаге, если кадр высотой в одну точку.
const PLACE: (f32, f32) = (0.45, 0.21);
const PITCH: f32 = 2.6 / 360.;
/// Пока у звезды нет имени, нет и своего цвета.
const NAMELESS: Rgba = Rgba::rgb(1., 0.93, 0.72);
pub(super) const THREAD: Rgba = Rgba::opaque(0xE8504A);
/// Насколько видно звезду между вспышками: пока стучит, когда ответила и когда с ней дружат.
const DIM: f32 = 0.3;
const BRIGHT: f32 = 0.85;
/// Радиус ореола и длина лучей: у спокойной звезды и на сколько больше у той, что мигает.
const HALO: (f32, f32) = (5., 11.);
const RAYS: (f32, f32) = (2., 6.);

pub(super) struct Sketch {
    pub dots: Vec<Dot>,
    pub size: (i32, i32),
}

impl Sketch {
    pub fn new(size: (i32, i32)) -> Self {
        Self {
            dots: Vec::new(),
            size,
        }
    }

    pub fn dot(&mut self, x: i32, y: i32, color: Rgba, share: f32) {
        let (width, height) = self.size;
        if (0..width).contains(&x) && (0..height).contains(&y) && share > 0.01 {
            self.dots.push((x, y, color, share.min(1.)));
        }
    }

    /// Нитка в одну точку толщиной.
    pub fn thread(&mut self, from: (i32, i32), to: (i32, i32), color: Rgba, share: f32) {
        let (wide, tall) = (to.0 - from.0, to.1 - from.1);
        let steps = wide.abs().max(tall.abs()).max(1);
        for step in 1..steps {
            let at = |from: i32, way: i32| from + (way * step * 2 + steps).div_euclid(steps * 2);
            self.dot(at(from.0, wide), at(from.1, tall), color, share);
        }
    }

    /// Звезда крестиком в ореоле. `light` — насколько она сейчас вспыхнула.
    pub fn star(&mut self, (x, y): (i32, i32), color: Rgba, share: f32, light: f32) {
        let halo = HALO.0 + HALO.1 * light;
        let reach = halo as i32;
        for down in -reach..=reach {
            for right in -reach..=reach {
                let away = (right * right + down * down) as f32 / (halo * halo);
                if away < 1. {
                    let glow = (1. - away) * (1. - away) * (0.3 + 0.35 * light);
                    self.dot(x + right, y + down, color, share * glow);
                }
            }
        }
        let rays = RAYS.0 + RAYS.1 * light;
        for step in 1..=rays as i32 {
            let fade = 1. - step as f32 / (rays + 1.);
            for (right, down) in [(step, 0), (-step, 0), (0, step), (0, -step)] {
                self.dot(x + right, y + down, color.lightened(0.35), share * fade);
            }
        }
        let core = i32::from(light > 0.3);
        for (right, down) in (-core..=core).flat_map(|y| (-core..=core).map(move |x| (x, y))) {
            self.dot(x + right, y + down, Rgba::WHITE, share);
        }
    }
}

/// Звёзды хоровода в кадре такого размера. Днём их не видно.
pub(super) fn dots(world: &GameWorld, size: (i32, i32), phase: Phase) -> Vec<Dot> {
    let [_, dusk, night] = phase;
    let dark = night + 0.8 * dusk;
    if dark < 0.05 || !world.sees_round() {
        return Vec::new();
    }
    let (round, friends) = world.afar.sky();
    let place = |i: usize| {
        let (right, down) = tale(round).picture[i];
        let step = PITCH * size.1 as f32;
        let at = |share: f32, side: i32, away: i8| {
            floor((share * side as f32 + step * f32::from(away)).into())
        };
        (at(PLACE.0, size.0, right), at(PLACE.1, size.1, down))
    };
    let mut sketch = Sketch::new(size);
    for i in 1..friends.len() {
        sketch.thread(place(i - 1), place(i), THREAD, 0.6 * dark);
    }
    if friends.len() == ROUND {
        sketch.thread(place(ROUND - 1), place(0), THREAD, 0.6 * dark);
    }
    for (i, name) in friends.iter().enumerate() {
        sketch.star(place(i), tone(name.notes()[0]), BRIGHT * dark, 0.);
    }
    if world.afar.phase != StarPhase::Quiet && friends.len() < ROUND {
        let light = world.star_light() as f32;
        let color = world.afar.name().map(|name| tone(name.notes()[0]));
        let still = if world.afar.phase == StarPhase::Calls {
            DIM
        } else {
            BRIGHT
        };
        // Вспышку видно и на светлом ещё небе.
        let share = (still * dark).max(light);
        let at = place(friends.len());
        sketch.star(at, color.unwrap_or(NAMELESS), share, light);
    }
    sketch.dots
}

/// Какой кусок кадра занимает самая большая из картинок вместе с ореолом звёзд.
#[cfg(test)]
pub(super) fn area((width, height): (i32, i32)) -> [i32; 4] {
    let (x, y) = (PLACE.0 * width as f32, PLACE.1 * height as f32);
    let steps = || (0..7).flat_map(|round| tale(round).picture);
    let wide = steps().map(|(right, _)| right.abs()).max().unwrap();
    let tall = steps().map(|(_, down)| down.abs()).max().unwrap();
    let away = |steps: i8| PITCH * height as f32 * f32::from(steps) + HALO.0;
    let (wide, tall) = (away(wide), away(tall));
    [x - wide, y - tall, x + wide, y + tall].map(|at| at as i32)
}
