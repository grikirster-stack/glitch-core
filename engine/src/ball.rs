//! Рисунок мячика (`ToyBall._draw`). Как он скачет — в `world/ball.rs`.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    dna::{self, PALETTE},
    math::{cos, sin, Vec2},
    state::State,
};
use core::f64::consts::{FRAC_PI_2, PI};

pub const RADIUS: f64 = 5.;
const RED: Rgba = Rgba::opaque(0xF25C54);
const BLUE: Rgba = Rgba::opaque(0x3D7BE0);
const WHITE: Rgba = Rgba::opaque(0xFFF6E8);
const EDGE: Rgba = Rgba::opaque(0x2A1E24);
/// На светлом мячике белой полосы не видно, она серая.
const GRAY: Rgba = Rgba::opaque(0x8C8794);
const LIGHT: f32 = 0.78;
/// Второго цвета нет — бок того же цвета, но темнее, а у мячика темнее этого — светлее.
const DARK: f32 = 0.25;
const LEATHER: Rgba = Rgba::opaque(0xE8762C);
const SEAM: Rgba = Rgba::opaque(0x3A2420);

/// Какой это мячик.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Skin {
    /// Красный с синим боком.
    #[default]
    Plain,
    /// Главный и второй цвет нашивки того, кто его бросил: номера ниток ателье.
    Patch(u8, u8),
    /// Баскетбольный.
    Basket,
}

impl Skin {
    /// Мячик котика с такой ДНК. Без нашивки он обычный.
    pub fn of(dna: i64) -> Self {
        match dna::clean(dna) {
            0 => Self::Plain,
            dna => Self::Patch(dna::thread(dna, 0), dna::thread(dna, 1)),
        }
    }

    /// Тело, бок и полоса (`ToyBall.colors`).
    fn colors(self) -> [Rgba; 3] {
        let (first, second) = match self {
            Self::Patch(first, second) if first > 0 => (first, second),
            _ => return [RED, BLUE, WHITE],
        };
        let body = PALETTE[usize::from(first)];
        let side = if second == 0 || second == first {
            dna::tones(body)[if body.luminance() < DARK { 1 } else { 4 }]
        } else {
            PALETTE[usize::from(second)]
        };
        let is_light = body.luminance().max(side.luminance()) >= LIGHT;
        [body, side, if is_light { GRAY } else { WHITE }]
    }
}

/// Рисует мячик вокруг точки `at`. `spin` — на сколько он повернулся, пока катился.
pub fn draw(canvas: &mut Canvas, at: Vec2, spin: f64, skin: Skin) {
    let toward = |angle: f64| Vec2::new(cos(angle), sin(angle));
    let (across, along) = (toward(spin), toward(spin + FRAC_PI_2));
    canvas.move_to(at);
    canvas.disk(Vec2::default(), RADIUS + 1., EDGE);
    let glint = if skin == Skin::Basket {
        canvas.disk(Vec2::default(), RADIUS, LEATHER);
        for way in [along, across] {
            canvas.stroke(way * -RADIUS, way * RADIUS, 1., SEAM);
        }
        for side in [-1., 1.] {
            // Шов выгнут к середине.
            let seam = |k: i32| {
                let angle = -0.9 + 0.3 * f64::from(k);
                let away = RADIUS * 1.55 - cos(angle) * RADIUS * 1.05;
                across * (side * away) + along * (sin(angle) * RADIUS * 1.05)
            };
            for k in 0..6 {
                canvas.stroke(seam(k), seam(k + 1), 1., SEAM);
            }
        }
        Rgba::rgb(1., 0.92, 0.8)
    } else {
        let [body, side, stripe] = skin.colors();
        canvas.disk(Vec2::default(), RADIUS, body);
        let edge = |k: i32| toward(spin - FRAC_PI_2 + PI * f64::from(k) / 8.) * RADIUS;
        let half: [Vec2; 9] = core::array::from_fn(|k| edge(k as i32));
        canvas.fan(&half, side);
        canvas.stroke(along * -RADIUS, along * RADIUS, 2., stripe);
        Rgba::WHITE
    };
    canvas.rect(Rect::new(-3., -4., 2., 2.), glint.alpha(0.85));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn patch_paints_the_ball() {
        assert_eq!(Skin::of(0), Skin::Plain);
        let mut patch = [0; 56];
        patch[..5].fill(4);
        patch[5..8].fill(6);
        let dna = dna::of(&patch, 2);
        assert_eq!(Skin::of(dna), Skin::Patch(4, 6));
        assert_eq!(Skin::of(dna).colors()[..2], [PALETTE[4], PALETTE[6]]);

        // Нашивка в один цвет: бок темнее, а у тёмного мячика — светлее.
        let red = Skin::Patch(4, 4).colors();
        assert!(red[1].luminance() < red[0].luminance());
        let black = Skin::Patch(2, 2).colors();
        assert!(black[1].luminance() > black[0].luminance());
        // На белом и на жёлтом мячике полоса серая.
        assert_eq!(
            [Skin::Patch(1, 4), Skin::Patch(4, 6)].map(|skin| skin.colors()[2]),
            [GRAY; 2]
        );
        assert_eq!(red[2], WHITE);
    }
}
