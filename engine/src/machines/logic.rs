//! Логика на лучах: рычаги, датчики, память и всё, что от луча срабатывает.

use super::{Pen, BODY, LAMP_OFF};
use crate::{
    art::pal::{BEAM, BIO, FRAME, HAZARD, LAVA_HI, METAL, METAL_D, SCREEN},
    beams::{Signal, STEPS},
    catalog::{
        balance::{BLINK_TICKS, COUNTER_BASES, DELAY_TICKS},
        Rgba,
    },
    math::{sin, sqrt, Vec2},
};
use core::f64::consts::{FRAC_PI_2, TAU};

#[derive(Clone, Copy, Debug)]
pub struct Neuron {
    /// Куда светит выход. Остальные три стороны — входы.
    pub dir: u8,
    pub weights: [i8; 4],
    pub firing: bool,
    /// В какие стороны сейчас светят.
    pub lit: [bool; 4],
}

#[derive(Clone, Copy, Debug)]
pub struct Dispenser {
    pub dir: u8,
    pub lit: bool,
    /// Сундук пуст.
    pub empty: bool,
    /// Ждёт, пока заберут выданное.
    pub waits: bool,
    /// Дарит, а не выдаёт.
    pub gift: bool,
    /// Только что выдал: 1 → 0.
    pub flash: f64,
}

const COPPER: Rgba = Rgba::opaque(0xC8743A);
const COPPER_HI: Rgba = Rgba::opaque(0xE39A5E);
const WOOD: Rgba = Rgba::opaque(0x8B5A2B);
const PAPER: Rgba = Rgba::opaque(0xF2F6FB);
const NIGHT: Rgba = Rgba::opaque(0x1B2330);
const YELLOW: Rgba = Rgba::opaque(0xFFD86E);
const ORANGE: Rgba = Rgba::opaque(0xFFB24A);

/// Цифры 3 × 5: ряд — три бита, старший слева.
pub(super) const DIGITS: [[u8; 5]; 16] = [
    [7, 5, 5, 5, 7],
    [2, 6, 2, 2, 7],
    [7, 1, 7, 4, 7],
    [7, 1, 7, 1, 7],
    [5, 5, 7, 1, 1],
    [7, 4, 7, 1, 7],
    [7, 4, 7, 5, 7],
    [7, 1, 2, 2, 2],
    [7, 5, 7, 5, 7],
    [7, 5, 7, 1, 7],
    [2, 5, 7, 5, 5],
    [6, 5, 6, 5, 6],
    [7, 4, 4, 4, 7],
    [6, 5, 5, 5, 6],
    [7, 4, 7, 4, 7],
    [7, 4, 7, 4, 4],
];
/// Единица в две точки: в мелком основании она стоит вплотную к соседней цифре.
const SLIM_ONE: [u8; 5] = [1, 3, 1, 1, 1];

/// Точка на луче `dir` в `reach` точках от середины.
fn along(dir: u8, reach: f32) -> Vec2 {
    let (x, y) = STEPS[usize::from(dir & 7)];
    let long = sqrt(f64::from(x * x + y * y)) as f32;
    let [x, y] = [x, y].map(|part| part as f32 / long * reach);
    Vec2 { x, y }
}

impl Pen<'_> {
    /// Огонёк 2 × 2 с серединой `at`.
    fn spot(&mut self, at: Vec2, color: Rgba) {
        self.rect(at.x() - 1., at.y() - 1., 2., 2., color);
    }

    /// `yes` — открыт, пока в бок светят. `held` — светят сейчас, `passed` — луч прошёл насквозь.
    pub fn shutter(&mut self, dir: u8, yes: bool, held: bool, passed: bool) {
        let (open, upright) = (yes == held, dir & 1 == 1);
        let lane = if open {
            Rgba::rgb(0.85, 0.95, 1.0)
        } else {
            SCREEN
        };
        self.body(BODY, true, false);
        let (frame, light, bar) = if upright {
            ([-2, -8, 4, 16], [-1, -8, 2, 16], [-4, -1, 8, 2])
        } else {
            ([-8, -2, 16, 4], [-8, -1, 16, 2], [-1, -4, 2, 8])
        };
        self.parts(&[(FRAME, frame), (lane, light)]);
        if !open {
            self.part(bar, HAZARD);
        }
        let mode = if yes { BIO } else { LAMP_OFF };
        let side = if upright { 5. } else { -5. };
        self.lamp(side, -5., if held { mode } else { mode.darkened(0.55) });
        self.lamp(-side, 5., if passed { LAVA_HI } else { SCREEN });
    }

    pub fn lever(&mut self, on: bool, passed: bool) {
        let knob = COPPER.lightened(0.25);
        self.parts(&[
            (FRAME, [-7, 2, 14, 6]),
            (METAL_D, [-6, 3, 12, 4]),
            (METAL, [-6, 3, 12, 1]),
        ]);
        if on {
            self.parts(&[(COPPER, [-1, -7, 2, 10]), (knob, [-2, -9, 4, 3])]);
        } else {
            self.parts(&[
                (COPPER, [-1, 1, 2, 2]),
                (COPPER, [1, 3, 6, 2]),
                (knob, [5, 2, 3, 3]),
            ]);
        }
        let lamp = match (on, passed) {
            (true, true) => BIO,
            (true, false) => BIO.darkened(0.3),
            _ => SCREEN,
        };
        self.lamp(-5., -2., lamp);
    }

    pub fn button(&mut self, on: bool) {
        self.parts(&[
            (FRAME, [-7, 1, 14, 7]),
            (METAL_D, [-6, 2, 12, 5]),
            (METAL, [-6, 2, 12, 1]),
        ]);
        if on {
            self.parts(&[
                (FRAME, [-3, -1, 6, 3]),
                (LAMP_OFF.lightened(0.35), [-2, -1, 4, 2]),
            ]);
        } else {
            self.parts(&[
                (FRAME, [-4, -5, 8, 7]),
                (LAMP_OFF, [-3, -4, 6, 5]),
                (LAMP_OFF.lightened(0.4), [-2, -4, 2, 1]),
            ]);
        }
        self.lamp(5., -4., if on { BIO } else { SCREEN });
    }

    /// Нажимная плитка. Под лапами она вдавлена.
    pub fn plate(&mut self, on: bool) {
        let y = if on { 6.5 } else { 5. };
        self.part([-8, 7, 16, 1], FRAME);
        self.rect(-7., y, 14., 8. - y, COPPER);
        self.rect(-6., y, 12., 1., COPPER_HI);
        self.lamp(0., y - 1., if on { BIO } else { SCREEN });
    }

    pub(super) fn plate_icon(&mut self) {
        self.parts(&[
            (FRAME, [-8, 7, 16, 1]),
            (COPPER, [-7, 2, 14, 5]),
            (COPPER_HI, [-7, 2, 14, 1]),
            (Rgba::opaque(0x9A5226), [-7, 6, 14, 1]),
            (METAL, [-1, -8, 2, 5]),
            (METAL, [-3, -4, 6, 1]),
            (METAL, [-2, -3, 4, 1]),
            (METAL, [-1, -2, 2, 1]),
        ]);
    }

    /// `mode` — на что смотрит датчик: день, ночь, враг, ящик, чужой, пусто, гонка.
    pub fn sensor(&mut self, mode: u8, on: bool) {
        const SUN: Rgba = Rgba::opaque(0xFFD23F);
        const MOON: Rgba = Rgba::opaque(0xBFD3FF);
        const AMBER: Rgba = Rgba::opaque(0xFFB95B);
        const BOX: Rgba = Rgba::opaque(0xC08A4E);
        const BOX_D: Rgba = Rgba::opaque(0x8A5A2B);
        const RED: Rgba = Rgba::opaque(0xFF6A5A);
        self.parts(&[
            (FRAME, [-6, 4, 12, 4]),
            (METAL_D, [-1, -2, 2, 6]),
            (FRAME, [-6, -12, 12, 11]),
            (NIGHT, [-5, -11, 10, 9]),
        ]);
        match mode {
            0 => {
                self.parts(&[(SUN, [-2, -9, 4, 5]), (SUN, [-3, -8, 6, 3])]);
                for (x, y) in [(-4, -7), (3, -7), (0, -11), (0, -4)] {
                    self.part([x, y, 1, 1], SUN.lightened(0.3));
                }
            }
            1 => self.parts(&[(MOON, [-2, -10, 4, 7]), (NIGHT, [0, -9, 2, 5])]),
            3 => self.parts(&[
                (BOX_D, [-4, -9, 8, 2]),
                (BOX, [-4, -7, 8, 4]),
                (SUN, [-1, -8, 2, 2]),
            ]),
            4 => self.parts(&[(AMBER, [-2, -10, 4, 3]), (AMBER, [-4, -6, 8, 3])]),
            5 => {
                self.parts(&[
                    (BOX, [-4, -6, 1, 3]),
                    (BOX, [3, -6, 1, 3]),
                    (BOX_D, [-4, -3, 8, 1]),
                ]);
                self.rect(-0.5, -10., 1., 3., RED);
                self.rect(-1.5, -7., 3., 1., RED);
            }
            6 => self.parts(&[
                (BOX, [-4, -10, 1, 7]),
                (PAPER, [-3, -10, 6, 4]),
                (LAMP_OFF, [-3, -10, 2, 2]),
                (LAMP_OFF, [1, -10, 2, 2]),
                (LAMP_OFF, [-1, -8, 2, 2]),
            ]),
            _ => self.parts(&[(PAPER, [-4, -8, 8, 3]), (LAMP_OFF, [-1, -9, 2, 5])]),
        }
        self.lamp(4., 1., if on { BIO } else { SCREEN });
    }

    /// `speed` — номер скорости мигания.
    pub fn blinker(&mut self, speed: u8, on: bool, passed: bool) {
        self.body(BODY, true, true);
        self.parts(&[
            (FRAME, [-4, -6, 8, 8]),
            (if on { ORANGE } else { SCREEN }, [-3, -5, 6, 6]),
        ]);
        if on {
            self.part([-2, -4, 2, 2], Rgba::opaque(0xFFE6A8));
        }
        for i in 0..BLINK_TICKS.len() as i8 - speed as i8 {
            self.part([-5 + i * 3, 4, 2, 1], FRAME);
        }
        self.lamp(5., -5., if passed { BIO } else { SCREEN });
    }

    /// `wait` — номер задержки, `out` — цвет луча на выходе, 0 — темно.
    pub fn delay(&mut self, wait: u8, out: u8) {
        self.parts(&[
            (FRAME, [-7, -7, 14, 14]),
            (WOOD, [-6, -6, 12, 12]),
            (Rgba::opaque(0xB07A44), [-6, -6, 12, 1]),
            (FRAME, [-4, -4, 8, 8]),
            (PAPER, [-3, -3, 6, 6]),
        ]);
        // Стрелка обходит циферблат от полудня, по делению на задержку.
        let turn = TAU * f64::from(wait + 1) / (DELAY_TICKS.len() + 1) as f64;
        let [x, y] = [sin(turn), sin(turn - FRAC_PI_2)].map(|part| part as f32 * 2.6);
        let middle = Vec2::default();
        self.canvas.stroke(middle, Vec2 { x, y }, 1., NIGHT);
        self.rect(-0.5, -0.5, 1., 1., Rgba::opaque(0xC0392B));
        for i in 0..=wait as i8 {
            self.part([-5 + i * 2, 5, 1, 1], YELLOW);
        }
        self.lamp(
            5.,
            -5.,
            if out == 0 {
                SCREEN
            } else {
                BEAM[usize::from(out)]
            },
        );
    }

    pub fn latch(&mut self, on: bool, out: Signal) {
        self.body(BODY, on, false);
        self.part([-5, -5, 10, 10], FRAME);
        if on {
            self.part([-4, -4, 8, 8], BEAM[usize::from(out.color)]);
        } else {
            self.parts(&[(SCREEN, [-4, -4, 8, 8]), (METAL_D, [-4, -1, 8, 2])]);
        }
        self.spot(along(out.dir, 6.), HAZARD);
        self.lamp(-5., 5., if on { BIO } else { LAMP_OFF.darkened(0.4) });
    }

    /// `base` — номер основания, `carry` — куда ушёл перенос.
    pub fn counter(&mut self, value: u8, base: u8, carry: Option<Signal>) {
        const BASE: Rgba = Rgba::opaque(0x8FB6D9);
        self.body(BODY, true, false);
        self.part([-7, -6, 14, 12], SCREEN);
        let big = &DIGITS[usize::from(value)];
        self.digit(big, 3, (-6., -5.), 2., Rgba::opaque(0xFFE7A0));
        // Основание мелко справа внизу, как в записи «7₁₀».
        let mut rest = COUNTER_BASES[usize::from(base)] as usize;
        let mut x = 7.;
        while rest > 0 {
            let (rows, width) = match rest % 10 {
                1 => (&SLIM_ONE, 2),
                digit => (&DIGITS[digit], 3),
            };
            x -= f64::from(width);
            self.digit(rows, width, (x, 1.), 1., BASE);
            x -= 1.;
            rest /= 10;
        }
        if let Some(out) = carry {
            self.spot(along(out.dir, 7.), BEAM[usize::from(out.color)]);
        }
    }

    /// Цифра шириной `width` точек, точка — `size`.
    pub(super) fn digit(
        &mut self,
        rows: &[u8; 5],
        width: u8,
        (left, top): (f64, f64),
        size: f64,
        color: Rgba,
    ) {
        for (y, row) in (0..).zip(rows) {
            for x in (0..width).filter(|x| row >> (width - 1 - x) & 1 == 1) {
                let (x, y) = (left + f64::from(x) * size, top + f64::from(y) * size);
                self.rect(x, y, size, size, color);
            }
        }
    }

    pub fn neuron(&mut self, look: &Neuron) {
        const SOMA: Rgba = Rgba::opaque(0x3B2F4A);
        const PLUS: Rgba = Rgba::opaque(0x5FD37A);
        const MINUS: Rgba = Rgba::opaque(0xE8624A);
        const ZERO: Rgba = Rgba::opaque(0x8C8A96);
        self.body(BODY, true, false);
        let soma = if look.firing { BEAM[2] } else { SOMA };
        self.parts(&[(FRAME, [-4, -4, 8, 8]), (soma, [-3, -3, 6, 6])]);
        if look.firing {
            self.part([-1, -1, 2, 2], Rgba::WHITE);
        }
        for side in [2, 3, 1].map(|turn| usize::from(look.dir + turn) % 4) {
            let (nx, ny) = STEPS[side];
            let (nx, ny) = (f64::from(nx), f64::from(ny));
            if look.lit[side] {
                // Горящий вход — черта у кромки.
                let (wide, tall) = (ny.abs() * 6. + nx.abs(), nx.abs() * 6. + ny.abs());
                let (x, y) = (nx * 7.5 - wide * 0.5, ny * 7.5 - tall * 0.5);
                self.rect(x, y, wide, tall, YELLOW);
            }
            // Точек столько, каков вес: зелёные «за», красные «против», серая — ноль.
            let weight = look.weights[side];
            let count = weight.unsigned_abs().min(3);
            if count == 0 {
                self.rect(nx * 6. - 0.5, ny * 6. - 0.5, 1., 1., ZERO);
            }
            for i in 0..count {
                let shift = (f64::from(i) - f64::from(count - 1) * 0.5) * 3.;
                let at = Vec2::new(nx * 6. - ny * shift, ny * 6. + nx * shift);
                self.spot(at, if weight > 0 { PLUS } else { MINUS });
            }
        }
        // Выход — носик, горит цветом луча.
        let (x, y) = STEPS[usize::from(look.dir & 3)];
        let (x, y) = (f64::from(x), f64::from(y));
        let corner = |side: f64| Vec2::new(x * 4.5 - y * side, y * 4.5 + x * side);
        let tip = [Vec2::new(x * 7.5, y * 7.5), corner(2.5), corner(-2.5)];
        let axon = if look.firing { BEAM[2] } else { SCREEN };
        self.canvas.triangle(tip, axon);
    }

    pub fn dispenser(&mut self, look: &Dispenser) {
        const PETAL: Rgba = Rgba::opaque(0xFF8FC4);
        self.body(BODY, true, true);
        let (x, y) = STEPS[usize::from(look.dir & 3)];
        let (x, y) = (x as i8 * 5, y as i8 * 5);
        self.parts(&[
            (FRAME, [-4, -8, 8, 3]),
            (METAL_D, [-3, -7, 6, 1]),
            (FRAME, [x - 2, y - 2, 4, 4]),
            (
                HAZARD.lerp(Rgba::WHITE, look.flash * 0.6),
                [x - 1, y - 1, 2, 2],
            ),
        ]);
        let lamp = if look.empty {
            LAMP_OFF
        } else if look.waits {
            HAZARD
        } else if look.lit {
            BIO
        } else {
            SCREEN
        };
        self.lamp(-4., 3., lamp);
        if look.gift {
            self.part([-8, -8, 6, 6], FRAME);
            for (x, y) in [(-6, -8), (-4, -6), (-6, -4), (-8, -6)] {
                self.part([x, y, 2, 2], PETAL);
            }
            self.part([-6, -6, 2, 2], Rgba::opaque(0xFFE27A));
        }
    }

    pub fn launcher(&mut self, ready: bool) {
        const TUBES: [u32; 3] = [0xFFD23F, 0x7FE6D2, 0xF08AB0];
        self.parts(&[
            (FRAME, [-7, 1, 14, 7]),
            (Rgba::opaque(0xC0392B), [-6, 2, 12, 5]),
            (Rgba::opaque(0xE86A5C), [-6, 2, 12, 1]),
        ]);
        for (i, tube) in (0..).zip(TUBES) {
            let x = -5 + i * 4;
            self.parts(&[(FRAME, [x, -7, 2, 8]), (Rgba::opaque(tube), [x, -6, 2, 6])]);
        }
        if ready {
            self.part([-1, -9, 2, 2], ORANGE);
        }
    }

    /// `note` — своя клавиша, `flash` — вспышка после удара 1 → 0.
    pub fn piano(&mut self, note: u8, lit: bool, flash: f64) {
        self.parts(&[(FRAME, [-8, -6, 16, 14]), (WOOD, [-7, -5, 14, 12])]);
        for i in 0..8 {
            let key = if i == note {
                YELLOW.lerp(Rgba::WHITE, flash * 0.6)
            } else {
                PAPER
            };
            self.rect(-7. + f64::from(i) * 1.75, 0., 1.5, 7., key);
        }
        for i in [0., 1., 3., 4., 5.] {
            self.rect(-6. + i * 1.75, 0., 1., 4., NIGHT);
        }
        let tune = if lit || flash > 0. { YELLOW } else { FRAME };
        self.parts(&[
            (FRAME, [-6, -8, 2, 2]),
            (FRAME, [4, -8, 2, 2]),
            (tune, [-1, -4, 1, 3]),
            (tune, [-1, -2, 2, 1]),
        ]);
    }
}
