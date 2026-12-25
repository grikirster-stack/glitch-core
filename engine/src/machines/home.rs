//! Хозяйство: сундук, склад, печка, котёл, грядка, нора червя.

use super::{Pen, BODY, LAMP_OFF};
use crate::{
    art::pal::{
        BED as SOOT, FRAME, HAZARD, METAL_D, SCREEN, S_TOP as LICHEN, S_TOP2 as LICHEN_HI,
        WATER_HI, WOOD, WOOD_D, WOOD_HI,
    },
    canvas::Rect,
    catalog::{
        balance::{PRESS_QUEUE, SPORE_BED_SECONDS, SPORE_BED_TRAY},
        Rgba,
    },
    math::{round, sin},
    pixels::Image,
    terrain::Biome,
};
use alloc::rc::Rc;

/// Замок на сундуке или ящике.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Lock {
    None,
    /// Латунный: хозяин запер от своего хозяйства.
    Own,
    /// Стальной: сундук чужой, взять нельзя.
    Foreign,
}

/// Доска склада котолёта.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Storage {
    /// Перелёт никто не готовит.
    Idle,
    /// Груз считает другая доска.
    Spare,
    Active {
        share: f64,
        ready: bool,
    },
}

#[derive(Clone, Copy, Debug)]
pub struct Press {
    /// Куда смотрит вход. Выход напротив.
    pub dir: u8,
    pub working: bool,
    pub queued: usize,
    pub output: usize,
    /// Некуда класть или подают не с той стороны.
    pub blocked: bool,
    pub progress: f64,
    /// Только что выдал: 1 → 0.
    pub flash: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct SporeBed {
    pub dir: u8,
    pub lit: bool,
    /// Готовых палочек в лотке.
    pub tray: i32,
    /// Секунды роста следующей.
    pub grow: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Oven {
    pub baking: bool,
    /// Что в печи: вишнёвый пирог, яблочный, хлеб, печенье, блинчики.
    pub bake: u8,
    /// На сколько закладок хватит припасов.
    pub sets: usize,
    pub progress: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Cauldron<'a> {
    pub brewing: bool,
    /// Сколько заклёпок горит: верные дары прошлой варки.
    pub studs: usize,
    /// Цвета даров, что плавают сверху.
    pub pot: &'a [Rgba],
    /// Облачко после варки: сколько ему осталось, 1 → 0, и сколько даров угадано.
    pub puff: Option<(f64, usize)>,
}

/// Червь, который сидит дома.
#[derive(Clone, Copy, Debug)]
pub struct Worm {
    pub level: u8,
    /// Ступень снаряжения: 0 — ничего, 1 — зуб, 2 — бур.
    pub gear: u8,
    pub asleep: bool,
    /// Шипит на копателя.
    pub hissing: bool,
    /// Сыт пирогом и сторожит ящик.
    pub fed: bool,
}

const WHITE: Rgba = Rgba::WHITE;
const LOCKED: Rgba = Rgba::opaque(0x8FA6C4);
const STASH: Rgba = Rgba::opaque(0xFFC94A);
const PAPER: Rgba = Rgba::opaque(0xFFF2D8);
const INK: Rgba = Rgba::opaque(0x6A5646);
const TICK: Rgba = Rgba::opaque(0x3FAE5A);
const FIBER: Rgba = Rgba::rgb(0.62, 0.82, 0.28);
const FIBER_TIP: Rgba = Rgba::rgb(0.95, 1.0, 0.55);
/// Контур печки и котла.
const LINE: Rgba = Rgba::opaque(0x3A2420);
const FIRE: Rgba = Rgba::opaque(0xFF8A2A);
const FIRE_HI: Rgba = Rgba::opaque(0xFFE27A);
const APPLE: Rgba = Rgba::opaque(0xE03A3A);
const APPLE_HI: Rgba = Rgba::opaque(0xFF8A7A);
const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const HEART: Rgba = Rgba::opaque(0xFF6A8A);
const STAR: Rgba = Rgba::opaque(0xFFD84A);
const EARTH_D: Rgba = Rgba::opaque(0x5E4636);

impl Pen<'_> {
    pub fn chest(&mut self, lock: Lock) {
        self.body(BODY, true, false);
        self.parts(&[
            (FRAME, [-7, -3, 14, 2]),
            (METAL_D, [-5, 0, 1, 6]),
            (METAL_D, [4, 0, 1, 6]),
        ]);
        match lock {
            Lock::None => self.parts(&[(HAZARD, [-2, -3, 4, 4]), (FRAME, [-1, -2, 2, 1])]),
            Lock::Own => self.padlock(0, -2, STASH),
            Lock::Foreign => self.padlock(0, -2, LOCKED),
        }
    }

    fn padlock(&mut self, x: i8, y: i8, color: Rgba) {
        self.parts(&[
            (color, [x - 2, y - 4, 4, 1]),
            (color, [x - 2, y - 3, 1, 2]),
            (color, [x + 1, y - 3, 1, 2]),
            (color, [x - 3, y - 1, 6, 5]),
            (FRAME, [x - 1, y + 1, 2, 2]),
        ]);
    }

    pub fn storage(&mut self, look: Storage) {
        const WOOD: Rgba = Rgba::opaque(0xB07A4C);
        const WOOD_D: Rgba = Rgba::opaque(0x7E5232);
        const WOOD_HI: Rgba = Rgba::opaque(0xD49A64);
        const NOSE: Rgba = Rgba::opaque(0xE8483A);
        let (share, ready) = match look {
            Storage::Active { share, ready } => (share, ready),
            _ => (0., false),
        };
        self.parts(&[
            (WOOD_D, [-1, 1, 3, 7]),
            (WOOD_D, [-8, -9, 16, 11]),
            (WOOD, [-7, -8, 14, 9]),
            (WOOD_HI, [-7, -8, 14, 1]),
            (Rgba::opaque(0xF4EAD2), [-6, -7, 12, 7]),
        ]);
        // Лист со списком: галочки появляются, пока собирают груз.
        let ticks = (share * 3. + 0.001) as i8;
        for k in 0..3 {
            let y = -6 + k * 2;
            self.part([-2, y, 7, 1], INK);
            if k < ticks {
                self.part([-5, y, 2, 1], TICK);
            } else {
                self.part([-5, y, 1, 1], INK.lightened(0.3));
            }
        }
        self.part([-6, 0, 12, 1], Rgba::rgb(0.2, 0.15, 0.1));
        let done = 12. * share.clamp(0., 1.);
        self.rect(-6., 0., done, 1., if ready { TICK } else { HAZARD });
        // Нос котолёта на уголке мигает, когда груз готов.
        let blink = ready && self.time % 0.8 < 0.4;
        let nose = if blink { NOSE.lightened(0.4) } else { NOSE };
        self.parts(&[(nose, [5, -12, 2, 1]), (nose, [4, -11, 4, 2])]);
        if look == Storage::Spare {
            self.part([-6, -7, 12, 7], Rgba::rgb(0.3, 0.3, 0.35).alpha(0.35));
        }
    }

    pub fn cat_bed(&mut self) {
        self.parts(&[
            (RIM_D, [-7, -1, 14, 3]),
            (RIM, [-6, -1, 12, 1]),
            (Rgba::opaque(0xC86890), [-6, 1, 12, 4]),
            (Rgba::opaque(0xF08AB0), [-6, 1, 12, 3]),
            (Rgba::opaque(0xFFC2D8), [-5, 1, 7, 1]),
        ]);
    }

    /// Передний край корзинки: он поверх котика, который спит.
    pub fn cat_bed_front(&mut self) {
        self.parts(&[
            (RIM, [-8, 4, 16, 4]),
            (Rgba::opaque(0xE0B07A), [-8, 4, 16, 1]),
        ]);
        for x in (-8..8_i8).step_by(2) {
            self.part([x + i8::from(x % 4 == 0), 6, 1, 1], RIM_D);
        }
        self.parts(&[
            (RIM_D, [-7, 7, 14, 1]),
            (RIM_D, [-8, 5, 1, 2]),
            (RIM_D, [7, 5, 1, 2]),
        ]);
    }

    pub fn press(&mut self, look: &Press) {
        const MOUTHS: [(i8, i8); 4] = [(5, -2), (-2, 4), (-8, -2), (-2, -8)];
        const PLATE: Rgba = Rgba::rgb(0.86, 0.84, 0.72);
        let full = look.output > 0;
        self.body([-7, -6, 14, 12], look.working || full, false);
        let (x, y) = MOUTHS[usize::from(look.dir & 3)];
        self.part([x, y, 3, 3], Rgba::rgb(0.22, 0.28, 0.16));
        self.part([x + 1, y + 1, 1, 1], FIBER);
        let (x, y) = MOUTHS[usize::from((look.dir + 2) & 3)];
        let hole = if full {
            Rgba::rgb(0.95, 0.92, 0.72)
        } else {
            Rgba::rgb(0.55, 0.52, 0.46)
        };
        self.part([x, y, 3, 3], Rgba::rgb(0.28, 0.26, 0.22));
        self.part([x + 1, y + 1, 1, 1], hole);
        if look.flash > 0. {
            let light = Rgba::rgb(1.0, 0.95, 0.55).alpha(look.flash);
            self.part([x - 1, y - 1, 5, 5], light);
        }
        let loaded = look.queued + usize::from(look.working);
        for i in 0..PRESS_QUEUE as i8 {
            let x = -4 + i * 4;
            self.part([x, -1, 3, 3], FRAME.alpha(0.55));
            if (i as usize) < loaded {
                self.parts(&[(FIBER, [x, -6, 3, 8]), (FIBER_TIP, [x, -8, 3, 2])]);
            }
        }
        for i in 0..look.output.min(4) as i8 {
            self.part([1, -4 + i * 2, 5, 1], Rgba::rgb(0.90, 0.88, 0.74));
        }
        if look.working {
            self.progress(7., look.progress);
        }
        let lamp = if look.blocked {
            HAZARD
        } else if look.working {
            Rgba::rgb(0.95, 0.82, 0.35)
        } else if full {
            PLATE
        } else {
            LAMP_OFF
        };
        self.lamp(-5., -8., lamp);
    }

    pub fn spore_bed(&mut self, look: &SporeBed) {
        const ARROWS: [[(f64, f64); 2]; 4] = [
            [(7., 4.), (5., 4.)],
            [(0., 8.), (0., 6.)],
            [(-7., 4.), (-5., 4.)],
            [(0., -4.), (0., -2.)],
        ];
        let (full, ready) = (look.tray >= SPORE_BED_TRAY, look.tray > 0);
        let share = look.grow / SPORE_BED_SECONDS;
        self.body([-7, -2, 14, 10], (look.lit && !full) || ready, false);
        self.part([-6, 1, 12, 5], SOOT);
        // Росток в лотке: семечко, стебель, листья, шляпка.
        if look.grow <= 0. && !ready {
            self.part([-1, 3, 2, 1], LICHEN.darkened(0.3));
        } else {
            let alive = look.lit || ready;
            let stem = if alive { LICHEN } else { LICHEN.darkened(0.35) };
            self.part([-1, 2, 2, 3], stem);
            if look.grow > 0. {
                self.parts(&[(LICHEN_HI, [-2, 1, 1, 2]), (LICHEN_HI, [1, 1, 1, 2])]);
            }
            if share >= 0.34 {
                self.part([-2, -1, 4, 2], Rgba::rgb(0.78, 0.88, 0.42));
                self.part([-1, -2, 2, 1], Rgba::rgb(0.90, 0.95, 0.55));
            }
        }
        for i in 0..SPORE_BED_TRAY {
            let x = -6 + i as i8 * 3;
            self.part([x, 5, 2, 2], FRAME.alpha(0.7));
            if i < look.tray {
                // Палочка волокна выше корпуса: лоток виден издали.
                self.parts(&[(FIBER, [x, -10, 2, 16]), (FIBER_TIP, [x, -12, 2, 2])]);
            }
        }
        let [tip, tail] = ARROWS[usize::from(look.dir & 3)];
        for (x, y) in [tail, tip] {
            let color = if ready { HAZARD } else { FRAME };
            self.rect(x - 0.5, y - 0.5, 2., 2., color);
        }
        let eye = if look.lit { WHITE } else { SCREEN };
        self.parts(&[(FRAME, [-2, -7, 4, 3]), (eye, [-1, -6, 2, 2])]);
        if look.grow > 0. && !full {
            self.progress(-5., share.min(1.));
        }
        let lamp = match (look.lit, full) {
            (true, _) => WHITE,
            (_, true) => HAZARD,
            _ => LAMP_OFF,
        };
        self.lamp(-5., -5., lamp);
    }

    /// `icon` — печка в рюкзаке: с пирогом, без дыма.
    pub fn oven(&mut self, look: &Oven, icon: bool) {
        const BRICK: Rgba = Rgba::opaque(0xB5654A);
        const BRICK_D: Rgba = Rgba::opaque(0x8A4636);
        const MOUTH: Rgba = Rgba::opaque(0x2A1814);
        self.parts(&[
            (LINE, [2, -13, 5, 8]),
            (BRICK_D, [3, -12, 3, 7]),
            (BRICK, [3, -12, 1, 7]),
            (LINE, [1, -14, 7, 2]),
            (LINE, [-8, -4, 16, 12]),
            (LINE, [-7, -7, 14, 4]),
            (BRICK, [-7, -3, 14, 10]),
            (BRICK, [-6, -6, 12, 3]),
            (Rgba::opaque(0xD48A66), [-6, -6, 12, 1]),
        ]);
        // Швы кладки вразбежку.
        for row in 0..3 {
            let y = -3 + row * 4;
            self.part([-7, y, 14, 1], BRICK_D);
            let from = -6 + row % 2 * 2;
            for x in (from..from + 16).step_by(4).filter(|&x| x < 7) {
                self.part([x, y + 1, 1, 3], BRICK_D);
            }
        }
        self.parts(&[
            (LINE, [-5, -2, 10, 9]),
            (LINE, [-4, -3, 8, 1]),
            (MOUTH, [-4, -1, 8, 8]),
            (MOUTH, [-3, -2, 6, 1]),
        ]);
        if look.baking || icon {
            let lick = if icon {
                0
            } else {
                round(sin(self.time * 9.)) as i8
            };
            self.parts(&[
                (FIRE, [-4, 5, 8, 2]),
                (FIRE, [-3, 4 - lick.max(0), 2, 2]),
                (FIRE, [1, 4 + lick.min(0), 2, 2]),
                (FIRE_HI, [-1, 5, 2, 1]),
            ]);
            self.bake(look.bake);
        }
        for k in 0..look.sets.min(4) as i8 {
            let x = -7 + k * 2;
            let sack = Rgba::opaque(0xF4EBD8);
            self.parts(&[(LINE, [x, -10, 3, 4]), (sack, [x + 1, -9, 1, 2])]);
        }
        if look.baking && !icon {
            for k in [0., 1., 2.] {
                let rise = (self.time * 7. + k * 5.) % 15.;
                let smoke = Rgba::opaque(0xDAD4CC).alpha(0.75 * (1. - rise / 15.));
                let drift = f64::from(round(sin(self.time * 1.7 + k * 2.) * 1.5));
                self.rect(3. + drift, -16. - f64::from(round(rise)), 3., 2., smoke);
            }
            self.progress(6., look.progress);
        }
    }

    fn bake(&mut self, bake: u8) {
        const CRUST: Rgba = Rgba::opaque(0xE0A458);
        match bake {
            2 => self.parts(&[
                (LINE, [-3, 0, 6, 3]),
                (Rgba::opaque(0xC98B47), [-2, 0, 4, 2]),
                (CRUST, [-1, 0, 1, 1]),
                (CRUST, [1, 0, 1, 1]),
            ]),
            3 => {
                self.part([-3, 2, 6, 1], LINE);
                for x in [-3., -0.5, 2.] {
                    self.rect(x, 1., 1.5, 1., Rgba::opaque(0xB9824E));
                }
            }
            4 => self.parts(&[
                (LINE, [-3, 0, 6, 3]),
                (Rgba::opaque(0xF2D28A), [-2, 0, 4, 1]),
                (CRUST, [-2, 1, 4, 1]),
            ]),
            _ => {
                self.parts(&[
                    (LINE, [-3, 1, 6, 2]),
                    (CRUST, [-2, 1, 4, 1]),
                    (CRUST, [-1, 0, 2, 1]),
                ]);
                if bake == 1 {
                    self.part([0, -1, 1, 1], APPLE);
                }
            }
        }
    }

    /// `icon` — котёл в рюкзаке: дары стоят ровно.
    pub fn cauldron(&mut self, look: &Cauldron, icon: bool) {
        const POT: Rgba = Rgba::opaque(0xC8743A);
        const POT_D: Rgba = Rgba::opaque(0x8E4A24);
        const POT_HI: Rgba = Rgba::opaque(0xE8A06A);
        const LEG: Rgba = Rgba::opaque(0x6A6E78);
        const BREW_HI: Rgba = Rgba::opaque(0xB8F07A);
        let time = self.time;
        self.parts(&[
            (LINE, [-6, 5, 3, 3]),
            (LINE, [3, 5, 3, 3]),
            (LEG, [-5, 6, 1, 2]),
            (LEG, [4, 6, 1, 2]),
        ]);
        if look.brewing {
            let lick = round(sin(time * 11.)).max(0) as i8;
            self.parts(&[
                (FIRE, [-2, 6, 4, 2]),
                (FIRE, [-1, 5 - lick, 2, 2]),
                (FIRE_HI, [-1, 7, 2, 1]),
            ]);
        }
        self.parts(&[
            (LINE, [-7, -2, 14, 7]),
            (LINE, [-6, 4, 12, 2]),
            (POT, [-6, -1, 12, 5]),
            (POT_D, [-5, 4, 10, 1]),
            (POT_HI, [-6, -1, 2, 4]),
            (POT_D, [4, -1, 2, 5]),
        ]);
        for k in 0..3_u8 {
            let stud = if usize::from(k) < look.studs {
                FIRE_HI
            } else {
                Rgba::opaque(0x5A3420)
            };
            self.part([-4 + k as i8 * 3, 1, 2, 2], stud);
        }
        self.parts(&[
            (LINE, [-8, -4, 16, 3]),
            (POT_HI, [-7, -3, 14, 1]),
            (LINE, [-6, -5, 12, 1]),
            (Rgba::opaque(0x7ACB3A), [-5, -5, 10, 1]),
            (BREW_HI, [-4, -5, 3, 1]),
        ]);
        for (k, &gift) in (0..).zip(look.pot) {
            let bob = if icon {
                0
            } else {
                round(sin(time * 3. + f64::from(k) * 2.1) * 0.6)
            };
            let (x, y) = (-5 + k * 4, -8 + bob as i8);
            self.parts(&[
                (LINE, [x, y, 3, 3]),
                (LINE, [x + 1, y, 1, 1]),
                (gift, [x, y + 1, 3, 2]),
            ]);
        }
        if look.brewing {
            for k in [0., 1., 2.] {
                let rise = (time * 9. + k * 4.) % 10.;
                let drift = f64::from(round(sin(time * 2.3 + k * 1.9) * 1.5));
                let (x, y) = (-4. + k * 3. + drift, -9. - f64::from(round(rise)));
                self.rect(x, y, 2., 2., BREW_HI.alpha(1. - rise / 10.));
            }
        }
        if let Some((left, hits)) = look.puff {
            // Серое облачко — не то, сиреневое — зелье. Искорок столько, сколько верных даров.
            let age = 1. - left;
            let tone = Rgba::opaque(if hits >= 3 { 0xC58CF0 } else { 0x9A95AE });
            let lift = f64::from(round(age * 8.));
            let fade = (1.4 - age * 1.4).clamp(0., 1.);
            for (x, y, w, h) in [(-6., -13., 5., 4.), (-2., -15., 6., 5.), (2., -12., 5., 4.)] {
                self.rect(x, y - lift, w, h, tone.alpha(0.85 * fade));
            }
            for k in 0..hits {
                let k = k as f64;
                let (x, y) = (
                    -5. + k * 5.,
                    -19. - lift + f64::from(round(sin(time * 8. + k))),
                );
                self.rect(x - 1., y - 1., 3., 3., LINE.alpha(0.6 * fade));
                self.rect(x, y - 1., 1., 3., FIRE_HI.alpha(fade));
                self.rect(x - 1., y, 3., 1., FIRE_HI.alpha(fade));
            }
        }
    }

    /// Бочка под дождь, `buckets` — сколько в ней вёдер.
    pub fn barrel(&mut self, buckets: usize) {
        const HOOP: Rgba = Rgba::opaque(0x6B7486);
        const STAVE: Rgba = Rgba::opaque(0x7A4A2A);
        self.parts(&[(STAVE, [-6, -6, 12, 14]), (WOOD, [-5, -5, 10, 12])]);
        for k in 0..3 {
            self.part([-3 + k * 3, -5, 1, 12], STAVE);
        }
        self.parts(&[
            (Rgba::opaque(0xC89460), [-5, -5, 2, 12]),
            (HOOP, [-7, -3, 14, 2]),
            (HOOP, [-7, 4, 14, 2]),
            (STAVE, [-5, -7, 10, 2]),
        ]);
        if buckets > 0 {
            let light = (2 * buckets).min(8) as i8;
            let water = Rgba::opaque(0x6FA7B0);
            self.parts(&[(water, [-4, -7, 8, 2]), (WATER_HI, [-4, -7, light, 1])]);
        } else {
            self.part([-4, -7, 8, 2], Rgba::opaque(0x3A2A22));
        }
    }

    /// Ящик червя: на этикетке значок груза `cargo`, «+» — просят несколько.
    pub fn request_box(&mut self, cargo: &Rc<Image>, several: bool, foreign: bool) {
        self.parts(&[
            (WOOD_D, [-8, -6, 16, 14]),
            (WOOD, [-7, -5, 14, 12]),
            (WOOD_HI, [-7, -5, 14, 1]),
            (WOOD_D, [-7, 0, 14, 1]),
            (WOOD_D, [-7, 5, 14, 1]),
            (WOOD_D, [-5, -4, 10, 10]),
            (PAPER, [-4, -3, 8, 8]),
        ]);
        self.canvas.region(
            cargo,
            Rect::new(-4., -3., 8., 8.),
            Rect::new(0., 0., 16., 16.),
            WHITE,
        );
        if several {
            self.parts(&[
                (WOOD_D, [3, 3, 5, 5]),
                (PAPER, [4, 5, 3, 1]),
                (PAPER, [5, 4, 1, 3]),
            ]);
        }
        if foreign {
            self.padlock(-5, -3, LOCKED);
        }
    }

    pub fn order_box(&mut self, foreign: bool) {
        self.parts(&[
            (WOOD_D, [-8, -6, 16, 14]),
            (WOOD, [-7, -5, 14, 12]),
            (Rgba::opaque(0x5E8A5A), [-7, -5, 14, 3]),
            (Rgba::opaque(0x86B07C), [-7, -5, 14, 1]),
            (WOOD_D, [-5, -1, 10, 8]),
            (PAPER, [-4, 0, 8, 6]),
        ]);
        for y in [1, 3, 5] {
            self.parts(&[(TICK, [-3, y, 1, 1]), (INK, [-1, y, 4, 1])]);
        }
        if foreign {
            self.padlock(-5, -3, LOCKED);
        }
    }

    /// Кормушка червя. `pies` — что в ней по порядку: пирог или яблоко.
    pub fn feeder(&mut self, pies: &[bool]) {
        self.parts(&[
            (WOOD_D, [-8, 1, 16, 5]),
            (WOOD, [-7, 2, 14, 3]),
            (WOOD_HI, [-7, 2, 14, 1]),
            (WOOD_D, [-6, 6, 2, 2]),
            (WOOD_D, [4, 6, 2, 2]),
        ]);
        for (k, &pie) in (0..8).zip(pies) {
            // Верхний ряд лежит в ямках нижнего.
            let row = k / 4;
            let (x, y) = (-7 + k % 4 * 4 + row, -2 - row * 3);
            if pie {
                self.parts(&[
                    (Rgba::opaque(0xC8743A), [x, y, 3, 3]),
                    (Rgba::opaque(0xF2C27A), [x, y, 3, 1]),
                ]);
            } else {
                self.parts(&[
                    (APPLE, [x, y, 3, 3]),
                    (APPLE_HI, [x, y, 1, 1]),
                    (Rgba::opaque(0x5CA83A), [x + 1, y - 1, 1, 1]),
                ]);
            }
        }
    }

    /// Нора: вход, украшения и холмик. `bow` — окрас хозяина, `worm` — кто дома,
    /// `away` — червь в рейсе и какую часть пути прошёл.
    pub fn burrow(
        &mut self,
        biome: Biome,
        bow: Rgba,
        decor: u8,
        worm: Option<&Worm>,
        away: Option<f64>,
    ) {
        self.hole();
        if decor >= 2 {
            self.parts(&[
                (EARTH_D, [-11, -6, 1, 14]),
                (OUTLINE, [-13, -9, 5, 4]),
                (FIRE_HI, [-12, -8, 3, 2]),
            ]);
        }
        if decor >= 3 {
            self.parts(&[
                (EARTH_D, [10, -10, 1, 18]),
                (OUTLINE, [11, -10, 5, 4]),
                (bow, [11, -9, 4, 2]),
            ]);
        }
        let mut rise = 0;
        if let Some(worm) = worm {
            let asleep = worm.asleep && !worm.hissing;
            let bob = if asleep {
                3
            } else {
                round(sin(self.time * 2.4)) as i8
            };
            if !asleep {
                rise = (worm.level as i8 - 1) * 2;
            }
            if worm.hissing {
                rise += 3;
            }
            let skin = worm_skin(biome);
            if rise > 0 {
                // Подросший червь высовывается выше: видно ещё колечко.
                let y = bob - 1;
                self.parts(&[
                    (OUTLINE, [-5, y - 3, 11, 7]),
                    (skin[0], [-4, y - 2, 9, 5]),
                    (skin[1], [-4, y - 2, 9, 1]),
                ]);
            }
            self.worm_head(bob - 3 - rise, skin, bow, asleep, worm);
        }
        self.mound();
        if decor >= 1 {
            for x in [-9, -6, 7] {
                self.parts(&[
                    (Rgba::opaque(0x5CA83A), [x, 5, 1, 3]),
                    (Rgba::opaque(0xF7B6CF), [x - 1, 3, 3, 2]),
                    (Rgba::opaque(0xFFD39A), [x, 4, 1, 1]),
                ]);
            }
        }
        if decor >= 4 {
            self.parts(&[
                (OUTLINE, [3, 1, 7, 6]),
                (WOOD_HI, [4, 2, 5, 4]),
                (HEART, [5, 3, 1, 1]),
                (HEART, [7, 3, 1, 1]),
                (HEART, [5, 4, 3, 1]),
                (HEART, [6, 5, 1, 1]),
            ]);
        }
        if let Some(share) = away {
            self.progress(-9., share);
        }
        if worm.is_some_and(|worm| worm.fed) {
            let twinkle = round(sin(self.time * 6.)) as i8;
            self.part([-9, -9 - rise + twinkle, 2, 2], STAR);
            self.part([8, -11 - rise - twinkle, 2, 2], STAR);
        }
    }

    pub(super) fn burrow_icon(&mut self, bow: Rgba) {
        let worm = Worm {
            level: 1,
            gear: 0,
            asleep: false,
            hissing: false,
            fed: false,
        };
        self.hole();
        self.worm_head(-2, worm_skin(Biome::Meadow), bow, false, &worm);
        self.mound();
    }

    fn hole(&mut self) {
        self.parts(&[
            (OUTLINE, [-5, -3, 10, 9]),
            (OUTLINE, [-4, -4, 8, 1]),
            (OUTLINE, [-3, -5, 6, 1]),
            (EARTH_D, [-6, -3, 1, 9]),
            (EARTH_D, [5, -3, 1, 9]),
        ]);
    }

    /// Холмик спереди: он закрывает червя по шею.
    fn mound(&mut self) {
        self.parts(&[
            (EARTH_D, [-8, 3, 16, 5]),
            (Rgba::opaque(0x8A6A50), [-7, 2, 14, 5]),
            (Rgba::opaque(0xA8845F), [-6, 2, 12, 1]),
            (EARTH_D, [-4, 5, 3, 1]),
            (EARTH_D, [2, 4, 2, 1]),
        ]);
    }

    fn worm_head(&mut self, y: i8, skin: [Rgba; 4], bow: Rgba, asleep: bool, worm: &Worm) {
        let [body, dark, belly, spot] = skin;
        let spot = if worm.level >= 3 { STAR } else { spot };
        // Усики — за головой.
        let wag = if asleep {
            0
        } else {
            round(sin(self.time * 5.)) as i8
        };
        self.parts(&[
            (OUTLINE, [-3, y - 7, 1, 3]),
            (spot, [-5 - wag, y - 9, 2, 2]),
            (OUTLINE, [2, y - 7, 1, 3]),
            (spot, [3 + wag, y - 9, 2, 2]),
            (OUTLINE, [-3, y - 6, 7, 11]),
            (OUTLINE, [-4, y - 5, 9, 9]),
            (OUTLINE, [-5, y - 4, 11, 7]),
            (body, [-2, y - 5, 5, 9]),
            (body, [-3, y - 4, 7, 7]),
            (body, [-4, y - 3, 9, 5]),
            (belly, [-3, y, 7, 2]),
            (belly, [-2, y + 2, 5, 1]),
            (body.lightened(0.25), [-2, y - 5, 3, 1]),
        ]);
        for x in [-3, 1] {
            if asleep {
                self.part([x, y - 2, 3, 1], OUTLINE);
            } else {
                self.parts(&[
                    (OUTLINE, [x, y - 2, 1, 1]),
                    (OUTLINE, [x + 1, y - 3, 1, 1]),
                    (OUTLINE, [x + 2, y - 2, 1, 1]),
                ]);
            }
        }
        self.part([-1, y, 3, 1], dark);
        if worm.gear > 0 {
            let fang = Rgba::opaque(if worm.gear >= 2 { 0x7FE6D2 } else { 0xC6CCD8 });
            self.parts(&[
                (OUTLINE, [-2, y + 1, 4, 4]),
                (fang, [-1, y + 1, 2, 2]),
                (fang.darkened(0.2), [-1, y + 3, 1, 1]),
            ]);
        }
        self.parts(&[
            (OUTLINE, [4, y - 6, 5, 4]),
            (bow, [5, y - 5, 1, 2]),
            (bow, [7, y - 5, 1, 2]),
            (bow.darkened(0.3), [6, y - 5, 1, 1]),
        ]);
    }
}

const RIM: Rgba = Rgba::opaque(0xC08A58);
const RIM_D: Rgba = Rgba::opaque(0x8E5E36);

/// Тело, тень, брюшко и пятна червя края (`BiomeStyle.WORMS`).
fn worm_skin(biome: Biome) -> [Rgba; 4] {
    match biome {
        Biome::Meadow => [0xC9779E, 0x8E4A72, 0xE8A7C2, 0x7FE6D2],
        Biome::Snow => [0xBFDDF2, 0x7EA6CC, 0xF2FAFF, 0x8CF0FF],
        Biome::Mushroom => [0x9A72D0, 0x6A4AA8, 0xCDB6E6, 0xB5FF6A],
        Biome::City => [0xA08C78, 0x6A5A4C, 0xCDBFA8, 0xFFE27A],
        Biome::Mountains => [0x8E929C, 0x5C6068, 0xB8BCC4, 0x7FE6D2],
        Biome::Hell => [0xC4482E, 0x7A2418, 0xFF9A5C, 0xFFE27A],
        Biome::Forest => [0x9A7650, 0x6A4E34, 0xC8A880, 0x86B65A],
        Biome::Bones => [0xE2D2AE, 0xA8906A, 0xF4EAD2, 0xF2B84A],
    }
    .map(Rgba::opaque)
}
