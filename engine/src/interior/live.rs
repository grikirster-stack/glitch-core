//! Что в домике шевелится: небо за окнами, огонь, рыбки, шестерёнки и отклики на лапу
//! (`HouseInterior._draw_live`).

use super::{
    c,
    things::{blink, corner, small_fish},
    Answer, Effect, Home, OUT, SIDE, WOOD_D,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    houses::draw_arch,
    math::{cos, floor, round, sin, Vec2},
    pixels::Grid,
    room::{Fixture, Shop, Thing},
    terrain::Biome,
    world::Clock,
    worldgen::house::Kind,
};
use core::f64::consts::{FRAC_PI_2, PI, TAU};

/// Лава и её искры.
const LAVA: Rgba = c(0xFF7A2E);
const EMBER: Rgba = c(0xFFD86E);
const STAR: Rgba = c(0xFFE7A0);
const COIN: Rgba = c(0xF2C84A);
const ORANGE: Rgba = c(0xF09A4A);
const YELLOW: Rgba = c(0xFFD84A);
const PALE: Rgba = c(0xDDF2FF);
/// Продавец моргает раз в столько секунд и на столько.
const BLINK: f64 = 4.0;
const BLINKS: f64 = 0.15;

/// Точка на круге вокруг середины.
fn around(turn: f64, away: f64) -> Vec2 {
    Vec2::new(cos(turn), sin(turn)) * away
}

/// Уголок рисунка, вставший на сетку точек.
fn snap(at: Vec2) -> (i32, i32) {
    let at = at.rounded();
    (round(at.x()), round(at.y()))
}

/// Небо за окном днём и ночью.
fn sky(biome: Biome) -> [Rgba; 2] {
    let (day, night) = match biome {
        Biome::Meadow => (0x9ED8F0, 0x2A2850),
        Biome::Snow => (0xCFE6F5, 0x1E2A48),
        Biome::Mountains => (0xA8C8E8, 0x222A48),
        Biome::Hell => (0xF08048, 0x5A1E1E),
        Biome::Mushroom => (0xD8C0F0, 0x2E2048),
        Biome::City => (0xF8D8A8, 0x2A2850),
        Biome::Forest => (0xCFE6D0, 0x14261E),
        Biome::Bones => (0xF0D8A8, 0x2A1C1C),
    };
    [c(day), c(night)]
}

impl Home {
    fn has(&self, answer: Answer) -> bool {
        self.effects.iter().any(|effect| effect.answer == answer)
    }

    pub(super) fn draw_live(&self, canvas: &mut Canvas, clock: &Clock) {
        for &window in &self.room.windows {
            self.window(canvas, window, clock.is_night());
        }
        for thing in &self.room.things {
            if let Fixture::Counter(shop) = thing.kind {
                if (self.time + f64::from(thing.column) * 0.7) % BLINK < BLINKS {
                    blink(canvas, corner(thing), shop);
                }
            }
            self.thing(canvas, thing, clock.time);
        }
        for effect in &self.effects {
            self.effect(canvas, effect);
        }
    }

    // ------------------------------------------------------------------ ОКНА

    /// Окна сруба арочные, как снаружи, и рамы у них той же краской.
    fn window(&self, canvas: &mut Canvas, window: Rect, is_night: bool) {
        let sky = sky(self.biome)[usize::from(is_night)];
        let frame = if self.look.bar.is_some() {
            Rect::new(window.x, window.y - 4.0, window.w, window.h + 4.0)
        } else {
            window
        };
        if let Some(bar) = self.look.bar {
            draw_arch(canvas, frame, bar, 2.0);
            draw_arch(canvas, frame, sky, 0.0);
        } else {
            Grid::rect(canvas, frame.grow(2.0), OUT);
            Grid::rect(canvas, frame, sky);
        }
        let Rect { x, y, w, h } = frame;
        let bar = |canvas: &mut Canvas, dx: f32, dy: f32, w: f32, h: f32, color| {
            Grid::rect(canvas, Rect::new(x + dx, y + dy, w, h), color);
        };
        if is_night {
            bar(canvas, 5.0, 4.0, 1.0, 1.0, STAR);
            bar(canvas, 17.0, 9.0, 1.0, 1.0, STAR);
        }
        self.view(canvas, frame, is_night);
        let cross = self.look.bar.unwrap_or(OUT);
        bar(canvas, w * 0.5 - 1.0, 0.0, 2.0, h, cross);
        bar(canvas, 0.0, h * 0.5 - 1.0, w, 2.0, cross);
        if self.biome == Biome::Snow && self.look.bar.is_none() {
            // Иней в верхних углах стекла.
            let frost = Rgba::rgb(0.94, 0.98, 1.0);
            for (dx, w, h) in [
                (0.0, 3.0, 1.0),
                (0.0, 1.0, 3.0),
                (w - 3.0, 3.0, 1.0),
                (w - 1.0, 1.0, 3.0),
            ] {
                bar(canvas, dx, 0.0, w, h, frost);
            }
        }
    }

    /// Что видно за стеклом в этом краю.
    fn view(&self, canvas: &mut Canvas, frame: Rect, night: bool) {
        let left = f64::from(frame.x);
        let top = f64::from(frame.y);
        let bottom = f64::from(frame.bottom());
        let tall = f64::from(frame.h);
        // Полосы из rooms.txt в соседнем окне развёрнуты. Солнце одно на этаж.
        let second = self
            .room
            .windows
            .iter()
            .any(|w| w.bottom() == frame.bottom() && w.x < frame.x);
        if self.biome != Biome::Hell {
            let at = (round(left), round(top));
            if second {
                if !night {
                    canvas.bars(at, &[(3, 6, 8, 2, c(0xFFF6E7)), (5, 4, 4, 2, c(0xFFF6E7))]);
                }
            } else if night {
                canvas.bars(at, &[(7, 3, 1, 3, c(0xFFF1BB)), (8, 5, 2, 1, c(0xFFF1BB))]);
            } else {
                canvas.bars(at, &[(5, 4, 4, 2, c(0xFFDB70)), (6, 3, 2, 4, c(0xFFF0A3))]);
                if self.biome == Biome::Meadow {
                    canvas.bars(
                        at,
                        &[(14, 7, 8, 2, Rgba::WHITE), (16, 5, 4, 2, Rgba::WHITE)],
                    );
                }
            }
        }
        let base = (round(left), round(bottom));
        for &(x, y, w, h, sun, dark) in &self.scenery {
            let x = if second { frame.w as i32 - x - w } else { x };
            let color = if night { dark } else { sun };
            canvas.bars(base, &[(x, y, w, h, color)]);
        }
        match self.biome {
            Biome::Snow => {
                for k in (0..4).map(f64::from) {
                    let fall = (self.time * 6.0 + k * 5.5) % tall;
                    let y = f64::from(round(top + fall));
                    if y < bottom - 3.0 && (tall <= 22.0 || y >= top + 4.0) {
                        canvas.bar(left + 3.0 + k * 5.0, y, 1.0, 1.0, Rgba::WHITE);
                    }
                }
            }
            Biome::Hell => {
                canvas.bars(
                    base,
                    &[
                        (0, -4, 24, 4, LAVA),
                        (0, -4, 24, 1, EMBER),
                        (14, -2, 6, 1, EMBER),
                        (3, -1, 4, 1, EMBER),
                        (0, -3, 3, 3, c(0x59293B)),
                        (21, -2, 3, 2, c(0x59293B)),
                    ],
                );
                for k in (0..3).map(f64::from) {
                    let up = (self.time * 9.0 + k * 6.0) % (tall - 4.0);
                    let y = round(bottom - 4.0 - up);
                    canvas.bar(left + 4.0 + k * 7.0, y.into(), 1.0, 1.0, EMBER);
                }
            }
            _ => {}
        }
    }

    // ------------------------------------------------------------------ ВЕЩИ

    fn thing(&self, canvas: &mut Canvas, thing: &Thing, day: f64) {
        let time = self.time;
        let at @ (x, y) = corner(thing);
        let spot = |right: f64, down: f64| Vec2::new(f64::from(x) + right, f64::from(y) + down);
        match thing.kind {
            Fixture::Stove => {
                let fire = flame(time * 8.0);
                canvas.bars(at, &[(5, -9, 6, 3, fire.0), (7, -10, 2, 1, YELLOW)]);
            }
            Fixture::Forge => {
                let (fire, share) = flame(time * 9.0);
                let tongue = 13 + round(share * 3.0);
                canvas.bars(at, &[(10, -10, 12, 6, fire), (tongue, -13, 3, 3, YELLOW)]);
            }
            Fixture::Fan => {
                let speed = if self.has(Answer::Fan) { 14.0 } else { 2.0 };
                let hub = spot(8.0, -40.0);
                for k in (0..3).map(f64::from) {
                    let blade = hub + around(time * speed + k * TAU / 3.0, 4.5);
                    canvas.line(hub, blade, c(0xE3DDCD), 2);
                }
                canvas.bars(at, &[(7, -41, 2, 2, OUT)]);
            }
            Fixture::LavaLamp => {
                for k in 0..2 {
                    let phase = (time * 0.25 + f64::from(k) * 0.5) % 1.0;
                    let top = round(f64::from(y) - 9.0 - sin(phase * PI) * 12.0);
                    let drop = [(0, 0, 3, 3, LAVA), (0, 0, 1, 1, EMBER)];
                    canvas.bars((x + 6 + k * 2, top), &drop);
                }
            }
            Fixture::Glowcaps => {
                const CAP: Rgba = c(0xA880E0);
                let glows = time % 2.4 < 1.6;
                for (right, up) in [(4, 11), (9, 15), (12, 9)] {
                    let cap = [
                        (-2, -2, 5, 2, CAP),
                        (-1, -3, 3, 1, CAP),
                        (0, -2, 1, 1, c(0x7FE6D2)),
                    ];
                    let shown = if glows { 3 } else { 2 };
                    canvas.bars((x + right, y - up), &cap[..shown]);
                }
            }
            Fixture::Clock => {
                let face = spot(8.0, -44.0);
                let hand = |laps: f64, long: f64| face + around(day * TAU * laps - FRAC_PI_2, long);
                canvas.line(face, hand(2.0, 3.0), OUT, 1);
                canvas.line(face, hand(24.0, 5.0), c(0xD84A5A), 1);
            }
            Fixture::Console => {
                for k in 0..4 {
                    let is_on = (time * 2.0 + f64::from(k) * 0.7) % 2.0 < 1.0;
                    let lamp = if is_on { c(0xFFF200) } else { c(0xFF7A5A) };
                    canvas.bars(at, &[(6 + k * 6, -10, 3, 3, lamp)]);
                }
                let wave = floor(time * 8.0 % 16.0);
                canvas.bars(at, &[(8 + wave, -25, 2, 2, c(0x8CF0E0))]);
            }
            Fixture::Secret if !self.found => {
                // Хвостик рыбки торчит из-под подушки в комнату.
                let (_, to) = self.room.spans[thing.floor as usize];
                let tail = if thing.column + 1 == to {
                    [(-1, -4, 5, 3, ORANGE), (-2, -5, 2, 5, ORANGE)]
                } else {
                    [(12, -4, 5, 3, ORANGE), (16, -5, 2, 5, ORANGE)]
                };
                canvas.bars(at, &tail);
                if time % 1.4 < 0.5 {
                    let along = 4 + round(time * 7.0 % 8.0);
                    canvas.bars(at, &[(along, -14, 2, 2, Rgba::WHITE)]);
                }
            }
            Fixture::Pots => {
                let radius = if self.blooms { 3.5 } else { 1.5 };
                canvas.circle(spot(7.5, -16.0), radius, c(0xED1C24));
                canvas.circle(spot(22.5, -16.0), radius, YELLOW);
            }
            Fixture::Yarn => {
                let mut rolls = self.effects.iter().rev();
                let rolls = rolls.find(|effect| effect.answer == Answer::Yarn);
                let along = rolls.map_or(0, |effect| round((1.6 - effect.left) * 30.0));
                let color = if self.kind == Kind::Elder {
                    c(0xD84A5A)
                } else {
                    c(0x4A90E8)
                };
                yarn(canvas, spot(8.0 + f64::from(along), -5.0), color);
            }
            Fixture::Aquarium => {
                let lane = f64::from(thing.width * SIDE - 16);
                for (k, color) in (0..).zip([ORANGE, YELLOW]) {
                    let number = f64::from(k);
                    let phase = (time * (0.22 + 0.07 * number) + 0.4 * number) % 2.0;
                    let back = phase > 1.0;
                    let along = if back { 2.0 - phase } else { phase } * lane;
                    let fish = spot(4.0 + along, f64::from(k * 7 - 27));
                    small_fish(canvas, snap(fish), color, !back);
                }
                let up = time * 0.5 % 1.0 * 14.0;
                let bubble = round(f64::from(y) - 15.0 - up);
                canvas.bars((x + 12, bubble), &[(0, 0, 1, 1, PALE)]);
            }
            Fixture::Counter(Shop::Toys) => {
                // Заведёшь мышку — она бегает по прилавку.
                const EARS: Rgba = c(0xFFAEC9);
                let mut runs = self.effects.iter();
                let runs = runs.find(|effect| effect.answer == Answer::Mouse);
                let along = runs.map_or(0.0, |effect| {
                    let phase = (1.6 - effect.left) * 1.6 % 2.0;
                    if phase > 1.0 {
                        2.0 - phase
                    } else {
                        phase
                    }
                });
                let mouse = [
                    (0, -18, 6, 3, c(0xB8B4B0)),
                    (1, -20, 2, 2, EARS),
                    (6, -16, 3, 1, EARS),
                    (0, -17, 1, 1, OUT),
                ];
                let start = round(f64::from(x) + 4.0 + along * 7.0);
                canvas.bars((start, y), &mouse);
            }
            Fixture::Flagpole => {
                let (speed, sway) = if self.has(Answer::Flag) {
                    (6.0, 3.0)
                } else {
                    (2.5, 1.0)
                };
                for k in 0..5 {
                    let number = f64::from(k);
                    let wave = sin(time * speed + number * 0.9) * sway * number / 4.0;
                    let strip = (x + 6 + k * 2, y - 49 + round(wave));
                    canvas.bars(strip, &[(0, 0, 2, 9, c(0x4A8EC8))]);
                    // Золотая рыбка: тело в два столбца и хвост.
                    match k {
                        2 | 3 => canvas.bars(strip, &[(0, 3, 2, 3, COIN)]),
                        4 => canvas.bars(strip, &[(0, 2, 1, 5, COIN)]),
                        _ => {}
                    }
                }
            }
            Fixture::Gears => {
                // Стрелки с изнанки идут в обратную сторону.
                let face = spot(15.0, -36.0);
                let hand =
                    |laps: f64, long: f64| face + around(PI - (day * TAU * laps - FRAC_PI_2), long);
                canvas.line(face, hand(2.0, 6.0), WOOD_D, 2);
                canvas.line(face, hand(24.0, 10.0), WOOD_D, 1);
                gear(canvas, spot(35.0, -46.0), 6.0, (8, time * 1.2), c(0xC8885A));
                gear(
                    canvas,
                    spot(30.0, -22.0),
                    5.0,
                    (6, -time * 1.6 + 0.4),
                    c(0x9CA6B4),
                );
                let swing = sin(time * 2.6) * 0.28;
                let pivot = spot(39.5, -31.0);
                let bob = pivot + Vec2::new(sin(swing), cos(swing)) * 19.0;
                canvas.line(pivot, bob, OUT, 1);
                canvas.circle(bob, 3.5, OUT);
                canvas.circle(bob, 2.5, COIN);
            }
            _ => {}
        }
    }

    // ------------------------------------------------------------------ ОТКЛИКИ

    fn effect(&self, canvas: &mut Canvas, &Effect { answer, at, left }: &Effect) {
        let time = self.time;
        let mut dot = |by: Vec2, (wide, tall): (i32, i32), color: Rgba| {
            canvas.bars(snap(at + by), &[(0, 0, wide, tall, color)]);
        };
        match answer {
            Answer::Sparks => {
                for k in (0..6).map(f64::from) {
                    let turn = k * 1.05 + time * 3.0;
                    let by = Vec2::new(cos(turn), sin(turn) - 0.6) * ((0.7 - left) * 30.0);
                    dot(by, (2, 2), YELLOW);
                }
            }
            Answer::Sparkle => {
                for k in (0..8).map(f64::from) {
                    dot(around(k * TAU / 8.0, (1.4 - left) * 18.0), (2, 2), STAR);
                }
            }
            Answer::Dot => dot(Vec2::new(0.0, (left - 1.0) * 16.0), (3, 3), c(0xFFF200)),
            Answer::Drops => {
                for k in (0..4).map(f64::from) {
                    let fall = ((1.0 - left) * 40.0 + k * 6.0) % 18.0;
                    dot(Vec2::new(k * 4.0 - 6.0, fall), (1, 2), c(0x5CA8E8));
                }
            }
            Answer::Bubbles => {
                for k in (0..5).map(f64::from) {
                    let up = ((1.6 - left) * 16.0 + k * 5.0) % 22.0;
                    let right = k * 4.0 - 8.0 + sin(time * 4.0 + k) * 1.5;
                    dot(Vec2::new(right, -up), (2, 2), PALE);
                }
            }
            Answer::Puff => {
                for k in (0..6).map(f64::from) {
                    let turn = k * TAU / 6.0 + 0.3;
                    let by = Vec2::new(cos(turn), sin(turn) * 0.6) * ((0.9 - left) * 16.0);
                    dot(by, (3, 2), c(0xFFF8EA));
                }
            }
            Answer::Stamp => {
                // Печать-лапка: подушечка и три пальчика.
                const INK: Rgba = c(0xC8283A);
                let paw = [
                    (1, 0, 3, 1, INK),
                    (0, -2, 1, 1, INK),
                    (2, -2, 1, 1, INK),
                    (4, -2, 1, 1, INK),
                ];
                canvas.bars(snap(at), &paw);
            }
            Answer::Zzz => {
                let up = (2.0 - left) * 10.0;
                let sway = f64::from(round(sin(time * 3.0) * 3.0));
                for by in [Vec2::new(sway, -up), Vec2::new(8.0, -up - 10.0)] {
                    let letter = [
                        (0, 0, 5, 1, Rgba::WHITE),
                        (3, 1, 1, 1, Rgba::WHITE),
                        (2, 2, 1, 1, Rgba::WHITE),
                        (1, 3, 1, 1, Rgba::WHITE),
                        (0, 4, 5, 1, Rgba::WHITE),
                    ];
                    canvas.bars(snap(at + by), &letter);
                }
            }
            Answer::Chime => {
                for k in (0..2).map(f64::from) {
                    let radius = (1.4 - left) * 18.0 - k * 8.0;
                    if radius > 2.0 {
                        Grid::arc(canvas, at, radius, (0.0, TAU), 20, STAR, 1);
                    }
                }
            }
            // Их показывает сама вещь.
            Answer::Fan | Answer::Flag | Answer::Mouse | Answer::Yarn => {}
        }
    }
}

/// Огонь дышит: его цвет и насколько он разгорелся.
fn flame(turn: f64) -> (Rgba, f64) {
    let share = 0.5 + 0.5 * sin(turn);
    let green = 0.45 + 0.35 * share;
    (Rgba::rgb(1.0, green as f32, 0.15), share)
}

fn yarn(canvas: &mut Canvas, center: Vec2, color: Rgba) {
    canvas.circle(center, 5.0, OUT);
    canvas.circle(center, 4.0, color);
    let glare = center.offset(-2.0, -2.0);
    canvas.bar(glare.x(), glare.y(), 3.0, 1.0, color.lightened(0.35));
    canvas.line(center.offset(4.0, 3.0), center.offset(10.0, 4.0), color, 1);
}

/// Шестерёнка: обод с зубцами, спицы и ось.
fn gear(canvas: &mut Canvas, center: Vec2, radius: f64, (teeth, turn): (i32, f64), color: Rgba) {
    for k in 0..teeth {
        let tooth = around(turn + f64::from(k) * TAU / f64::from(teeth), radius + 1.0);
        canvas.bars(snap(center + tooth), &[(-1, -1, 3, 3, color)]);
    }
    canvas.circle(center, radius, OUT);
    canvas.circle(center, radius - 1.0, color);
    canvas.circle(center, radius - 3.0, color.darkened(0.3));
    for k in (0..3).map(f64::from) {
        let spoke = center + around(turn + k * TAU / 3.0, radius - 1.5);
        canvas.line(center, spoke, color.lightened(0.2), 1);
    }
    canvas.bar(center.x() - 1.0, center.y() - 1.0, 2.0, 2.0, OUT);
}
