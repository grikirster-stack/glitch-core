//! Мурра потягивается: по кадру слева направо бежит волна. Земля над ней приподнимается, как одеяло над спиной, деревья
//! кланяются и роняют лепестки, колокольчики звенят, а по траве бежит тёплый свет. Когда это случится, решает мир:
//! engine/src/world/stretch.rs.
#[cfg(test)]
mod tests;

use super::Scene;
use crate::render;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::song::pitch,
    math::Vec2,
    sound::{Cue, Sound},
    world::stretch::bow,
    yard,
};
use std::{f64::consts::PI, ops::Range};

/// За столько секунд волна пересекает кадр. Начинает она за его краем и кончает за другим.
const CROSSES: f64 = 2.8;
const ASIDE: f64 = 48.;
/// Бугорок под волной: его длина и высота в точках мира.
const HILL: (f64, f64) = (200., 8.);
/// Свет на траве: сколько пятен тянется за волной, через сколько точек, их размер и яркость.
const LIGHTS: i32 = 6;
const GAP: f64 = 16.;
const GLOW: (f32, f32) = (56., 30.);
const BRIGHT: f64 = 0.34;
const WARM: Rgba = Rgba::rgb(1., 0.72, 0.52);
/// Сторона клетки мира.
const TILE: f64 = 16.;

/// Волна в этом кадре.
#[derive(Clone, Copy, Debug)]
pub(super) struct Wave {
    /// Откуда и как быстро она бежит: какой бы ни была камера, кадр она проходит за одно и то же время.
    from: f64,
    speed: f64,
    /// Сколько секунд она уже бежит.
    age: f64,
}

impl Wave {
    fn over(frame: Rect) -> Self {
        let wide = f64::from(frame.w) + 2. * ASIDE;
        Self {
            from: f64::from(frame.x) - ASIDE,
            speed: wide / CROSSES,
            age: 0.,
        }
    }

    fn front(&self) -> f64 {
        self.from + self.speed * self.age
    }

    /// На сколько точек клонится то, что стоит здесь.
    pub(super) fn bow(&self, x: f64) -> f64 {
        bow(self.age - (x - self.from) / self.speed).round()
    }

    /// На сколько точек здесь приподнялась земля.
    fn lift(&self, x: f64) -> i32 {
        let (long, high) = HILL;
        let along = (self.front() - x) / long;
        if !(0. ..1.).contains(&along) {
            return 0;
        }
        (high * (PI * along).sin().powi(2)).round() as i32
    }
}

impl Scene {
    /// Волна бежит вместе с часами мира: на паузе стоит и она. Ответ — кого она догнала за этот кадр.
    pub(super) fn step_wave(&mut self) -> Range<f64> {
        let Some(age) = self.world.murra.stretch else {
            self.wave = None;
            return 0. ..0.;
        };
        let frame = self.frame();
        let wave = self.wave.get_or_insert_with(|| Wave::over(frame));
        let was = wave.front();
        wave.age = age;
        let passed = was..wave.front();
        self.ring_wave(&passed);
        passed
    }

    /// Колокольчики звенят, когда волна до них добежала: сперва звонок двора, за ним — звёзды на Большом дереве.
    fn ring_wave(&mut self, passed: &Range<f64>) {
        let ding = |at: Vec2, pitch: f64| Cue {
            sound: Sound::KnockDing,
            at: Some(at),
            volume: -18.,
            pitch: pitch.into(),
        };
        let street = &mut self.sights.street;
        let bell = yard::bell_center(self.world.land.camp);
        if self.world.yard_stands() && passed.contains(&bell.x()) {
            street.swing.sway();
            self.cues.push(ding(bell, 1.));
        }
        for (i, bell) in self.world.star_bells().iter().enumerate() {
            if passed.contains(&bell.at.x()) && !bell.is_ghost {
                let note = bell.name.notes()[0];
                street.chimes.strike(i, note);
                self.cues.push(ding(bell.at, 2. * pitch(note)));
            }
        }
    }

    /// Тёплый свет бежит по траве.
    pub(super) fn draw_wave(&self, shine: &mut Canvas) {
        let Some(wave) = &self.wave else {
            return;
        };
        for step in 0..LIGHTS {
            let x = wave.front() - GAP * f64::from(step);
            let Some(&grass) = self.world.walls.get((x / TILE) as usize) else {
                continue;
            };
            let at = Vec2::new(x, f64::from(grass) * TILE);
            let (wide, tall) = GLOW;
            let around = Rect::new(-0.5 * wide, -0.5 * tall, wide, tall);
            let share = 1. - f64::from(step) / f64::from(LIGHTS);
            shine.glow(around.moved(at), WARM.alpha(BRIGHT * share));
        }
    }

    /// Готовый кадр мира выгибается над волной вместе со всем, что на нём стоит. С «Меньше глитча» земля лежит спокойно.
    pub(super) fn swell(&self, frame: &mut render::Canvas) {
        let is_still = self.less_glitch || self.indoors.is_some();
        let Some(wave) = self.wave.as_ref().filter(|_| !is_still) else {
            return;
        };
        let (left, _) = self.corner();
        let (wide, tall) = frame.size;
        let lifts = (0..wide).map(|x| (x as usize, wave.lift(f64::from(left + x))));
        let lifts: Vec<_> = lifts.filter(|&(_, lift)| lift > 0).collect();
        // Столбец сдвигается вверх, поэтому точки берём снизу: их ещё не трогали.
        for y in 0..tall {
            for &(x, lift) in &lifts {
                let below = frame.row((y + lift).min(tall - 1))[x];
                frame.row(y)[x] = below;
            }
        }
    }
}
