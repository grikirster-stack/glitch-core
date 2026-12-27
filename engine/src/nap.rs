//! Как котик выглядит, когда хочет спать и когда спит: веки, буквы «z» над головой, а лежит он
//! на боку, тем же рисунком, повёрнутым на четверть оборота (`_draw`, `_draw_sleepy_eyes`
//! и `_draw_zzz` из scripts/entities/player.gd).

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Look, Mood, Outfit, Pose},
    catalog::{
        balance::{FATIGUE_TIRED, SLEEP_TIP_TIME},
        Rgba,
    },
    elytra::Elytra,
    hero::{Hero, Nap, SIZE},
    math::{round, Vec2},
    shadow,
    skis::Ride,
    tilt::Tilt,
};
use core::f64::consts::FRAC_PI_2;

const LASHES: Rgba = Rgba::opaque(0x2A1E24);
const LETTER: Rgba = Rgba::rgb(0.88, 0.92, 1.0);
/// Лёжа котик опускается к земле на столько точек.
const SINKS: f64 = 5.0;

/// Стоит котик или лежит.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Doze {
    /// 0 — стоит, 1 — лежит на боку.
    pub lie: f64,
    pub sleeps: bool,
    /// Глазки слипаются.
    pub tired: bool,
}

impl Doze {
    /// Зовём после каждого шага героя. С ног котик валится за [`SLEEP_TIP_TIME`] и так же
    /// встаёт, а на лежанку ложится сразу. Проснулся дома — он уже на ногах.
    pub fn step(&mut self, hero: &Hero, dt: f64) {
        let step = dt / SLEEP_TIP_TIME;
        self.lie = match hero.nap {
            _ if hero.is_dead() => 0.0,
            Some(Nap::Bed) => 1.0,
            Some(Nap::Floor) => (self.lie + step).min(1.0),
            None => (self.lie - step).max(0.0),
        };
        self.sleeps = hero.nap.is_some();
        self.tired = hero.fatigue >= FATIGUE_TIRED;
    }

    /// Ширина тени: лежащий котик длиннее.
    pub fn shadow(&self) -> f64 {
        let wide = shadow::CAT + (SIZE.y() + 2.0 - shadow::CAT) * self.lie;
        f64::from(round(wide * 0.5)) * 2.0
    }
}

/// Рисует котика вокруг точки `at` вместе с тем, на чём он едет, и с элитрами за спиной. Лёжа он
/// их не показывает. На ровном месте бодрый выходит таким же, как у [`cat::draw`].
pub fn draw(
    canvas: &mut Canvas,
    at: Vec2,
    (doze, ride, wings): (&Doze, &Ride, Option<Elytra>),
    look: Look,
    (pose, mood, outfit): (&Pose, &Mood, &Outfit),
) {
    let first = canvas.list.len();
    let lies = doze.lie > 0.0;
    let side = f64::from(pose.facing);
    canvas.move_to(Vec2::default());
    if !lies {
        if let Some(wings) = wings {
            wings.draw(canvas, look, pose);
        }
        ride.draw_shadow(canvas);
    }
    cat::draw(canvas, look, pose, mood, outfit);
    if !lies {
        ride.draw_gear(canvas, side);
    }
    if lies || doze.tired {
        draw_lids(canvas, look, pose, doze.lie > 0.5);
    }
    canvas.move_to(at);
    let tilt = if lies {
        lying(doze.lie, side)
    } else {
        ride.tilt
    };
    tilt.apply(canvas, first);
    if lies {
        if doze.sleeps && doze.lie >= 1.0 {
            draw_letters(canvas, Vec2::new(-side * 4.0, -2.0), pose, 1.0);
        }
    } else if doze.tired && !doze.sleeps {
        // Устал: время от времени над головой проплывает «z».
        let phase = pose.breath * 0.35 % 1.0;
        if phase < 0.6 {
            let over = Vec2::new(side * 6.0, -18.0 - phase * 10.0);
            draw_letters(canvas, over, pose, 1.0 - phase * 1.4);
        }
    }
}

/// Валится на бок: на полпути повёрнут и опущен наполовину.
fn lying(lie: f64, side: f64) -> Tilt {
    let share = lie * lie * (3.0 - 2.0 * lie);
    let turn = if share == 1.0 {
        Tilt::quarter(side)
    } else {
        Tilt::by(side * share * FRAC_PI_2)
    };
    turn.lowered(round(SINKS * share).into())
}

/// Спит — глаза закрыты: шерсть и тёмная чёрточка. Устал — веки опущены наполовину.
fn draw_lids(canvas: &mut Canvas, look: Look, pose: &Pose, closed: bool) {
    for eye in cat::eyes(pose) {
        let lid = if closed { eye.h } else { eye.h * 0.5 };
        let lash = if closed { lid - 1.0 } else { lid };
        canvas.rect(Rect { h: lid, ..eye }, look.fur());
        canvas.rect(Rect::new(eye.x, eye.y + lash, eye.w, 1.0), LASHES);
    }
}

/// «z» над уставшим, «z Z» над спящим.
fn draw_letters(canvas: &mut Canvas, at: Vec2, pose: &Pose, alpha: f64) {
    let time = pose.breath * 0.5 % 2.0;
    let small = at + Vec2::new(0.0, -time * 4.0);
    draw_letter(canvas, small, 4, LETTER.alpha(alpha.clamp(0.0, 1.0)));
    if alpha >= 1.0 {
        let large = at + Vec2::new(-f64::from(pose.facing) * 7.0, -9.0 - time * 4.0);
        draw_letter(canvas, large, 5, LETTER.alpha(1.0 - time * 0.35));
    }
}

fn draw_letter(canvas: &mut Canvas, at: Vec2, side: i32, color: Rgba) {
    let Vec2 { x, y } = at.rounded();
    let mut dots = |right: i32, down: i32, wide: i32| {
        let dots = Rect::new(x + right as f32, y + down as f32, wide as f32, 1.0);
        canvas.rect(dots, color);
    };
    dots(0, 0, side);
    for row in 1..side - 1 {
        dots(side - 1 - row, row, 1);
    }
    dots(0, side - 1, side);
}
