//! Котик просыпается, пока игра чего-то ждёт (scripts/ui/waking_cat.gd): спит калачиком, приоткрывает глаз
//! на огонёк, потягивается и зевает, прыгает за огоньком. Сколько он уже проснулся, решает сделанная работа,
//! а не часы, поэтому по котику видно, долго ли ещё.

use super::{
    paint, patch::Embroidery, Brush, Layout, Limbs, Look, Mood, Outfit, Pattern, Pose, Stance,
    Wear, FEET, OUTLINE,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{exp, move_toward, round, sin, Vec2},
    reactions::{draw_face_at, Face},
};
use core::f64::consts::TAU;

/// До какой доли котик спит, приглядывается и потягивается. Дальше он играет.
const SLEEPS: f64 = 0.35;
const PEEKS: f64 = 0.6;
const STRETCHES: f64 = 0.85;
/// На столько он просыпается за секунду, не быстрее: короткое ожидание — тоже сценка, а не рывок.
const PACE: f64 = 0.55;
/// На столько точек выше земли держится огонёк.
const HOVER: f64 = 30.;
/// Высота прыжка за огоньком и сколько прыжков в секунду.
const HOP: f64 = 5.;
const HOPS: f64 = 1.1;
/// Голова лежащего ниже, чем у стоящего.
const LOW: f32 = 14.;

const SHADOW: Rgba = Rgba::rgb(0., 0., 0.).alpha(0.28);
const GLOW: Rgba = Rgba::rgb(1.0, 0.86, 0.42);
const CORE: Rgba = Rgba::rgb(1.0, 0.98, 0.85);
const LETTER: Rgba = Rgba::rgb(0.72, 0.78, 0.95);

/// Просыпающийся котик. Начало его рисунка — земля под лапками.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct WakingCat {
    /// Сколько он уже проснулся, от 0 до 1.
    wake: f64,
    time: f64,
    spark: Vec2,
    left: bool,
}

impl Default for WakingCat {
    fn default() -> Self {
        Self {
            wake: 0.,
            time: 0.,
            spark: Vec2::new(-20., -HOVER),
            left: false,
        }
    }
}

impl WakingCat {
    /// Прошло столько секунд. `done` — сколько сделано, от 0 до 1: котик догоняет и просыпается по порядку,
    /// даже если почти всё готово сразу. `calm` — игрок просил поменьше глитча.
    pub fn step(&mut self, done: f64, calm: bool, seconds: f64) {
        self.time += seconds;
        self.wake = move_toward(self.wake, done.clamp(0., 1.), PACE * seconds);
        let share = 1. - exp(-4. * seconds);
        self.spark = self.spark.lerp(self.lure(calm), share);
        // Пока спит — носом туда же. Проснулся — смотрит за огоньком, но не дёргается, когда тот над головой.
        if self.wake >= PEEKS && self.spark.x().abs() > 4. {
            self.left = self.spark.x < 0.;
        }
    }

    /// Куда летит огонёк: кружит над спящим, садится к носу, взлетает и дразнит.
    fn lure(&self, calm: bool) -> Vec2 {
        let s = self.time * if calm { 0.5 } else { 1. };
        if self.wake < SLEEPS {
            Vec2::new(sin(s * 1.3) * 20., -HOVER + sin(s * 2.9) * 4.)
        } else if self.wake < PEEKS {
            Vec2::new(16. + sin(s * 2.1) * 3., -9. + sin(s * 3.4) * 3.)
        } else if self.wake < STRETCHES {
            Vec2::new(sin(s * 1.7) * 16., -HOVER - 4.)
        } else {
            Vec2::new(sin(s * 1.9) * 15., -HOVER - 4. + sin(s * 4.3) * 3.)
        }
    }

    /// Ещё не встал: спит или только приглядывается.
    fn lies(&self) -> bool {
        self.wake < PEEKS
    }

    /// Прошла ли в круге из `period` секунд первая часть длиной `part`.
    fn is_early(&self, period: f64, part: f64) -> bool {
        self.time % period < part
    }

    /// На сколько точек он сейчас над землёй. «Меньше глитча» — не скачет.
    fn hop(&self, calm: bool) -> f64 {
        if self.wake < STRETCHES || calm {
            0.
        } else {
            sin(self.time * TAU * HOPS).max(0.) * HOP
        }
    }

    pub fn draw(&self, canvas: &mut Canvas, look: Look, sewn: Option<Embroidery<'_>>, calm: bool) {
        let lies = self.lies();
        // Тень лежит на земле и под спящим, и под прыгающим.
        let shadow = if lies {
            Rect::new(-19., 0., 27., 1.)
        } else {
            Rect::new(-7., 0., 14., 1.)
        };
        let mut brush = self.brush(canvas);
        brush.rect(shadow, SHADOW);
        let edge = Rect::new(shadow.x + 2., 1., shadow.w - 4., 1.);
        brush.rect(edge, SHADOW);

        let hop = self.hop(calm);
        let up = Vec2::new(0., -f64::from(FEET) - f64::from(round(hop)));
        canvas.aside(up, |canvas| self.draw_cat(canvas, look, sewn, hop));
        if self.wake < SLEEPS {
            self.draw_letters(canvas);
        }
        self.draw_spark(canvas, calm);
    }

    fn draw_cat(&self, canvas: &mut Canvas, look: Look, sewn: Option<Embroidery<'_>>, hop: f64) {
        let lies = self.lies();
        let layout = if lies {
            self.curled()
        } else {
            self.reaching(hop > 0.5)
        };
        let sewn = sewn.map(|sewn| Embroidery {
            chest: sewn.chest.filter(|_| !lies),
            ..sewn
        });
        paint(
            canvas,
            if lies { undressed(look) } else { look },
            (&layout, &Limbs::default()),
            (self.left, self.time),
            &Mood::default(),
            &Outfit::default(),
            (sewn, None),
        );
        if lies {
            self.draw_flank(canvas, look, layout.torso);
        }
        if let Some(face) = self.face() {
            let head = (layout.head, self.left);
            draw_face_at(canvas, face, head, look.fur(), false);
        }
    }

    fn brush<'a>(&self, canvas: &'a mut Canvas) -> Brush<'a> {
        Brush {
            canvas,
            left: self.left,
            outline: OUTLINE,
        }
    }

    /// Мордочка: спит — щёлочкой глянул на огонёк — во все глаза, моргая, — зевает — рад.
    fn face(&self) -> Option<Face> {
        if self.wake < SLEEPS {
            Some(Face::Blink)
        } else if self.lies() {
            let is_squinting = self.wake < SLEEPS + (PEEKS - SLEEPS) * 0.45;
            if self.is_early(1.7, 0.14) {
                Some(Face::Blink)
            } else {
                is_squinting.then_some(Face::Squint)
            }
        } else if self.wake < STRETCHES {
            Some(if self.is_early(1.4, 0.9) {
                Face::Sing
            } else {
                Face::Blink
            })
        } else {
            self.is_early(2.2, 1.4).then_some(Face::Happy)
        }
    }

    // ---------------------------------------------------------------- Позы

    /// Стоит, лапки не шагают.
    fn standing(&self, air: bool) -> Layout {
        Layout::new(&Pose {
            facing: 1,
            walk: 0.,
            breath: 0.,
            speed: 0.,
            air,
            work: false,
            crouch: false,
            stance: Stance::Free,
        })
    }

    /// Калачиком: голова на лапках, спина позади дышит, кончик хвоста вздрагивает. Голова там же, где у
    /// стоящего, только ниже: узор мордочки кладут от середины котика.
    fn curled(&self) -> Layout {
        let standing = self.standing(false);
        let floor = |x, up: f32, w, h| Rect::new(x, FEET - up, w, h);
        let breath = if sin(self.time * 2.2) > 0. { 1. } else { 0. };
        let is_excited = self.wake >= SLEEPS && sin(self.time * 7.) > 0.;
        let flick = if self.is_early(1.9, 0.25) || is_excited {
            1.
        } else {
            0.
        };
        Layout {
            head: standing.head + LOW,
            // Огонёк пролетел рядом.
            ear: if self.is_early(2.7, 0.16) { 1. } else { 0. },
            shows_chest: false,
            torso: floor(-18., 9. + breath, 14., 9. + breath),
            tail: [
                floor(-21., 3., 4., 3.),
                floor(-23., 6., 3., 4.),
                floor(-23., 9., 2., 3.),
                floor(-22. - flick, 10., 2., 1.),
            ],
            back_leg: floor(-15., 2., 6., 2.),
            back_paw: floor(-11., 2., 4., 2.),
            front_leg: floor(-1., 2., 6., 2.),
            front_paw: floor(5., 2., 4., 2.),
            arm: floor(-5., 2., 3., 2.),
            glove: floor(-2., 2., 3., 2.),
            far_arm: Some(floor(-6., 3., 3., 3.)),
            ..standing
        }
    }

    /// Лапки вверх: потягивается, на вдохе выше, а потом ловит огонёк, выше всего в прыжке.
    fn reaching(&self, air: bool) -> Layout {
        let is_playing = self.wake >= STRETCHES;
        let is_high = if is_playing {
            air
        } else {
            self.is_early(1.4, 0.9)
        };
        let up = if is_high { 1. } else { 0. };
        let standing = self.standing(is_playing && air);
        let top = standing.torso.y;
        Layout {
            arm: Rect::new(9., top - 6. - up, 3., 8. + up),
            glove: Rect::new(9., top - 8. - up, 3., 2.),
            reaches: true,
            far_arm: Some(Rect::new(-11., top - 7. - up, 3., 9. + up)),
            ..standing
        }
    }

    /// Узор окраса на спине: грудка, где он обычно лежит, сейчас под головой.
    fn draw_flank(&self, canvas: &mut Canvas, look: Look, back: Rect) {
        let coat = look.coat();
        let (spots, color): (&[Rect], _) = match coat.pattern {
            Pattern::Spots => (
                &[Rect::new(3., 0., 6., 3.), Rect::new(5., 3., 3., 1.)],
                coat.dark,
            ),
            Pattern::Stripes => (
                &[
                    Rect::new(2., 0., 1., 5.),
                    Rect::new(5., 0., 1., 6.),
                    Rect::new(8., 0., 1., 5.),
                ],
                coat.dark,
            ),
            Pattern::Tuxedo => (&[Rect::new(4., 6., 8., 3.)], coat.light),
            Pattern::Stars => (
                &[
                    Rect::new(3., 2., 1., 1.),
                    Rect::new(7., 4., 1., 1.),
                    Rect::new(10., 1., 1., 1.),
                ],
                coat.light,
            ),
            Pattern::Plain | Pattern::Points => return,
        };
        let mut brush = self.brush(canvas);
        for spot in spots {
            let (x, y) = (spot.x + back.x, spot.y + back.y);
            brush.rect(Rect { x, y, ..*spot }, color);
        }
    }

    // ---------------------------------------------------------------- Сон и огонёк

    /// «Z» над спящим: буквы одна за другой всплывают, растут и тают.
    fn draw_letters(&self, canvas: &mut Canvas) {
        let side = if self.left { -1. } else { 1. };
        for i in 0..2 {
            let age = (self.time * 0.4 + f64::from(i) * 0.5) % 1.;
            let size: i32 = if age < 0.45 { 4 } else { 5 };
            let Vec2 { x, y } = Vec2::new((8. + age * 10.) * side, -17. - age * 17.).rounded();
            let ink = ((1. - age) * 2.5).min(1.) * (age * 6.).min(1.);
            let color = LETTER.alpha(ink);
            let wide = size as f32;
            canvas.rect(Rect::new(x, y, wide, 1.), color);
            for step in 1..size - 1 {
                let step = step as f32;
                canvas.rect(Rect::new(x + wide - 1. - step, y + step, 1., 1.), color);
            }
            canvas.rect(Rect::new(x, y + wide - 1., wide, 1.), color);
        }
    }

    fn draw_spark(&self, canvas: &mut Canvas, calm: bool) {
        let Vec2 { x, y } = self.spark.rounded();
        let beat = if calm {
            0.75
        } else {
            0.7 + 0.3 * sin(self.time * 5.)
        };
        let halo = GLOW.alpha(0.16 * beat);
        for (w, h, color) in [
            (8., 4., halo),
            (4., 8., halo),
            (4., 4., GLOW.alpha(0.6)),
            (2., 2., CORE),
        ] {
            canvas.rect(Rect::new(x - w * 0.5, y - h * 0.5, w, h), color);
        }
    }
}

/// Спят без шарфика и рюкзачка: их надевают, когда встали.
fn undressed(look: Look) -> Look {
    let part = |place: u32, variant: u16| (15 << (4 * place), variant << (4 * place));
    let (pack, nothing) = part(3, 3);
    let bare = look.0 & !pack | nothing;
    if look.wear() != Wear::Scarf {
        return Look(bare);
    }
    let (wear, nothing) = part(2, 2);
    Look(bare & !wear | nothing)
}
