//! Короткие реакции котика на то, что случилось: шёрстка дыбом от импульса, звёздочки от удара,
//! капли после купания, ноты у пианино и сердечко за рыбку. А когда ничего не случилось, он моргает
//! (scripts/core/cat_reactions.gd, cat_static.gd и cat_mood.gd). Отсчёт идёт на экране: на правила
//! игры он не влияет, и в сохранении его нет.

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Look, Pose, EYE, HURT, OUTLINE, PINK},
    catalog::Rgba,
    hero::Hero,
    math::{cos, floor, round, sin, Vec2},
};
use core::f64::consts::{PI, TAU};

/// Сколько секунд длится каждая.
const CHARGE: f64 = 0.88;
const DIZZY: f64 = 0.84;
const WET: f64 = 1.30;
const MUSIC: f64 = 0.93;
const JOY: f64 = 1.05;
/// Кто пробыл в воде меньше, выходит сухим.
const SOAKS: f64 = 0.15;
/// Без повода котик моргает раз в столько секунд, и вот на сколько.
const BLINKS: f64 = 3.4;
const BLINK: f64 = 0.11;

const GOLD: Rgba = Rgba::opaque(0xFFE45C);
const ICE: Rgba = Rgba::opaque(0x87DFFF);
const LOVE: Rgba = Rgba::opaque(0xFF8597);
const SPECK: Rgba = Rgba::opaque(0xFFE7A0);
const DROP: Rgba = Rgba::opaque(0x5099D2);
const DROP_HI: Rgba = Rgba::opaque(0xC8F0FF);

const STAR: [&str; 5] = ["...#...", "..###..", "#######", ".#####.", ".##.##."];
const NOTE: [&str; 6] = ["..###", "..#.#", "..#..", ".##..", "###..", ".#..."];
const HEART: [&str; 6] = [
    ".##.##.", "#######", "#######", ".#####.", "..###..", "...#...",
];

/// Корень прядки и куда она торчит, лицом вправо. Первые [`CHEEKS`] растут от верха головы,
/// остальные от верха тела. Макушка свободна для ушек и шапок.
const TUFTS: [[f32; 4]; 8] = [
    [-7., 3., -1., -1.],
    [6., 3., 1., -1.],
    [-7., 7., -1., 0.],
    [7., 7., 1., 0.],
    [-9., 2., -1., 0.],
    [-8., 4., -1., 1.],
    [-4., 8., -1., 1.],
    [3., 8., 1., 1.],
];
const CHEEKS: usize = 4;

/// Что у котика на мордочке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Face {
    Blink,
    Happy,
    /// Глаза круглые, рот приоткрыт.
    Wow,
    /// Зажмурился от удара.
    Squint,
    Shine,
    Sing,
}

/// Сколько секунд ещё длится каждая реакция и сколько котик уже в воде.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Reactions {
    charge: f64,
    stars: f64,
    wet: f64,
    music: f64,
    joy: f64,
    bath: f64,
}

impl Reactions {
    /// Зовём после каждого шага героя. `swims` — вокруг него вода, `calm` — игрок просил поменьше
    /// глитча. Спящему и зверю из котла реагировать нечем.
    pub fn step(&mut self, hero: &Hero, swims: bool, calm: bool, dt: f64) {
        if calm || hero.is_dead() || hero.nap.is_some() || hero.is_transformed() {
            *self = Self::default();
            return;
        }
        let feats = &hero.feats;
        if feats.pulsed {
            self.charge = CHARGE;
        }
        if feats.struck {
            self.stars = DIZZY;
        }
        if feats.sang {
            (self.music, self.joy) = (MUSIC, 0.);
        }
        if feats.fished {
            (self.music, self.joy) = (0., JOY);
        }
        for left in [
            &mut self.charge,
            &mut self.stars,
            &mut self.music,
            &mut self.joy,
            &mut self.wet,
        ] {
            *left = (*left - dt).max(0.);
        }
        if swims {
            self.bath += dt;
            self.wet = 0.;
        } else {
            if self.bath >= SOAKS {
                self.wet = WET;
            }
            self.bath = 0.;
        }
    }

    fn face(&self) -> Option<Face> {
        Some(if self.stars > 0. {
            Face::Squint
        } else if self.charge > 0.28 {
            Face::Wow
        } else if self.music > 0.54 {
            Face::Sing
        } else if self.music > 0. {
            Face::Happy
        } else if self.joy > 0.5 {
            Face::Shine
        } else if self.joy > 0. {
            Face::Happy
        } else if self.wet > WET - 0.29 {
            Face::Blink
        } else {
            return None;
        })
    }

    /// Насколько шёрстка дыбом, от нуля до единицы.
    fn puff(&self) -> f64 {
        let share = (self.charge / 0.64).clamp(0., 1.);
        share * share * (3. - 2. * share)
    }

    /// Прядки за котиком. Рисуем до него.
    pub(crate) fn draw_behind(&self, canvas: &mut Canvas, look: Look, pose: &Pose) {
        let puff = self.puff();
        if puff < 0.375 {
            return;
        }
        let tops = cat::tops(pose);
        let left = pose.facing < 0;
        let tick = floor((CHARGE - self.charge) * 12.);
        for (i, [x, y, dx, dy]) in (0..).zip(TUFTS) {
            // На каждом такте чуть длиннее только часть прядок.
            let long = if (tick + i * 3) % 5 < 2 { 4. } else { 3. };
            let length = round(puff * long) as f32;
            if length < 2. {
                continue;
            }
            let (x, dx) = if left { (-x - 1., -dx) } else { (x, dx) };
            let y = y + top_of(tops, i as usize);
            // Две ступеньки с общим контуром и острым кончиком.
            let from = if dx > 0. { x } else { x - length + 2. };
            let root = Rect::new(from, y, length - 1., 2.);
            let tip = Rect::new(x + dx * (length - 1.), y + dy, 1., 1.);
            canvas.rect(root.grow(1.), OUTLINE);
            canvas.rect(tip.grow(1.), OUTLINE);
            canvas.rect(root, look.fur());
            canvas.rect(tip, look.fur());
        }
    }

    /// Мордочка, капли, искры и значки поверх котика. `hurt` — его краснота после ушиба, `masked` —
    /// он в респираторе, и видны одни глаза.
    pub(crate) fn draw_front(
        &self,
        canvas: &mut Canvas,
        look: Look,
        pose: &Pose,
        (hurt, masked): (f64, bool),
    ) {
        // У каждого котика моргание начинается в свой миг.
        let shift = 0.33 * f64::from(look.0 % 9);
        let blinks = (pose.breath + shift) % BLINKS < BLINK && pose.breath > 0.2;
        if let Some(face) = self.face().or(blinks.then_some(Face::Blink)) {
            let fur = look.fur().lerp(HURT, hurt * 0.6);
            draw_face(canvas, face, pose, fur, masked);
        }
        let side = f64::from(pose.facing);
        if self.wet > 0. {
            draw_drops(canvas, side, WET - self.wet);
        }
        if self.charge > 0. {
            self.draw_crackle(canvas, pose);
        }
        if self.stars > 0. {
            let age = DIZZY - self.stars;
            for i in 0..3 {
                let turn = age * TAU * 1.1 + TAU * f64::from(i) / 3.;
                let at = Vec2::new(cos(turn) * 10., -26. + sin(turn) * 3.);
                draw_sign(canvas, &STAR, at, GOLD, self.stars * 5.);
            }
        } else if self.music > 0. {
            for (i, color) in [GOLD, ICE].into_iter().enumerate() {
                let share = (MUSIC - self.music - i as f64 * 0.22) / 0.71;
                if (0. ..1.).contains(&share) {
                    let x = side * (11. + 5. * sin(share * PI) + share * 4.);
                    let at = Vec2::new(x, -6. - share * 24.);
                    draw_sign(canvas, &NOTE, at, color, (1. - share) * 4.);
                }
            }
        } else if self.joy > 0. {
            let share = 1. - self.joy / JOY;
            let y = -22. - 11. * share - 3. * sin(PI * share);
            draw_sign(canvas, &HEART, Vec2::new(side * 6., y), LOVE, self.joy * 4.);
        }
    }

    /// Искры на кончиках прядок: на пике две с разных сторон, потом одна и та гаснет.
    fn draw_crackle(&self, canvas: &mut Canvas, pose: &Pose) {
        let puff = self.puff();
        if puff <= 0.3 {
            return;
        }
        let tops = cat::tops(pose);
        let tick = floor((CHARGE - self.charge) * 14.) as usize;
        let cheek = tick % CHEEKS;
        let flank = if cheek % 2 == 0 { 7 } else { 4 + tick % 3 };
        let glow = SPECK.alpha((puff * 1.6).min(1.));
        let count = if puff > 0.65 { 2 } else { 1 };
        for i in [cheek, flank].into_iter().take(count) {
            let [x, y, dx, dy] = TUFTS[i];
            let x = x + dx * round(4. + 2. * puff) as f32;
            let x = if pose.facing < 0 { -x - 1. } else { x };
            let y = top_of(tops, i) + y + dy * 2.;
            canvas.rect(Rect::new(x - 1., y, 3., 1.), glow);
            canvas.rect(Rect::new(x, y - 1., 1., 3.), glow);
            canvas.rect(Rect::new(x, y, 1., 1.), Rgba::WHITE);
        }
    }
}

/// От чего отмеряна прядка: от верха головы или от верха тела.
fn top_of((head, body): (f32, f32), tuft: usize) -> f32 {
    if tuft < CHEEKS {
        head
    } else {
        body
    }
}

/// Мимика поверх мордочки. На лоб не заходим: там шапка, усики и очки.
fn draw_face(canvas: &mut Canvas, face: Face, pose: &Pose, fur: Rgba, masked: bool) {
    let mut dot = |x: f32, y: f32, w: f32, h: f32, color| {
        let x = if pose.facing < 0 { -(x + w) } else { x };
        canvas.rect(Rect::new(x, y, w, h), color);
    };
    // У чёрных котиков сомкнутые веки видны светлой кромкой.
    let light = 0.2126 * fur.r + 0.7152 * fur.g + 0.0722 * fur.b;
    let lid = if light < 0.1 {
        fur.lightened(0.65)
    } else {
        EYE
    };
    let (head, _) = cat::tops(pose);
    for (eye, is_near) in cat::eyes_under(head).into_iter().zip([false, true]) {
        let Rect { x, y, .. } = eye;
        let w = eye.w + 1.;
        // Верх фильтра прячет нижний ряд ближнего глаза.
        let h = if masked && is_near { eye.h - 1. } else { eye.h };
        match face {
            Face::Blink | Face::Happy | Face::Sing => {
                let (edge, middle) = if face == Face::Blink {
                    (y + 1., y + 2.)
                } else {
                    (y + 2., y + 1.)
                };
                dot(x, y, eye.w, h, fur);
                dot(x, edge, 1., 1., lid);
                dot(x + 1., middle, w - 2., 1., lid);
                dot(x + w - 1., edge, 1., 1., lid);
            }
            Face::Wow => {
                dot(x, y, w, h, EYE);
                dot(x - 1., y + 1., w + 2., h - 2., EYE);
                dot(x, y + 1., w, h - 2., Rgba::WHITE);
                dot(x + w - 2., y + 1., 1., h - 2., EYE);
            }
            Face::Squint => {
                // Из-под века выглядывает родная радужка.
                dot(x, y, eye.w, 2., fur);
                dot(x, y + 2., w, 1., lid);
            }
            Face::Shine => {
                dot(x, y, w, h, EYE);
                dot(x, y, 2., 2., Rgba::WHITE);
                dot(x + w - 1., y + h - 1., 1., 1., Rgba::WHITE);
            }
        }
    }
    if masked {
        return;
    }
    let Rect { x, y, .. } = cat::mouth_under(head);
    match face {
        Face::Happy | Face::Shine => {
            dot(-3., y - 1., 2., 1., PINK);
            dot(2., y - 1., 2., 1., PINK);
            dot(x - 2., y - 1., 1., 1., EYE);
            dot(x - 1., y, 2., 1., EYE);
        }
        Face::Wow => dot(x - 1., y - 1., 2., 2., EYE),
        Face::Sing => {
            dot(x - 2., y - 1., 3., 3., EYE);
            dot(x - 1., y + 1., 2., 1., PINK);
        }
        Face::Blink | Face::Squint => {}
    }
}

/// Дорожка из пяти капель: сначала разлетаются в стороны, потом падают.
fn draw_drops(canvas: &mut Canvas, side: f64, age: f64) {
    for i in 0..5 {
        let share = (age - 0.13 * f64::from(i)) / 0.78;
        if !(0. ..1.).contains(&share) {
            continue;
        }
        let side = if i % 2 == 0 { side } else { -side };
        let x = side * (6. + share * f64::from(10 - i));
        let y = -7. + f64::from(i % 3) + 31. * share * share - 12. * share;
        let Vec2 { x, y } = Vec2::new(x, y).rounded();
        canvas.rect(Rect::new(x, y, 2., 2.), DROP);
        canvas.rect(Rect::new(x, y - 1., 1., 2.), DROP_HI);
    }
}

/// Значок с контуром в точку: он виден и на снегу, и над лавой.
fn draw_sign(canvas: &mut Canvas, rows: &[&str], at: Vec2, color: Rgba, opacity: f64) {
    let alpha = opacity.clamp(0., 1.);
    let half = Vec2::new(rows[0].len() as f64 * 0.5, rows.len() as f64 * 0.5);
    let corner = (at - half).rounded();
    for (border, color) in [(1., OUTLINE), (0., color)] {
        for (y, row) in (0..).zip(rows) {
            let mut x = 0;
            for run in row.as_bytes().chunk_by(|a, b| a == b) {
                if run[0] == b'#' {
                    let run = Rect::new(x as f32, y as f32, run.len() as f32, 1.);
                    canvas.rect(run.moved(corner).grow(border), color.alpha(alpha));
                }
                x += run.len();
            }
        }
    }
}
