//! Что у дома шевелится и что светится ночью: дымок и искры, горн, блики окон, котёнок, часы.

use super::{
    c,
    front::{clock, clock_face, clock_hands, draw_arch},
    look::{arch, Cabin, Kitten, Wing},
    roof::whole,
    Facade, FRAME, WINDOW,
};
use crate::{
    canvas::Canvas,
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::Grid,
    terrain::Biome,
    worldgen::house::Kind,
};

/// Когда смотрят на дом.
#[derive(Clone, Copy, Debug, Default)]
pub struct Moment {
    /// Секунды мира.
    pub time: f64,
    /// Время суток от 0 до 1, по нему идут часы ратуши.
    pub day: f64,
    /// Секретик на карнизе башни ещё не найден и блестит.
    pub has_secret: bool,
}

impl Facade {
    pub(super) fn draw_live(&self, canvas: &mut Canvas, moment: Moment) {
        let (house, look, time) = (&self.house, &self.look, moment.time);
        let smith = house.kind == Kind::Smith && look.cabin.is_some();
        if let Some(chimney) = &house.chimney {
            let top = Vec2::new(chimney.x + chimney.width * 0.5, chimney.top - 3.);
            let is_hearth = matches!(house.kind, Kind::Smith | Kind::Bakery);
            smoke(canvas, top, time * 0.6 * if is_hearth { 1.8 } else { 1. });
            if smith || look.biome == Biome::Hell {
                embers(canvas, top, time * 0.9);
            }
        }
        let cabin = look.cabin.as_ref();
        if cabin.is_some_and(|cabin| cabin.wing == Some(Wing::Forge)) {
            let forge = house.wing().map(|wing| wing.left() + wing.width() * 0.5);
            flames(canvas, forge.map_or(0, round), time);
        }
        self.glints(canvas, time);
        if let Some(kitten) = &look.kitten {
            self.kitten(canvas, kitten, time);
        }
        if let Some(clock) = clock(house) {
            clock_hands(canvas, clock, moment.day);
            if moment.has_secret {
                let tower = clock.offset(14., -40.);
                sparkle(canvas, tower, 0.5 + 0.5 * sin(time * 4.));
            }
        }
        if house.kind == Kind::Alien {
            let is_even = time % 1.2 < 0.6;
            for k in 0..(house.width() / 20.) as i32 {
                let lamp = c(if is_even == (k % 2 == 0) {
                    0xFFF200
                } else {
                    0xFF7A5A
                });
                canvas.bars((8 + k * 20, -6), &[(0, 0, 4, 3, lamp)]);
            }
        }
    }

    /// Блики в стёклах, у Адского края жаркие.
    fn glints(&self, canvas: &mut Canvas, time: f64) {
        let light = match self.look.biome {
            Biome::Hell => Rgba::rgb(1., 0.82, 0.55),
            _ => Rgba::rgb(1., 1., 0.86),
        };
        let light = light.alpha(0.55 + 0.45 * sin(time * 2.));
        for window in self.house.windows.iter().filter(|window| !window.round) {
            let half = window.size * 0.5;
            for (dx, dy) in [
                (4., 3.),
                (half + 3., 3.),
                (4., half + 2.),
                (half + 3., half + 2.),
            ] {
                let (x, y) = (f64::from(window.x) + dx, f64::from(window.y) + dy);
                canvas.bars((round(x), round(y)), &[(0, 0, 3, 6, light)]);
            }
        }
    }

    /// Котёнок в нижнем стекле: моргает и поводит ушком.
    fn kitten(&self, canvas: &mut Canvas, kitten: &Kitten, time: f64) {
        let window = &self.house.windows[kitten.window];
        let [fur, dark, iris] = kitten.coat.colors();
        let line = c(0x2A1E24);
        let share = if kitten.on_right { 0.75 } else { 0.25 };
        let x = round(f64::from(window.x) + window.size * share);
        let sill = round(f64::from(window.y) + window.size - 3.);
        let phase = kitten.window as f64 * 1.7;
        let ear = -i32::from((time * 0.7 + phase) % 6. < 0.3);
        let head = [
            (-4, -8, 8, 7, line),
            (-4, ear - 10, 3, 3, line),
            (1, -10, 3, 3, line),
            (-3, -7, 6, 5, fur),
            (-3, ear - 9, 1, 2, dark),
            (2, -9, 1, 2, dark),
        ];
        canvas.bars((x, sill), &head);
        let is_blinking = (time + phase) % 4.2 < 0.18;
        let eyes = if is_blinking {
            [(-2, -4, 1, 1, line), (1, -4, 1, 1, line)]
        } else {
            [(-2, -5, 1, 2, iris), (1, -5, 1, 2, iris)]
        };
        canvas.bars((x, sill), &eyes);
        canvas.bars((x, sill), &[(-3, -1, 2, 1, fur), (1, -1, 2, 1, fur)]);
    }

    /// Окна и часы ратуши ночью горят. Их рисуют поверх дома, и темнота их не гасит.
    pub fn draw_lit(&self, canvas: &mut Canvas, moment: Moment) {
        let shade = WINDOW.darkened(0.12);
        let cabin = self.look.cabin.as_ref();
        let frame = cabin.map_or(FRAME, Cabin::bar);
        for window in &self.house.windows {
            if self.look.hides(&self.house, window) {
                continue;
            }
            let (x, y, size) = (f64::from(window.x), f64::from(window.y), window.size);
            if window.round {
                canvas.circle(Vec2::new(x, y), size, WINDOW);
                canvas.bar(x - 1., y - size, 2., size * 2., frame);
                canvas.bar(x - size, y - 1., size * 2., 2., frame);
                continue;
            }
            let (mut top, mut bar) = (y, y + size * 0.5 - 1.);
            if cabin.is_some() {
                (top, bar) = (y - 4., y - 4. + size * 0.5 + 3.);
                draw_arch(canvas, arch(window), WINDOW, 0.);
            } else {
                canvas.bar(x, y, size, size, WINDOW);
            }
            canvas.bar(x, y + size - 3., size, 3., shade);
            canvas.bar(x + size * 0.5 - 1., top, 2., y + size - top, frame);
            canvas.bar(x, bar, size, 2., frame);
        }
        if let Some(clock) = clock(&self.house) {
            clock_face(canvas, clock);
            clock_hands(canvas, clock, moment.day);
        }
    }
}

/// Три клуба над трубой, `beat` — сколько их уже вылетело.
fn smoke(canvas: &mut Canvas, top: Vec2, beat: f64) {
    for i in 0..3 {
        let i = f64::from(i);
        let share = (beat + i * 0.33) % 1.;
        let puff = top.offset(sin(share * 6. + i) * 3., -share * 26.);
        let color = Rgba::rgb(0.95, 0.92, 0.95).alpha(0.55 * (1. - share));
        canvas.circle(puff, 2.5 + share * 3., color);
    }
}

/// Искры летят вверх и гаснут.
fn embers(canvas: &mut Canvas, top: Vec2, beat: f64) {
    for i in 0..4 {
        let i = f64::from(i);
        let share = (beat + i * 0.27) % 1.;
        let spark = top.offset(sin(share * 9. + i * 2.) * 4., -share * 30.);
        let color = c(if share < 0.4 { 0xFFD86E } else { 0xFF7A2E }).alpha(1. - share);
        canvas.bars((round(spark.x()), round(spark.y())), &[(0, 0, 1, 1, color)]);
    }
}

/// Язычки пламени в горне, каждый дышит по-своему.
fn flames(canvas: &mut Canvas, x: i32, time: f64) {
    for k in 0..3 {
        let (left, k) = (x - 5 + k * 4, f64::from(k));
        let breath = 0.5 + 0.5 * sin(time * (5. + k * 1.7) + k * 2.1);
        let tall = 3 + round(2.5 * breath);
        let tongue = [
            (0, -tall, 2, tall, c(0xFF9A30)),
            (0, -tall, 1, (tall - 2).max(1), c(0xFFE27A)),
        ];
        canvas.bars((left, -5), &tongue);
    }
}

fn sparkle(canvas: &mut Canvas, at: Vec2, beat: f64) {
    let arm = 1. + whole(beat * 2.);
    let gold = Rgba::rgb(1., 0.92, 0.55).alpha(0.55 + 0.45 * beat);
    let (x, y) = (at.x(), at.y());
    canvas.bar(x - arm, y, arm * 2. + 1., 1., gold);
    canvas.bar(x, y - arm, 1., arm * 2. + 1., gold);
    canvas.bar(x, y, 1., 1., Rgba::WHITE);
}
