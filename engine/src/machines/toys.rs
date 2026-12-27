//! Игрушки, канатка, памятник и взрывчатка.

use super::Pen;
use crate::{
    art::pal::{BED as SOOT, BIO, FRAME, HAZARD, METAL, METAL_D, METAL_HI, SCREEN, WOOD, WOOD_D},
    canvas::Rect,
    catalog::{
        balance::{BOMB_FUSE, DYNAMITE_FUSE},
        Rgba,
    },
    math::{sin, Vec2},
    pixels::Image,
    rng::Rng,
};
use alloc::rc::Rc;

const PAPER: Rgba = Rgba::opaque(0xF2F6FB);
const PAPER_D: Rgba = Rgba::opaque(0xB9C4D2);
const RIM: Rgba = Rgba::opaque(0xE8762C);
const STEEL: Rgba = Rgba::opaque(0x7E8CA4);
const POLE: Rgba = Rgba::opaque(0x8C96A4);
const POLE_D: Rgba = Rgba::opaque(0x5E6876);
const NIGHT: Rgba = Rgba::opaque(0x1B2330);
const EDGE: Rgba = Rgba::opaque(0x3A4658);
const YELLOW: Rgba = Rgba::opaque(0xFFD86E);
const MINT: Rgba = Rgba::opaque(0x7FE6D2);
const GLASS: Rgba = Rgba::opaque(0xBFE6F5);
const AWNING: Rgba = Rgba::opaque(0xC0392B);
const STONE: Rgba = Rgba::opaque(0x8E8A98);
const STONE_D: Rgba = Rgba::opaque(0x5C5868);
const STONE_HI: Rgba = Rgba::opaque(0xB9B5C4);
const GOLD: Rgba = Rgba::opaque(0xE0A020);
const GOLD_D: Rgba = Rgba::opaque(0x8A5A10);

/// Табличка с отсчётом над горящим зарядом.
pub(super) const COUNTDOWN: Rect = Rect::new(-5., -25., 10., 14.);

fn lerp(from: f64, to: f64, share: f64) -> f64 {
    from + (to - from) * share
}

impl Pen<'_> {
    /// Ворота для мячика. `left` — открыты влево.
    pub fn goal(&mut self, left: bool) {
        const NET: Rgba = Rgba::rgb(0.72, 0.80, 0.90).alpha(0.55);
        let side = if left { -1. } else { 1. };
        let (post, back) = (side * 6., side * -16.);
        let (top, floor) = (-40., 8.);
        for row in 0..10 {
            // Сетка уходит от перекладины назад и вниз.
            let k = f64::from(row) / 9.;
            let y = lerp(top + 2., floor - 1., k);
            let end = lerp(post - side * 6., back, k);
            self.canvas
                .stroke(Vec2::new(post, y), Vec2::new(end, y), 1., NET);
        }
        for column in 0..6 {
            let k = f64::from(column) / 5.;
            let from = Vec2::new(lerp(post, post - side * 6., k), top + 2.);
            let to = Vec2::new(lerp(post, back, k), floor - 1.);
            self.canvas.stroke(from, to, 1., NET);
        }
        let bar = post.min(post - side * 6.) - 1.;
        self.rect(bar, top, 8., 2., PAPER);
        self.rect(bar, top + 2., 8., 1., PAPER_D);
        self.rect(post - 1., top, 2., 48., PAPER);
        let shade = if left { post - 1. } else { post };
        self.rect(shade, top + 2., 1., 46., PAPER_D);
    }

    pub(super) fn goal_icon(&mut self) {
        const NET: Rgba = Rgba::opaque(0x9FB4C8);
        for row in 0..5 {
            let row = f64::from(row);
            let y = -4. + row * 3.;
            let end = Vec2::new(-1. - row * 1.4, y);
            self.canvas.stroke(Vec2::new(5., y), end, 1., NET);
        }
        for column in 0..4 {
            let k = f64::from(column);
            let (from, to) = (Vec2::new(4. - k * 2., -5.), Vec2::new(4. - k * 3.6, 8.));
            self.canvas.stroke(from, to, 1., NET);
        }
        self.parts(&[
            (PAPER, [-2, -7, 9, 2]),
            (PAPER, [5, -7, 2, 15]),
            (PAPER_D, [6, -5, 1, 13]),
        ]);
    }

    /// Баскетбольное кольцо. `swish` — сетка колышется после попадания, 1 → 0.
    pub fn hoop(&mut self, left: bool, swish: f64) {
        const NET: Rgba = Rgba::rgb(0.86, 0.91, 0.97).alpha(0.8);
        let side = if left { -1. } else { 1. };
        let near = i8::from(left);
        self.parts(&[
            (POLE, [-1, -52, 2, 60]),
            (POLE_D, [-near, -52, 1, 60]),
            (POLE_D, [-4, 6, 8, 2]),
        ]);
        let board = 1 - 4 * near;
        let face = board + 1 - near;
        self.parts(&[
            (PAPER, [board, -56, 2, 24]),
            (PAPER_D, [face, -56, 1, 24]),
            (RIM, [face, -47, 1, 8]),
        ]);
        let (from, to) = (side * 3., side * 22.);
        let sway = sin(swish * 26.) * 2. * swish;
        for k in 0..5 {
            let k = f64::from(k) / 4.;
            let top = Vec2::new(lerp(from, to, k), -37.);
            let low = lerp(from + side * 3., to - side * 3., k) + sway;
            self.canvas.stroke(top, Vec2::new(low, -28.), 1., NET);
        }
        let drift = sway * 0.5;
        let (a, b) = (from + side * 1.5 + drift, to - side * 1.5 + drift);
        self.canvas
            .stroke(Vec2::new(a, -33.), Vec2::new(b, -33.), 1., NET);
        self.canvas
            .stroke(Vec2::new(from, -38.), Vec2::new(to, -38.), 2., RIM);
    }

    pub(super) fn hoop_icon(&mut self) {
        const NET: Rgba = Rgba::rgb(0.86, 0.91, 0.97).alpha(0.8);
        self.parts(&[
            (POLE, [-5, -7, 1, 15]),
            (PAPER, [-4, -7, 2, 8]),
            (RIM, [-3, -4, 1, 3]),
        ]);
        self.canvas
            .stroke(Vec2::new(-2., 1.), Vec2::new(5., 1.), 1.5, RIM);
        for k in 0..4 {
            let k = f64::from(k) / 3.;
            let (from, to) = (lerp(-2., 5., k), lerp(-0.5, 3.5, k));
            self.canvas
                .stroke(Vec2::new(from, 2.), Vec2::new(to, 6.), 1., NET);
        }
    }

    /// Опора канатки: мачта высотой в две клетки, наверху ролик каната.
    pub fn pylon(&mut self, lit: bool) {
        self.parts(&[
            (FRAME, [-6, 5, 12, 3]),
            (METAL_D, [-6, 5, 12, 1]),
            (STEEL, [-4, -34, 2, 39]),
            (FRAME, [2, -34, 2, 39]),
        ]);
        for y in (-32..=2_i8).rev().step_by(5) {
            self.part([-2, y, 4, 1], STEEL.lightened(0.15));
        }
        self.parts(&[
            (FRAME, [-7, -36, 14, 2]),
            (HAZARD, [-2, -39, 4, 3]),
            (FRAME, [-1, -38, 2, 1]),
        ]);
        self.lamp(0., -31., if lit { BIO } else { SCREEN });
    }

    pub(super) fn pylon_icon(&mut self) {
        let rung = STEEL.lightened(0.15);
        self.parts(&[
            (FRAME, [-6, 6, 12, 2]),
            (STEEL, [-3, -4, 2, 10]),
            (FRAME, [1, -4, 2, 10]),
            (rung, [-1, -2, 2, 1]),
            (rung, [-1, 1, 2, 1]),
            (rung, [-1, 4, 2, 1]),
            (FRAME, [-6, -6, 12, 2]),
            (HAZARD, [-2, -8, 4, 2]),
            (Rgba::opaque(0x3A3F4A), [-8, -7, 16, 1]),
        ]);
    }

    /// Табло курорта. `fresh` — рекорд только что поставлен, огоньки бегут.
    pub fn scoreboard(&mut self, fresh: bool) {
        self.parts(&[
            (EDGE, [-40, -10, 3, 18]),
            (EDGE, [37, -10, 3, 18]),
            (FRAME, [-42, 6, 84, 2]),
            (EDGE, [-52, -52, 104, 44]),
            (NIGHT, [-50, -50, 100, 40]),
        ]);
        let (speed, every, light) = if fresh {
            (8., 2, YELLOW)
        } else {
            (1., 5, MINT)
        };
        let step = (self.time * speed) as i64;
        for i in 0..14 {
            let x = -47. + f64::from(i) * 94. / 13.;
            let on = (step + i64::from(i)) % every == 0;
            let color = if on { light } else { EDGE };
            self.rect(x - 1., -53., 2., 2., color);
            self.rect(x - 1., -9., 2., 2., color);
        }
    }

    pub(super) fn scoreboard_icon(&mut self) {
        self.parts(&[(EDGE, [-7, -7, 14, 10]), (NIGHT, [-6, -6, 12, 8])]);
        for (y, wide, color) in [(-5., 8., MINT), (-2.5, 6., YELLOW), (0., 4., YELLOW)] {
            self.rect(-4., y, wide, 1., color);
        }
        self.parts(&[(EDGE, [-5, 3, 2, 5]), (EDGE, [3, 3, 2, 5])]);
    }

    /// Прокат лыж. `gear` — значок того, что выдают.
    pub fn rental(&mut self, gear: &Rc<Image>) {
        self.part([-15, -24, 30, 32], WOOD);
        for y in (-21..8).step_by(4) {
            self.part([-15, y, 30, 1], WOOD_D);
        }
        self.parts(&[
            (WOOD.lightened(0.2), [-15, -24, 1, 32]),
            (WOOD_D, [14, -24, 1, 32]),
        ]);
        for i in 0..8 {
            let stripe = if i % 2 == 0 { AWNING } else { PAPER };
            self.rect(-18. + f64::from(i) * 4.5, -29., 4.5, 5., stripe);
        }
        self.parts(&[
            (AWNING.darkened(0.3), [-18, -24, 36, 1]),
            (Rgba::opaque(0x2E3A4A), [-16, -38, 32, 8]),
            (WOOD_D, [-12, -20, 24, 18]),
            (GLASS, [-11, -19, 22, 16]),
        ]);
        let place = Rect::new(-8., -19., 16., 16.);
        let whole = Rect::new(0., 0., 16., 16.);
        self.canvas.region(gear, place, whole, Rgba::WHITE);
    }

    pub(super) fn rental_icon(&mut self) {
        self.parts(&[
            (WOOD, [-7, -4, 14, 12]),
            (AWNING, [-8, -7, 4, 3]),
            (PAPER, [-4, -7, 4, 3]),
            (AWNING, [0, -7, 4, 3]),
            (PAPER, [4, -7, 4, 3]),
            (GLASS, [-4, -2, 8, 5]),
            (Rgba::opaque(0x2E86DE), [5, -3, 1, 11]),
        ]);
    }

    /// `fuse` — сколько секунд гореть фитилю, `None` — не горит.
    pub fn dynamite(&mut self, fuse: Option<f64>) {
        const STICK: Rgba = Rgba::opaque(0xD8453A);
        const STICK_HI: Rgba = Rgba::opaque(0xF07A62);
        for x in [-6, -2, 2] {
            self.parts(&[
                (Rgba::opaque(0x9C2A2A), [x, -3, 4, 11]),
                (STICK, [x, -3, 3, 11]),
                (STICK_HI, [x, -3, 1, 11]),
                (STICK_HI, [x, -3, 4, 1]),
            ]);
        }
        self.part([-6, 1, 12, 2], Rgba::opaque(0x3A2A2E));
        self.fuse(-3, fuse.map(|left| (left, left / DYNAMITE_FUSE)));
    }

    pub fn atom_bomb(&mut self, fuse: Option<f64>) {
        const CORE_HI: Rgba = Rgba::opaque(0xE8FFF8);
        for (y, half) in (-4..).zip([3, 5, 6, 6, 6, 6, 6, 6, 5, 4]) {
            self.parts(&[
                (METAL_D, [-half, y, half * 2, 1]),
                (METAL, [1 - half, y, half * 2 - 2, 1]),
                (METAL_HI, [1 - half, y, 1, 1]),
            ]);
        }
        // Пока горит фитиль, ядро в окошке мерцает.
        let glows = fuse.is_some() && self.time % 0.3 < 0.15;
        self.parts(&[
            (HAZARD, [-5, 3, 10, 1]),
            (FRAME, [-5, 6, 2, 2]),
            (FRAME, [3, 6, 2, 2]),
            (FRAME, [-3, -2, 6, 4]),
            (if glows { CORE_HI } else { MINT }, [-2, -1, 4, 2]),
            (CORE_HI, [-2, -1, 1, 1]),
        ]);
        self.fuse(-4, fuse.map(|left| (left, left / BOMB_FUSE)));
    }

    /// Фитиль от точки `(0, y)`. У горящего — секунды до взрыва, они на табличке [`COUNTDOWN`], и доля
    /// остатка.
    fn fuse(&mut self, y: i8, burning: Option<(f64, f64)>) {
        const CORD: [(i8, i8); 5] = [(0, -1), (0, -2), (1, -3), (2, -4), (3, -4)];
        const SPARK: Rgba = Rgba::opaque(0xFFD23F);
        const SPARK_HI: Rgba = Rgba::opaque(0xFFF6C8);
        let up = |x: f64| -(crate::math::floor(-x));
        let left = burning.map_or(5, |(_, share)| up(5. * share).clamp(1, 5));
        let cord = &CORD[..left as usize];
        for &(dx, dy) in cord {
            self.part([dx - 1, y + dy, 1, 1], Rgba::opaque(0x8E623E));
        }
        let (Some((seconds, _)), Some(&(x, dy))) = (burning, cord.last()) else {
            return;
        };
        let y = y + dy;
        let spark = if self.time % 0.2 < 0.1 {
            SPARK
        } else {
            SPARK_HI
        };
        self.parts(&[
            (spark, [x - 2, y - 2, 3, 3]),
            (SPARK_HI, [x - 1, y - 1, 1, 1]),
        ]);
        // Отсчёт крупно на тёмной табличке.
        self.canvas.rect(COUNTDOWN, SOOT.alpha(0.85));
        let digit = up(seconds).clamp(0, 9) as usize;
        self.digit(
            &super::logic::DIGITS[digit],
            3,
            (-3., -23.),
            2.,
            Rgba::opaque(0xFFF1A8),
        );
    }

    /// Общая палитра фигуры, таблички и искр: тень, середина, блик.
    pub fn statue_metal(level: u8) -> Option<[Rgba; 3]> {
        const METALS: [[u32; 3]; 4] = [
            [0x33170F, 0x94501F, 0xD8935A],
            [0x2B313C, 0x94A2B4, 0xF6FAFF],
            [0x5A3208, 0xE0A020, 0xFFF3B0],
            [0x30204A, 0xB8A8E8, 0xFFFFFF],
        ];
        let tones = METALS.get(usize::from(level.checked_sub(1)?))?;
        Some(tones.map(Rgba::opaque))
    }

    /// Постамент памятника. `level` — ступень металла: 0 — камень, 4 — радужный.
    pub fn statue(&mut self, level: u8) {
        let metal = Self::statue_metal(level);
        self.parts(&[
            (STONE, [-8, -2, 16, 3]),
            (STONE_HI, [-8, -2, 16, 1]),
            (STONE_D, [-7, 1, 14, 5]),
            (STONE, [-6, 1, 12, 5]),
            (STONE_D, [-8, 6, 16, 2]),
            (metal.map_or(STONE_D, |tones| tones[1]), [-4, 2, 8, 3]),
        ]);
        if let Some(tones) = metal {
            self.part([-3, 3, 6, 1], tones[0]);
        }
    }

    /// Три снопа по пять искр от носа (`CatStatue._sparkle`, `WorldFX.spawn_burst`).
    /// Восстанавливаем траекторию по шагу запуска, чтобы искры не прыгали между кадрами.
    pub fn statue_sparkles(&mut self, level: u8, left: bool, flash: f64) {
        if flash <= 0. {
            return;
        }
        let Some([_, _, tint]) = Self::statue_metal(level) else {
            return;
        };
        let dt = crate::world::STEP;
        let age = 0.4 - flash;
        let start = crate::math::round((self.time - age) / dt);
        let mut dice = Rng::new(i64::from(start) ^ (i64::from(self.moss) << 32));
        let nose_x = if left { -4. } else { 4. };
        let nose_y = if level == 1 { -17. } else { -32. };
        for push in [-30., 0., 30.] {
            for _ in 0..5 {
                let x = nose_x + dice.between(-4., 4.);
                let y = nose_y + dice.between(-1.5, 1.5);
                let vx = push + dice.between(-55., 55.);
                let vy = -45. + dice.between(-40., 20.);
                let life = dice.between(0.2, 0.42) - age;
                let size = dice.between(1.5, 2.5);
                if life > 0. {
                    // Сначала растёт скорость падения, потом движется искра.
                    let y = y + age * (vy + 260. * (age + dt));
                    self.rect(x + vx * age, y, size, size, tint.alpha(life / 0.55));
                }
            }
        }
    }

    pub(super) fn statue_icon(&mut self) {
        const EYE: Rgba = Rgba::opaque(0x5A3208);
        self.parts(&[
            (STONE_HI, [-7, 3, 14, 2]),
            (STONE, [-6, 5, 12, 2]),
            (STONE_D, [-7, 6, 14, 1]),
            (GOLD, [-3, -1, 6, 4]),
            (GOLD_D, [-3, 1, 6, 2]),
            (GOLD, [-4, -5, 8, 5]),
            (GOLD, [-4, -7, 2, 2]),
            (GOLD, [2, -7, 2, 2]),
            (Rgba::opaque(0xFFF3B0), [-3, -5, 6, 1]),
            (EYE, [-2, -3, 1, 1]),
            (EYE, [1, -3, 1, 1]),
            (GOLD_D, [4, -1, 1, 3]),
        ]);
    }
}
