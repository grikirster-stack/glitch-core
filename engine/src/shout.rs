//! Рисунок голоса смеси: волны рыка из пасти тирекса (`TrexRoar._draw`), искры и снежинки чиха
//! (`MixSneeze._draw`). Что голос делает с миром — в `world/voice.rs`.

use crate::{
    canvas::{Canvas, Rect},
    catalog::{balance::SNEEZE_R, Rgba},
    hero::Voice,
    math::{cos, pow, round, sin, Vec2},
    rng::Rng,
};
use alloc::vec::Vec;
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Волны рыка. Того же цвета и кольцо импульса у тёплых голосов.
pub const WAVE: Rgba = c(0xFFD27A);
const SPARKS: [Rgba; 4] = [c(0xFFF1A8), c(0xFFC23F), c(0xFF8A2B), c(0xE8452C)];
const FLAKES: [Rgba; 4] = [c(0xFFFFFF), c(0xDDF6FF), c(0x9FE0FF), c(0x6FB8F0)];
const PUFFS: usize = 44;
/// Чих вылетает конусом: столько радиан вверх и вниз и не ближе стольких пикселей.
const CONE: f32 = 0.42;
const NEAR: f32 = 24.;
/// Слово над головой гаснет за столько секунд.
const FADE: f64 = 0.25;

/// Искра или снежинка: куда летит, как далеко и какой стороны.
struct Puff {
    turn: f64,
    far: f64,
    side: f64,
    color: Rgba,
}

/// Рык или чих, пока его видно.
pub struct Shout {
    /// Середина тела того, кто кричит.
    pub at: Vec2,
    /// Куда смотрит мордочка: 1 — вправо, −1 — влево.
    side: f64,
    voice: Voice,
    pub(crate) left: f64,
    puffs: Vec<Puff>,
}

/// Слово над головой: «РРРЫ!» или «АПЧХИ!».
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Word {
    pub text: &'static str,
    /// Насколько строка поднялась над серединой тела и насколько выросла, от нуля до единицы.
    pub up: f64,
    pub grown: f64,
    pub color: Rgba,
    pub edge: Rgba,
}

impl Shout {
    pub(crate) fn new(at: Vec2, facing: i32, voice: Voice, dice: &mut Rng) -> Self {
        let (count, colors) = match voice {
            Voice::Roar => (0, SPARKS),
            Voice::Fire => (PUFFS, SPARKS),
            Voice::Ice => (PUFFS, FLAKES),
        };
        let puffs = (0..count).map(|_| Puff {
            turn: dice.between(-CONE, CONE).into(),
            far: dice.between(NEAR, SNEEZE_R as f32).into(),
            side: dice.int(2, 5).into(),
            color: colors[dice.pick(colors.len())],
        });
        Self {
            at,
            side: facing.into(),
            voice,
            left: voice.seconds(),
            puffs: puffs.collect(),
        }
    }

    /// Какая доля уже прошла.
    fn share(&self) -> f64 {
        1. - self.left / self.voice.seconds()
    }

    /// Рисует вокруг середины тела.
    pub fn draw(&self, canvas: &mut Canvas) {
        match self.voice {
            Voice::Roar => self.draw_waves(canvas),
            Voice::Fire | Voice::Ice => self.draw_puffs(canvas),
        }
    }

    fn draw_waves(&self, canvas: &mut Canvas) {
        let mouth = Vec2::new(9. * self.side, -8.);
        let middle = if self.side > 0. { 0. } else { PI };
        for i in 0..3 {
            let part = self.share() * 1.5 - 0.22 * f64::from(i);
            if part <= 0. || part >= 1. {
                continue;
            }
            let color = WAVE.alpha(0.9 * (1. - part));
            let span = (middle - 0.62, middle + 0.62);
            canvas.arc(mouth, 8. + 50. * part, span, 14, 2., color);
        }
    }

    /// Вылетают разом, потом повисают: искры поднимаются, снежинки падают.
    fn draw_puffs(&self, canvas: &mut Canvas) {
        let share = self.share();
        let mouth = Vec2::new(9. * self.side, -5.);
        let fly = 1. - pow(1. - share, 3.);
        let drift = if self.voice == Voice::Fire { -14. } else { 16. };
        for puff in &self.puffs {
            let mut way = Vec2::new(cos(puff.turn) * self.side, sin(puff.turn)) * puff.far * fly;
            way.y = (way.y() + drift * share * share) as f32;
            let side = f64::from(round(puff.side * (1. - 0.6 * share))).max(1.) as f32;
            let Vec2 { x, y } = (mouth + way).rounded();
            let color = puff.color.alpha(1. - share * share);
            canvas.rect(Rect::new(x, y, side, side), color);
            if self.voice == Voice::Ice && side >= 2. {
                // Хлопья — крестиком.
                canvas.rect(Rect::new(x - 1., y, side + 2., 1.), color);
                canvas.rect(Rect::new(x, y - 1., 1., side + 2.), color);
            }
        }
    }

    /// Слово над головой вырастает и держится, пока звучит голос, потом гаснет.
    pub fn word(&self) -> Word {
        let share = self.share();
        let (text, rate, color, edge) = match self.voice {
            Voice::Roar => ("РРРЫ!", 5., c(0xFFF3C4), c(0x4A2410)),
            Voice::Fire => ("АПЧХИ!", 6., SPARKS[0], c(0x5A1D0E)),
            Voice::Ice => ("АПЧХИ!", 6., FLAKES[0], c(0x1E3A66)),
        };
        let alpha = (self.left / FADE).clamp(0., 1.);
        Word {
            text,
            up: 26. + 5. * share,
            grown: (share * rate).min(1.),
            color: color.alpha(alpha),
            edge: edge.alpha(alpha),
        }
    }
}
