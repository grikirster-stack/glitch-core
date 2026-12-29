//! Семь голосов ночной линзы: те же звёзды-крестики, рисунки островков и лапа, что в мире.
use super::{answer::Conversation, seat, star};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{song::SCALE, tone, Art},
    math::{cos, sin, Vec2},
    rng::Rng,
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

const GOLD: Rgba = Rgba::opaque(0xffd278);
const MINT: Rgba = Rgba::opaque(0x61f5d2);
const PALE: Rgba = Rgba::opaque(0xb5c9ed);
const PAPER: Rgba = Rgba::opaque(0xfff3d9);
const INK: Rgba = Rgba::opaque(0x0c0d24);
const BRASS: Rgba = Rgba::opaque(0xa16a37);

/// Единая геометрия для рисунка и попадания пальцем (в координатах всего кадра).
#[derive(Clone, Copy)]
pub struct Orbit {
    pub center: Vec2,
    pub radius: f64,
}
impl Orbit {
    pub fn spot(self, i: usize) -> Vec2 {
        (self.center + seat(i) * self.radius).rounded()
    }
    pub fn touch_radius(self) -> f64 {
        (self.radius * 0.37).clamp(25., 54.).min(self.radius * 0.4)
    }
    pub fn hit(self, at: Vec2) -> Option<usize> {
        (0..7).find(|&i| self.spot(i).distance_to(at) <= self.touch_radius())
    }
    fn button(self) -> f64 {
        f64::from(crate::math::floor(self.radius * 0.175))
            .clamp(21., 39.)
            .min(self.touch_radius())
    }
}

pub struct AnswerSky {
    dust: Vec<(Vec2, f64)>,
}
impl Default for AnswerSky {
    fn default() -> Self {
        let mut rng = Rng::new(7381);
        let dust = (0..210)
            .map(|_| {
                let point = Vec2 {
                    x: rng.randf(),
                    y: rng.randf(),
                };
                (point, rng.randf().into())
            })
            .collect();
        Self { dust }
    }
}

/// Как сейчас выглядит один из семи голосов.
#[derive(Clone, Copy, Default)]
pub(super) struct Voice {
    /// Горит, а не ждёт.
    pub bright: bool,
    /// Поют его: над ним стрелка.
    pub expected: bool,
    pub selected: bool,
    pub completed: bool,
    /// На нём рамка крестовины.
    pub cursor: bool,
    /// Насколько он сейчас вспыхнул.
    pub pulse: f64,
}

fn ring(canvas: &mut Canvas, at: Vec2, radius: f64, width: f64, color: Rgba) {
    canvas.arc(at, radius, (0., TAU), 64, width, color);
}

/// Голос на своём месте круга.
pub(super) fn voice(canvas: &mut Canvas, orbit: Orbit, i: usize, voice: Voice) {
    let at = orbit.spot(i);
    let radius = orbit.button();
    let Voice {
        bright,
        expected,
        pulse,
        ..
    } = voice;
    let tone = tone(SCALE[i]);
    if bright {
        canvas.disk(
            at,
            radius + 5. + pulse * 7.,
            tone.alpha(0.16 + 0.14 * pulse),
        );
    }
    canvas.disk(at, radius, INK);
    canvas.disk(
        at,
        radius - 1.,
        tone.alpha(if bright { 0.22 } else { 0.05 }),
    );
    let rim = if bright {
        tone
    } else {
        Rgba::opaque(0x4f5875)
    };
    ring(canvas, at, radius, 2., rim);
    if voice.selected {
        ring(canvas, at, radius + 3., 2., MINT);
    }
    if expected {
        let tip = at.offset(0., -radius - 6.);
        canvas.triangle([tip, tip.offset(-5., -6.), tip.offset(5., -6.)], GOLD);
    }
    if voice.completed {
        star(
            canvas,
            at.offset(0.77 * radius, -0.74 * radius),
            GOLD,
            6.,
            1.,
        );
    }
    if voice.cursor {
        let side = (radius + 6.) as f32;
        canvas.frame(
            Rect::new(at.x - side, at.y - side, 2. * side, 2. * side),
            2.,
            MINT,
        );
    }
}

impl AnswerSky {
    /// Ночь вокруг семи голосов: свечение, звёздная пыль и латунный лимб.
    pub(super) fn backdrop(&self, canvas: &mut Canvas, room: Rect, orbit: Orbit, t: f64) {
        let (mid, r) = (orbit.center, orbit.radius);
        canvas.rect(room, INK);
        for k in 0..18 {
            let f = f64::from(k) / 17.;
            canvas.disk(
                mid,
                r * (1.32 - 0.066 * f64::from(k)),
                Rgba::opaque(0x121530).lerp(Rgba::opaque(0x302957), f),
            );
        }
        for &(dot, z) in &self.dust {
            let at = Vec2 {
                x: room.x + dot.x * room.w,
                y: room.y + dot.y * room.h,
            }
            .rounded();
            let alpha = 0.28 + 0.18 * cos(t * 1.2 + 20. * dot.x()) + 0.35 * z;
            if z > 0.92 {
                star(canvas, at, PAPER, 2., alpha);
            } else {
                let size = if z > 0.55 { 2. } else { 1. };
                canvas.rect(Rect::new(at.x, at.y, size, size), PALE.alpha(alpha));
            }
        }
        let rim = f64::from(crate::math::floor(r * 1.28));
        ring(canvas, mid, rim, 2., BRASS);
        ring(canvas, mid, rim + 6., 1., BRASS);
        for i in 0..84 {
            let dir = Vec2::new(0., -1.).rotated(TAU * f64::from(i) / 84.);
            let len = if i % 12 == 0 { 8. } else { 3. };
            canvas.stroke(mid + dir * rim, mid + dir * (rim - len), 1., GOLD);
        }
        ring(canvas, mid, r, 1., PALE.alpha(0.27));
    }

    pub fn draw(
        &self,
        canvas: &mut Canvas,
        room: Rect,
        orbit: Orbit,
        choir: &Conversation,
        heard: u8,
        art: &Art,
        time: f64,
        calm: bool,
    ) {
        let t = if calm { 0. } else { time };
        let hands = if calm { 0. } else { choir.pulse };
        let (mid, r) = (orbit.center, orbit.radius);
        self.backdrop(canvas, room, orbit, t);
        for (i, mask) in SCALE.into_iter().enumerate() {
            let at = orbit.spot(i);
            if choir.completed >> i & 1 != 0 || choir.expected == Some(i) {
                canvas.stroke(mid, at, 2., tone(mask).alpha(0.54));
                if choir.expected == Some(i) {
                    star(canvas, mid.lerp(at, 0.2 + 0.6 * (t % 1.)), PAPER, 4., 1.);
                }
            }
        }
        let size = f64::from(crate::math::floor(r * 0.76)).min(146.);
        let center = mid.offset(0., f64::from(crate::math::round(3. * sin(t * 1.9))));
        let color = choir.selected.map_or(GOLD, |i| tone(SCALE[i]));
        for k in 0..5 {
            canvas.disk(
                mid,
                size * (0.74 - 0.1 * f64::from(k) + 0.09 * hands),
                color.lightened(0.4).alpha(0.05),
            );
        }
        if let Some(shape) = choir.shape.filter(|_| !choir.waving) {
            let picture = art.icon(shape, SCALE[choir.selected.unwrap()]);
            let src = Rect::new(0., 0., picture.width as f32, picture.height as f32);
            let zoom = f64::from(crate::math::floor(size / 32.)).max(1.) as f32;
            let (w, h) = (src.w * zoom, src.h * zoom);
            let to = Rect::new(
                crate::math::round(f64::from(center.x - w / 2.)) as f32,
                crate::math::round(f64::from(center.y - h / 2.)) as f32,
                w,
                h,
            );
            let tint = if choir.expected.is_some() {
                Rgba::rgb(0.62, 0.62, 0.78)
            } else {
                Rgba::WHITE
            };
            canvas.region(picture, to, src, tint);
            if choir.expected.is_none() {
                for i in 0..5 {
                    let dir = Vec2::new(0., -1.).rotated(t * 0.2 + TAU * f64::from(i) / 5.);
                    star(
                        canvas,
                        center + dir * (0.55 * size),
                        GOLD,
                        3. + 4. * hands,
                        1.,
                    );
                }
            }
        } else {
            let palm = art.palm();
            let turn = if choir.waving { sin(t * 5.) * 0.32 } else { 0. };
            let corners = [(-1., -1.), (1., -1.), (1., 1.), (-1., 1.)]
                .map(|(x, y)| center + Vec2::new(x * size * 0.41, y * size * 0.5).rotated(turn));
            canvas.turned(
                palm,
                corners,
                Rect::new(0., 0., palm.width as f32, palm.height as f32),
                Rgba::WHITE,
            );
            star(
                canvas,
                center + Vec2::new(0., -size * 0.05).rotated(turn),
                color.lightened(0.4),
                size * 0.14,
                1.,
            );
        }
        for i in 0..SCALE.len() {
            let expected = choir.expected == Some(i);
            voice(
                canvas,
                orbit,
                i,
                Voice {
                    bright: heard >> i & 1 != 0 || expected,
                    expected,
                    selected: choir.selected == Some(i),
                    completed: choir.completed >> i & 1 != 0,
                    cursor: choir.cursor == Some(i),
                    pulse: if choir.sounding == Some(i) { hands } else { 0. },
                },
            );
        }
    }
}
