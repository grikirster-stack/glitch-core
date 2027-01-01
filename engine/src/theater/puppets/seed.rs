//! Куклы двух сказок по реквизиту «Звёздного зёрнышка» (docs/video_star_seed_4.md): глаз башни, кольцо из семи
//! мордочек и цветы-звёзды. Рядом — то, чем они оказались: телескоп и Большое дерево с колокольчиками.

use super::{
    super::{Glance, Voices},
    c, cat, dot, part, rows, CREAM, GOLD, OUTLINE,
};
use crate::{
    afar::ROUND,
    art::pal::{YARD_BARK, YARD_LEAF},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    math::{round, sin, sqrt, Vec2},
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

/// Свет, середина и тень: стекло глаза, камень башни, луна, латунь телескопа и кольцо хора — при свете и впотьмах.
const GLASS: [Rgba; 3] = [c(0x5C7CFF), c(0x2747C8), c(0x14246E)];
const STONE: [Rgba; 3] = [c(0xC9B6E4), c(0x9A84C0), c(0x5C4A84)];
const MOON: [Rgba; 3] = [c(0xFFF3C4), c(0xFFE08A), c(0xD9B25E)];
const BRASS: [Rgba; 3] = [c(0xFFE0A0), c(0xE0A648), c(0x9A6A28)];
const HOOP: [Rgba; 3] = [c(0xFFB050), c(0xEE7C1E), c(0xB24A0E)];
const SHADOW: [Rgba; 3] = [c(0x3E4488), c(0x343A78), c(0x262B5E)];
/// Середина зрачка, его край и щёлка.
const FIRE: [Rgba; 3] = [c(0xFFC46A), c(0xF2502A), c(0x4A0C12)];
const MUZZLE: [Rgba; 2] = [c(0xFFE2B0), c(0xFFC27A)];
const MOUTH: Rgba = c(0x8E1F14);
/// Лепестки: свет и цвет, и стебель.
const PETAL: [Rgba; 2] = [c(0xFF8A5A), c(0xE83A24)];
const STEM: Rgba = c(0x4E8A4A);

fn voice(which: usize) -> Rgba {
    tone(SCALE[which % SCALE.len()])
}

// ------------------------------------------------------------------ ГЛАЗ И ТЕЛЕСКОП

/// Миндалина и её середина — строка и половина ширины — и щёлка зрачка.
struct Iris {
    rim: &'static [(f32, f32)],
    core: &'static [(f32, f32)],
    slit: Rect,
}

const BIG: Iris = Iris {
    rim: &[
        (-3.0, 2.0),
        (-2.0, 4.0),
        (-1.0, 6.0),
        (0.0, 6.0),
        (1.0, 4.0),
        (2.0, 2.0),
    ],
    core: &[(-2.0, 2.0), (-1.0, 4.0), (0.0, 4.0), (1.0, 2.0)],
    slit: Rect::new(-1.0, -3.0, 2.0, 6.0),
};
const SMALL: Iris = Iris {
    rim: &[(-2.0, 1.0), (-1.0, 3.0), (0.0, 3.0), (1.0, 1.0)],
    core: &[(-1.0, 2.0), (0.0, 2.0)],
    slit: Rect::new(0.0, -2.0, 1.0, 4.0),
};

impl Iris {
    fn draw(&self, canvas: &mut Canvas, at: Vec2, is_shut: bool) {
        canvas.aside(at, |canvas| {
            let mut line = |row: f32, half: f32, color| {
                canvas.rect(Rect::new(-half, row, half * 2.0, 1.0), color);
            };
            if is_shut {
                let widest = self.rim.iter().map(|&(_, half)| half);
                return line(0.0, widest.fold(0.0, f32::max), FIRE[1]);
            }
            for (rows, color) in [(self.rim, FIRE[1]), (self.core, FIRE[0])] {
                rows.iter().for_each(|&(row, half)| line(row, half, color));
            }
            canvas.rect(self.slit, FIRE[2]);
        });
    }
}

/// Моргает раз в три секунды.
fn blinks(time: f64) -> bool {
    time % 2.9 > 2.7
}

pub(super) fn eye(canvas: &mut Canvas, glance: Glance, time: f64) {
    let ball: Vec<Rect> = rows(9.0).collect();
    part(canvas, &ball, GLASS[1]);
    for (x, y, w, h) in [
        (-5.0, -8.0, 5.0, 1.0),
        (-7.0, -6.0, 2.0, 1.0),
        (-7.0, -5.0, 1.0, 2.0),
    ] {
        canvas.rect(Rect::new(x, y, w, h), GLASS[0]);
    }
    canvas.rect(Rect::new(-5.0, -6.0, 2.0, 1.0), CREAM);
    for (x, y, w, h) in [
        (-2.0, 7.0, 6.0, 1.0),
        (4.0, 6.0, 2.0, 1.0),
        (6.0, 4.0, 2.0, 2.0),
    ] {
        canvas.rect(Rect::new(x, y, w, h), GLASS[2]);
    }
    let (at, is_shut) = match glance {
        Glance::Ahead => (Vec2::default(), blinks(time)),
        Glance::Left => (Vec2::new(-3.0, 0.0), blinks(time)),
        Glance::Right => (Vec2::new(3.0, 0.0), blinks(time)),
        Glance::Around => {
            let at = Vec2::new(3.0 * sin(time * 1.7), 1.5 * sin(time * 2.9));
            (at.rounded(), false)
        }
        Glance::Winks => (Vec2::new(2.0, 0.0), (0.6..1.15).contains(&(time % 1.9))),
    };
    BIG.draw(canvas, at, is_shut);
}

/// Тот же глаз, но далеко.
pub(super) fn far_eye(canvas: &mut Canvas, time: f64) {
    let ball: Vec<Rect> = rows(5.0).collect();
    part(canvas, &ball, GLASS[1]);
    canvas.rect(Rect::new(-3.0, -4.0, 3.0, 1.0), GLASS[0]);
    canvas.rect(Rect::new(-1.0, 4.0, 3.0, 1.0), GLASS[2]);
    SMALL.draw(canvas, Vec2::default(), blinks(time));
}

pub(super) fn pupil(canvas: &mut Canvas) {
    SMALL.draw(canvas, Vec2::default(), false);
}

pub(super) fn tower(canvas: &mut Canvas, time: f64) {
    let walls = [
        Rect::new(-6.0, -12.0, 12.0, 12.0),
        Rect::new(-7.0, -14.0, 14.0, 2.0),
    ];
    part(canvas, &walls, STONE[1]);
    canvas.rect(Rect::new(-7.0, -14.0, 14.0, 1.0), STONE[0]);
    for (x, y) in [
        (-5.0, -10.0),
        (1.0, -8.0),
        (-3.0, -6.0),
        (2.0, -4.0),
        (-5.0, -3.0),
    ] {
        canvas.rect(Rect::new(x, y, 3.0, 1.0), STONE[2]);
    }
    canvas.rect(Rect::new(5.0, -12.0, 1.0, 12.0), STONE[2]);
    canvas.rect(Rect::new(-1.0, -4.0, 3.0, 4.0), OUTLINE);
    canvas.aside(Vec2::new(0.0, -20.0), |canvas| far_eye(canvas, time));
}

pub(super) fn moon(canvas: &mut Canvas) {
    let disc: Vec<Rect> = rows(7.0).collect();
    part(canvas, &disc, MOON[1]);
    canvas.rect(Rect::new(-4.0, -6.0, 4.0, 1.0), MOON[0]);
    canvas.rect(Rect::new(-6.0, -3.0, 1.0, 3.0), MOON[0]);
    for (x, y, w, h) in [
        (-3.0, -3.0, 3.0, 2.0),
        (2.0, 0.0, 2.0, 2.0),
        (-2.0, 3.0, 2.0, 1.0),
    ] {
        canvas.rect(Rect::new(x, y, w, h), MOON[2]);
    }
}

/// Имя из трёх нот, как на пластинке колокольчика.
pub(super) fn tag(canvas: &mut Canvas, which: usize) {
    part(canvas, &[Rect::new(-6.0, -2.0, 13.0, 5.0)], CREAM);
    for (place, step) in [0, 3, 1].into_iter().enumerate() {
        let x = -5.0 + 4.0 * place as f32;
        canvas.rect(Rect::new(x, -1.0, 3.0, 3.0), voice(which + step));
    }
}

/// Труба глядит вверх и влево.
pub(super) fn telescope(canvas: &mut Canvas, time: f64) {
    let legs = [-6.0, 0.0, 6.0].into_iter().flat_map(|foot| {
        (0..9).map(move |i| {
            let x = round(foot * f64::from(i) / 8.0) as f32;
            Rect::new(x, i as f32 - 9.0, 1.0, 1.0)
        })
    });
    let legs: Vec<Rect> = legs.collect();
    part(canvas, &legs, BRASS[2]);
    let tube: Vec<Rect> = (0..7)
        .map(|i| Rect::new(5.0 - 2.0 * i as f32, -10.0 - i as f32, 4.0, 4.0))
        .collect();
    part(canvas, &tube, BRASS[1]);
    for rect in tube {
        canvas.rect(Rect::new(rect.x, rect.y, 2.0, 1.0), BRASS[0]);
        canvas.rect(Rect::new(rect.x + 2.0, rect.y + 3.0, 2.0, 1.0), BRASS[2]);
    }
    canvas.aside(Vec2::new(-11.0, -17.0), |canvas| far_eye(canvas, time));
}

/// Котик игрока: один глаз прищурен, другой глядит в телескоп.
pub(super) fn you(canvas: &mut Canvas, fur: Rgba) {
    cat(canvas, [fur, GOLD], -1.0);
    canvas.rect(Rect::new(1.0, -3.0, 1.0, 2.0), fur);
    canvas.rect(Rect::new(0.0, -2.0, 3.0, 1.0), OUTLINE);
}

// ------------------------------------------------------------------ ХОР И КОЛОКОЛЬЧИКИ

/// Кольцо, а в нём голова на шее-вазе. Мордочки поют вразнобой: каждая открывает рот в своё время.
pub(super) fn choir(canvas: &mut Canvas, voices: Voices, time: f64) {
    let is_lit = voices == Voices::Everybody;
    let tones = if is_lit { HOOP } else { SHADOW };
    let half = |radius: f64, y: f64| round(sqrt((radius * radius - y * y).max(0.0))) as f32;
    let mut ring = Vec::with_capacity(48);
    for row in -12..12 {
        let y = f64::from(row) + 0.5;
        let (wide, hole) = (half(12.0, y), half(6.0, y));
        ring.extend([-wide, hole].map(|x| Rect::new(x, row as f32, wide - hole, 1.0)));
    }
    part(canvas, &ring, tones[1]);
    for rect in ring {
        if rect.y > 8.0 {
            canvas.rect(rect, tones[2]);
        } else if rect.y < -10.0 {
            canvas.rect(rect, tones[0]);
        }
    }
    let head = [
        Rect::new(-1.0, 2.0, 2.0, 5.0),
        Rect::new(-3.0, -3.0, 6.0, 5.0),
        Rect::new(-3.0, -5.0, 2.0, 2.0),
        Rect::new(1.0, -5.0, 2.0, 2.0),
    ];
    part(canvas, &head, tones[1]);
    for x in [-2.0, 1.0] {
        let color = if is_lit { OUTLINE } else { CREAM };
        canvas.rect(Rect::new(x, -1.0, 1.0, 2.0), color);
    }
    for which in 0..ROUND {
        let share = which as f64 / ROUND as f64;
        let at = Vec2::from_angle(TAU * (share - 0.25)) * 9.0;
        let sings = sin(time * 5.0 + 1.8 * which as f64) > 0.0;
        let face = match voices {
            Voices::Everybody => Some(MUZZLE),
            Voices::One(own) if own == which => Some([CREAM, CREAM.lerp(voice(which), 0.45)]),
            Voices::One(_) | Voices::Nobody => None,
        };
        canvas.aside(at.rounded(), |canvas| muzzle(canvas, face, sings));
    }
}

fn muzzle(canvas: &mut Canvas, face: Option<[Rgba; 2]>, sings: bool) {
    if let Some([light, coat]) = face {
        canvas.rect(Rect::new(-2.0, -2.0, 4.0, 5.0), coat);
        canvas.rect(Rect::new(-2.0, -2.0, 4.0, 1.0), light);
        for x in [-2.0, 1.0] {
            dot(canvas, x, -3.0, coat);
            dot(canvas, x, -1.0, OUTLINE);
        }
    }
    let mouth = if sings {
        Rect::new(-1.0, 0.0, 2.0, 2.0)
    } else {
        Rect::new(-1.0, 1.0, 2.0, 1.0)
    };
    canvas.rect(mouth, if face.is_some() { MOUTH } else { CREAM });
}

/// Восьмушка. Голоса вступают по очереди.
pub(super) fn note(canvas: &mut Canvas, which: usize, time: f64) {
    let share = (time / 1.9 + which as f64 / ROUND as f64) % 1.0;
    let color = voice(which).alpha(1.0 - share * share * share);
    let y = 4.0 - round(8.0 * share) as f32;
    canvas.rect(Rect::new(-2.0, y, 3.0, 2.0), color);
    canvas.rect(Rect::new(0.0, y - 5.0, 1.0, 5.0), color);
    canvas.rect(Rect::new(1.0, y - 5.0, 2.0, 1.0), color);
    dot(canvas, 2.0, y - 4.0, color);
}

/// Крона во всю сцену, а под ней качаются семь колокольчиков.
pub(super) fn tree(canvas: &mut Canvas, time: f64) {
    let trunk = [
        Rect::new(-3.0, -16.0, 6.0, 16.0),
        Rect::new(-6.0, -2.0, 12.0, 2.0),
    ];
    part(canvas, &trunk, YARD_BARK[0]);
    canvas.rect(Rect::new(-3.0, -16.0, 1.0, 14.0), YARD_BARK[2]);
    canvas.rect(Rect::new(2.0, -16.0, 1.0, 14.0), YARD_BARK[1]);
    let crown: Vec<Rect> = (-9..0)
        .map(|row| {
            let y = f64::from(row + 5) / 5.5;
            let wide = round(21.0 * sqrt((1.0 - y * y).max(0.0))) as f32;
            Rect::new(-wide, row as f32 - 15.0, wide * 2.0, 1.0)
        })
        .collect();
    part(canvas, &crown, YARD_LEAF[0]);
    for (i, (x, y)) in [
        (-15.0, -20.0),
        (-6.0, -22.0),
        (4.0, -23.0),
        (12.0, -20.0),
        (-10.0, -18.0),
        (8.0, -18.0),
        (-1.0, -19.0),
        (16.0, -19.0),
        (-18.0, -19.0),
    ]
    .into_iter()
    .enumerate()
    {
        canvas.rect(Rect::new(x, y, 3.0, 1.0), YARD_LEAF[2 - i % 2]);
    }
    for (which, long) in [3.0, 7.0, 4.0, 5.0, 4.0, 7.0, 3.0].into_iter().enumerate() {
        let x = -15.0 + 5.0 * which as f64;
        canvas.rect(Rect::new(x as f32, -14.0, 1.0, long), GOLD.alpha(0.8));
        let sway = round(sin(time * 6.0 - 0.9 * which as f64));
        let at = Vec2::new(x + f64::from(sway), f64::from(long) - 14.0);
        canvas.aside(at, |canvas| bell(canvas, voice(which)));
    }
}

fn bell(canvas: &mut Canvas, color: Rgba) {
    canvas.rect(Rect::new(-3.0, 0.0, 6.0, 5.0), OUTLINE);
    canvas.rect(Rect::new(-2.0, -1.0, 4.0, 1.0), OUTLINE);
    canvas.rect(Rect::new(-1.0, 0.0, 2.0, 1.0), color);
    canvas.rect(Rect::new(-2.0, 1.0, 4.0, 2.0), color);
    canvas.rect(Rect::new(-2.0, 3.0, 4.0, 1.0), color.lerp(OUTLINE, 0.35));
    canvas.rect(Rect::new(-1.0, 1.0, 1.0, 2.0), color.lerp(Rgba::WHITE, 0.5));
    canvas.rect(Rect::new(-1.0, 4.0, 2.0, 1.0), GOLD);
}

/// Цветок-звезда на коротком стебле. Начало координат — его низ.
pub(in crate::theater) fn flower(canvas: &mut Canvas) {
    canvas.rect(Rect::new(-1.0, -5.0, 3.0, 5.0), OUTLINE);
    canvas.rect(Rect::new(0.0, -5.0, 1.0, 5.0), STEM);
    let petals = [
        Rect::new(0.0, -10.0, 1.0, 7.0),
        Rect::new(-3.0, -7.0, 7.0, 1.0),
        Rect::new(-2.0, -9.0, 1.0, 1.0),
        Rect::new(2.0, -9.0, 1.0, 1.0),
        Rect::new(-2.0, -5.0, 1.0, 1.0),
        Rect::new(2.0, -5.0, 1.0, 1.0),
        Rect::new(-1.0, -8.0, 3.0, 3.0),
    ];
    part(canvas, &petals, PETAL[1]);
    canvas.rect(Rect::new(-1.0, -8.0, 3.0, 1.0), PETAL[0]);
    dot(canvas, 0.0, -7.0, GOLD);
}
