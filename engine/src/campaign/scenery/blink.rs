//! Письмо фонарщика: его стоянка в снегу, маяк, который растёт по частям, вспышки и ответ из-под сугроба.

use super::{
    balcony, bulb, cones, lantern, lerp, rings, slot, Site, BEACON_LAMP, BEACON_TALL, FRAME, RAY,
    SNOW, TIMBER, TOWER_RED, TOWER_WHITE, WARM,
};
use crate::{
    body::TILE,
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    catalog::Rgba,
    knock::halo,
    math::{sin, Vec2},
    world::{DRIFT_ROWS, FIRE, PARTS},
};
use core::f64::consts::TAU;

const CANVAS: Rgba = Rgba::opaque(0xC98A4B);
const CANVAS_DARK: Rgba = Rgba::opaque(0x9C6234);
const FLAME: [Rgba; 3] = [
    Rgba::opaque(0xE8552D),
    Rgba::opaque(0xFF9A3D),
    Rgba::opaque(0xFFE08A),
];
const GLOW: Rgba = Rgba::rgb(1.0, 0.78, 0.45);
/// Палатка: столбец от середины сцены.
const TENT: i32 = -5;
/// Часть маяка опускается на место столько секунд с такой высоты.
const LANDS: f64 = 0.4;
const DROP: f64 = 46.0;
/// Где слева от маяка видно, какие вспышки уже были, и во сколько раз точка крупнее.
const TAPE: (f64, f64) = (-96.0, -52.0);
const SIGNS: [bool; 3] = [false, false, true];
/// Ширина точки, тире и просвета. Тире закрашено целиком, когда E продержали столько секунд.
const DOT: f64 = 10.0;
const LONG: f64 = 26.0;
const GAP: f64 = 8.0;
const HELD: f64 = 0.4;

/// Часть маяка: сколько точек от земли до её низа и до верха.
const LEVELS: [(f64, f64); 2] = [(-62.0, TILE), (-BEACON_TALL + TILE, -62.0)];

/// Костёр: поленья и три языка пламени.
pub(super) fn campfire(pen: &mut Pen, age: f64) {
    pen.line((-9.0, -1.0), (9.0, -4.0), 3.0, TIMBER);
    pen.line((-9.0, -4.0), (9.0, -1.0), 3.0, TIMBER);
    for (i, ink) in FLAME.into_iter().enumerate() {
        let (i, sway) = (i as f64, sin(age * 9.0 + i as f64 * 2.0));
        let (half, tall) = (6.0 - i * 1.7, 17.0 - i * 4.5 + sway * 1.5);
        pen.shape(
            &[
                (-half, -4.0),
                (sway * 1.6, -4.0 - tall),
                (half, -4.0),
            ],
            ink,
        );
    }
}

impl Site<'_> {
    /// Сколько частей маяка уже стоит.
    fn parts(&self) -> u8 {
        if self.is_done(Station::Tower) {
            PARTS
        } else {
            self.mission.act.count
        }
    }

    pub(super) fn blink(&self, canvas: &mut Canvas) {
        canvas.aside(self.ground(TENT), |canvas| tent(&mut Pen(canvas)));
        let Some(foot) = self.foot(Station::Tower) else {
            return;
        };
        let (parts, is_lit) = (self.parts(), self.is_done(Station::Lantern));
        let is_landing = !self.is_done(Station::Tower);
        canvas.aside(foot, |canvas| {
            let mut pen = Pen(canvas);
            heap(&mut pen, parts);
            for part in 0..parts {
                // Последняя ещё опускается.
                let is_last = is_landing && part + 1 == parts;
                let left = 1.0 - (self.mission.act.time / LANDS).min(1.0);
                let up = if is_last { DROP * left * left } else { 0.0 };
                pen.0.aside(Vec2::new(0.0, -up), |canvas| {
                    section(&mut Pen(canvas), part, is_lit);
                });
            }
        });
    }

    /// Мигает ли маяк прямо сейчас.
    fn is_bright(&self) -> bool {
        self.mission.act.held > 0.0 && self.mission.is_open(Station::Flash)
    }

    /// Пока он светит, его самого видно целиком: и полосы, и балкон.
    pub(super) fn blink_panes(&self, canvas: &mut Canvas) {
        let Some(foot) = self.foot(Station::Tower).filter(|_| self.is_bright()) else {
            return;
        };
        canvas.aside(foot, |canvas| {
            for part in 0..PARTS {
                section(&mut Pen(canvas), part, true);
            }
        });
    }

    /// Фонарь светит, пока держат E. А снизу отвечают тем же: два коротких и длинный.
    pub(super) fn blink_lights(&self, canvas: &mut Canvas) {
        let act = &self.mission.act;
        canvas.aside(self.ground(FIRE), |canvas| {
            halo(canvas, Vec2::new(0.0, -8.0), 46.0, GLOW.alpha(0.22));
            campfire(&mut Pen(canvas), self.age);
        });
        if let Some(foot) = self.foot(Station::Tower) {
            canvas.aside(foot, |canvas| {
                let mut pen = Pen(canvas);
                if self.is_done(Station::Lantern) {
                    shine(&mut pen, self.is_bright());
                }
                if self.mission.is_open(Station::Flash) {
                    tape(&mut pen, &act.tape, act.held);
                }
            });
        }
        let Some(foot) = self.foot(Station::Glint) else {
            return;
        };
        let (push, is_open) = (self.world.knock.push(), self.is_done(Station::Crust));
        let is_heard = self.mission.has(Station::Flash);
        if !is_heard {
            return;
        }
        canvas.aside(foot, |canvas| {
            let level = if is_open { 0.35 + 0.65 * push } else { push };
            let high = if is_open { 0.0 } else { drift_tall() };
            let middle = Vec2::new(0.0, -high * 0.5);
            halo(canvas, middle, 74.0, GLOW.alpha(0.5 * level));
            halo(canvas, middle, 34.0, GLOW.alpha(0.6 * level));
            if is_open {
                well(&mut Pen(canvas), self.age, level);
            }
        });
    }
}

/// Высота сугроба, точек.
fn drift_tall() -> f64 {
    f64::from(DRIFT_ROWS) * TILE
}

/// Одна часть маяка на своём месте. Начало координат — земля под серединой башни.
fn section(pen: &mut Pen, part: u8, is_lit: bool) {
    let whole = (-BEACON_TALL + TILE, TILE);
    match LEVELS.get(usize::from(part)) {
        Some(&level) => {
            rings(pen, 0.0, whole, level);
            if part == 1 {
                slot(pen, (0.0, whole.0), is_lit);
            }
        }
        None => {
            balcony(pen, (0.0, -BEACON_TALL));
            let lamp = lantern(pen, (0.0, -BEACON_TALL), is_lit);
            let ink = Rgba::opaque(if is_lit { 0xFFE08A } else { 0x4A4F5C });
            bulb(pen, lamp, ink);
        }
    }
}

/// Части, которые ещё лежат в снегу рядом с местом маяка.
fn heap(pen: &mut Pen, parts: u8) {
    for part in parts..PARTS {
        let left = 30.0 + f64::from(part) * 25.0;
        match part {
            2 => {
                pen.rect((left, -20.0, 20.0, 18.0), WARM.alpha(0.35));
                pen.frame((left, -20.0, 20.0, 18.0), 2.0, FRAME);
                let roof = [(left - 2.0, -20.0), (left + 10.0, -29.0), (left + 22.0, -20.0)];
                pen.shape(&roof, TOWER_RED);
            }
            _ => {
                for (i, paint) in [TOWER_WHITE, TOWER_RED, TOWER_WHITE].into_iter().enumerate() {
                    pen.rect((left, -5.0 * (i as f64 + 1.0) - 1.0, 21.0, 5.0), paint);
                }
                pen.frame((left, -16.0, 21.0, 15.0), 1.0, FRAME);
            }
        }
        pen.rect((left - 3.0, -2.0, 27.0, 3.0), SNOW);
    }
}

/// Палатка фонарщика: вход с отогнутым краем и фонарик на верёвке.
fn tent(pen: &mut Pen) {
    pen.shape(&[(-30.0, 0.0), (0.0, -34.0), (30.0, 0.0)], CANVAS);
    pen.shape(&[(0.0, -34.0), (30.0, 0.0), (12.0, 0.0)], CANVAS_DARK);
    pen.shape(&[(-9.0, 0.0), (0.0, -22.0), (9.0, 0.0)], FRAME);
    pen.line((0.0, -38.0), (0.0, -30.0), 2.0, TIMBER);
    for (x, y) in [(-20.0, -12.0), (-12.0, -21.0), (15.0, -18.0)] {
        pen.rect((x, y, 9.0, 3.0), SNOW);
    }
    pen.rect((-36.0, -2.0, 72.0, 3.0), SNOW);
}

/// Лампа маяка: горит вполсилы, а держат E — светит в обе стороны.
fn shine(pen: &mut Pen, is_bright: bool) {
    let at = (0.0, BEACON_LAMP);
    let light = if is_bright { 0.5 } else { 0.18 };
    if is_bright {
        for share in [0.4, 0.7, 1.0] {
            cones(pen, at, 0.0, RAY * share, WARM.alpha(0.13));
        }
    }
    pen.disk(at, 18.0, WARM.alpha(light));
    pen.disk(at, 11.0, WARM.alpha(light));
    bulb(pen, at, Rgba::opaque(if is_bright { 0xFFF4C8 } else { 0xE8B04A }));
    slot(pen, (0.0, TILE - BEACON_TALL), true);
}

/// Какие вспышки уже были и каких ждут: точка, точка, тире. Ту, что сейчас горит, видно, как она растёт.
fn tape(pen: &mut Pen, tape: &[bool], held: f64) {
    let (x, y) = TAPE;
    pen.rect((x - 8.0, y - 11.0, 78.0, 22.0), FRAME.alpha(0.8));
    pen.frame((x - 8.0, y - 11.0, 78.0, 22.0), 1.0, WARM.alpha(0.35));
    let mut left = x;
    for (i, is_long) in SIGNS.into_iter().enumerate() {
        let wide = if is_long { LONG } else { DOT };
        pen.rect((left, y - 5.0, wide, 10.0), Rgba::WHITE.alpha(0.2));
        let lit = match tape.get(i) {
            // Короткая вместо длинной — только точка в её начале.
            Some(&was_long) => lerp(DOT, LONG, f64::from(u8::from(was_long))).min(wide),
            None if i == tape.len() && held > 0.0 => (held / HELD).min(1.0) * wide,
            None => 0.0,
        };
        pen.rect((left, y - 5.0, lit, 10.0), WARM);
        left += wide + GAP;
    }
}

/// Ямка, из которой идёт тёплый свет: искры поднимаются и тают.
fn well(pen: &mut Pen, age: f64, level: f64) {
    for (half, tall, light) in [(20.0, 52.0, 0.10), (13.0, 42.0, 0.16), (7.0, 30.0, 0.24)] {
        pen.shape(
            &[
                (-half * 0.6, 0.0),
                (-half, -tall),
                (half, -tall),
                (half * 0.6, 0.0),
            ],
            GLOW.alpha(light * level),
        );
    }
    for i in 0..7 {
        let phase = (age * 0.35 + f64::from(i) * 0.37) % 1.0;
        let x = sin(f64::from(i) * 2.4 + phase * TAU * 0.3) * 12.0;
        let light = (1.0 - phase) * (0.4 + 0.6 * level);
        pen.rect((x, -phase * 56.0, 2.0, 2.0), WARM.alpha(light));
    }
}
