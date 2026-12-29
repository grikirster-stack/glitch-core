//! Котик целиком, со всем, что при нём (`_draw` из scripts/entities/player.gd). Хочет спать —
//! прикрывает веки, а над головой плывут буквы «z». Спящий лежит на боку: это тот же рисунок,
//! повёрнутый на четверть оборота (`_draw_sleepy_eyes` и `_draw_zzz`). Под водой от мордочки идут
//! пузырьки.

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Gesture, Look, Mood, Outfit, Pose},
    catalog::{
        balance::{FATIGUE_TIRED, SLEEP_TIP_TIME},
        Rgba,
    },
    elytra::Elytra,
    hero::{Hero, Nap, SIZE},
    math::{round, sin, Vec2},
    props::{draw_feather, Held},
    reactions::Reactions,
    shadow,
    skis::Ride,
    tilt::Tilt,
};
use core::f64::consts::FRAC_PI_2;

const LASHES: Rgba = Rgba::opaque(0x2A1E24);
const LETTER: Rgba = Rgba::rgb(0.88, 0.92, 1.0);
const BUBBLE: Rgba = Rgba::rgb(0.75, 0.92, 1.0);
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

    /// Как повёрнут рисунок: лежит он на боку, а едет — по склону.
    fn tilt(&self, ride: &Ride, pose: &Pose) -> Tilt {
        if self.lie > 0.0 {
            lying(self.lie, pose.facing.into())
        } else {
            ride.tilt
        }
    }
}

/// Что при котике.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Kit {
    /// На чём он едет и как наклонён.
    pub ride: Ride,
    /// Элитры за спиной.
    pub wings: Option<Elytra>,
    pub held: Option<Held>,
    /// Опускается на пёрышке.
    pub floats: bool,
    /// Голова под водой.
    pub dives: bool,
    /// Чем он отвечает на то, что случилось. `None` — игрок просил поменьше глитча.
    pub reactions: Option<Reactions>,
    /// Копает: из лапки идёт луч.
    pub digs: bool,
}

impl From<Ride> for Kit {
    fn from(ride: Ride) -> Self {
        Self {
            ride,
            wings: None,
            held: None,
            floats: false,
            dives: false,
            reactions: None,
            digs: false,
        }
    }
}

/// Рисует котика вокруг точки `at` вместе с тем, что при нём. Лёжа он ни санок, ни крыльев не
/// показывает. На ровном месте бодрый и с пустыми лапами выходит таким же, как у [`cat::draw`].
pub fn draw(
    canvas: &mut Canvas,
    at: Vec2,
    body: (&Doze, &Kit),
    look: Look,
    drawing: (&Pose, &Mood, &Outfit),
) {
    draw_stitched(canvas, at, body, look, drawing, None, |_, _| {});
}

/// При смене освещения завершаем предыдущий участок уже повёрнутого рисунка.
/// true — участок, который не темнеет ночью.
pub fn draw_stitched(
    canvas: &mut Canvas,
    at: Vec2,
    (doze, kit): (&Doze, &Kit),
    look: Look,
    (pose, mood, outfit): (&Pose, &Mood, &Outfit),
    stitch: Option<cat::patch::Embroidery<'_>>,
    mut finish: impl FnMut(&Canvas, bool),
) {
    let ride = &kit.ride;
    let first = canvas.list.len();
    let lies = doze.lie > 0.0;
    let side = f64::from(pose.facing);
    canvas.move_to(Vec2::default());
    // Верхом, со слипающимися глазками и во сне котику не до мимики. Но звёздочки от удара кружат и у них, а
    // дремоту он прогоняет.
    let is_dizzy = kit.reactions.is_some_and(|reactions| reactions.is_dizzy());
    let tired = doze.tired && !is_dizzy;
    let is_calm = lies || doze.sleeps || tired || ride.has_gear() && !is_dizzy;
    let reactions = kit.reactions.filter(|_| !is_calm);
    if !lies {
        if let Some(wings) = kit.wings {
            wings.draw(canvas, look, pose);
        }
        if let Some(reactions) = &reactions {
            reactions.draw_behind(canvas, look, pose);
        }
        ride.draw_shadow(canvas);
    }
    // Лапки, которые что-то держат или копают, реакция не трогает.
    let has_free_paws = kit.held.is_none() && !kit.floats && !kit.digs && !ride.has_gear();
    let gesture = reactions.filter(|_| has_free_paws);
    let gesture = gesture.map_or(Gesture::None, |reactions| reactions.gesture(pose));
    let sewn = (stitch, None);
    let mut highlights = cat::draw_clothed(canvas, look, pose, mood, outfit, sewn, gesture);
    if let Some(reactions) = &reactions {
        reactions.draw_front(canvas, look, pose, (mood.hurt, outfit.respirator));
        let from = canvas.list.len();
        reactions.draw_signs(canvas, pose);
        highlights.add_sign(from..canvas.list.len());
    }
    if ride.has_gear() && !lies {
        ride.draw_gear(canvas, side);
    } else if let Some(held) = kit.held.filter(|_| !lies) {
        held.draw(canvas, pose);
    }
    if lies || tired {
        draw_lids(canvas, look, pose, doze.lie > 0.5);
    }
    if kit.floats {
        draw_feather(canvas, pose);
    }
    canvas.move_to(at);
    // От радости и испуга он подскакивает, а тень под ним остаётся на земле.
    let hop = reactions.map_or(0., |reactions| reactions.hop());
    let tilt = doze.tilt(ride, pose).lowered(-hop);
    if highlights.is_empty() {
        tilt.apply(canvas, first);
    } else {
        let mut lit = false;
        tilt.apply_with(canvas, first, |canvas, i| {
            let next = highlights.contains(i);
            if next != lit {
                finish(canvas, lit);
                lit = next;
            }
        });
        if lit {
            finish(canvas, true);
        }
    }
    if lies {
        if doze.sleeps && doze.lie >= 1.0 {
            draw_letters(canvas, Vec2::new(-side * 4.0, -2.0), pose, 1.0);
        }
    } else if tired && !doze.sleeps {
        // Устал: время от времени над головой проплывает «z».
        let phase = pose.breath * 0.35 % 1.0;
        if phase < 0.6 {
            let over = Vec2::new(side * 6.0, -18.0 - phase * 10.0);
            draw_letters(canvas, over, pose, 1.0 - phase * 1.4);
        }
    }
    if kit.dives {
        draw_bubbles(canvas, pose);
    }
}

/// Огонёк переклички поверх котика (`NetTeam.RollcallLamp`): зелёный — отозвался. На горке и на боку он
/// остаётся на макушке.
pub fn draw_lamp(
    canvas: &mut Canvas,
    at: Vec2,
    (doze, ride): (&Doze, &Ride),
    pose: &Pose,
    answered: bool,
) {
    let first = canvas.list.len();
    canvas.move_to(Vec2::default());
    cat::draw_lamp(canvas, pose, answered);
    canvas.move_to(at);
    doze.tilt(ride, pose).apply(canvas, first);
}

/// Пузырьки от мордочки вверх, к поверхности бледнеют.
fn draw_bubbles(canvas: &mut Canvas, pose: &Pose) {
    for k in 0..3 {
        let k = f64::from(k);
        let phase = (pose.breath * 0.7 + k * 0.33) % 1.0;
        let sway = f64::from(round(sin(phase * 9.0 + k) * 2.0));
        let at = Vec2::new(f64::from(pose.facing) * 5.0 + sway, -12.0 - phase * 18.0);
        let Vec2 { x, y } = at.rounded();
        canvas.rect(Rect::new(x, y, 2.0, 2.0), BUBBLE.alpha(1.0 - phase));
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
pub fn draw_lids(canvas: &mut Canvas, look: Look, pose: &Pose, closed: bool) {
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

pub fn draw_letter(canvas: &mut Canvas, at: Vec2, side: i32, color: Rgba) {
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
