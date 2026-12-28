//! Свет: горелки, оптика, лампы и цветы.

use super::{inset, Pen, Place, BODY, LAMP_OFF};
use crate::{
    art::pal::{BEAM, BED as SOOT, BIO, FRAME, HAZARD, LAVA_HI, METAL, METAL_D, METAL_HI, SCREEN},
    catalog::{balance::SIREN_RECHARGE, Rgba},
    math::{floor, round, sin, Vec2},
    pixels::Image,
};
use alloc::rc::Rc;

/// Чем светят цветок и фонарик: ничем, одним цветом луча или радугой.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Glow {
    None,
    Beam(u8),
    Rainbow,
}

/// Порядок радуги в масках луча (`Beams.RAINBOW`).
pub(crate) const RAINBOW: [usize; 6] = [1, 3, 2, 6, 4, 5];

impl Glow {
    /// Цвет сейчас. `shift` — номер лепестка: у радуги они разные.
    fn color(self, time: f64, shift: i32) -> Option<Rgba> {
        match self {
            Self::None => None,
            Self::Beam(color) => Some(BEAM[usize::from(color)]),
            Self::Rainbow => {
                let turn = (floor(time * 1.5) + shift).rem_euclid(6);
                Some(BEAM[RAINBOW[turn as usize]])
            }
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Burner {
    pub dir: u8,
    /// Цвет топлива в топке, 0 — пусто.
    pub color: u8,
    /// Выключена рубильником или лучом.
    pub off: bool,
    /// Сколько осталось от текущей единицы топлива, 0…1.
    pub burn: f64,
    /// Единиц в запасе.
    pub stock: usize,
}

#[derive(Clone, Copy, Debug)]
pub struct Ember {
    pub dir: u8,
    pub color: u8,
    pub on: bool,
    /// Горит от солнца, уголь не тратится.
    pub sunny: bool,
    pub coal: usize,
}

/// Росток света.
#[derive(Clone, Copy, Debug)]
pub struct Bud {
    /// Рост от сбора до цветка, 0…1.
    pub grow: f64,
    /// С него уже собирали лепестки: ниже бутона он не опускается.
    pub picked: bool,
    /// Цвет бутона или раскрытого цветка.
    pub tint: Glow,
    pub open: bool,
    /// Цвет луча, который на него лёг. 0 — темно.
    pub lit: u8,
    /// Цветок того же цвета, что роща за озером: в серединке глазки, а отзывается роща — он светлеет вместе с ней.
    pub voice: Option<f64>,
}

#[derive(Clone, Copy, Debug)]
pub struct Screen {
    /// Восемь рядов по восемь точек, старший бит слева.
    pub dots: [u8; 8],
    pub color: u8,
    /// Есть ли сосед справа, снизу, слева и сверху. К нему рамки нет.
    pub joined: [bool; 4],
    /// Цвет первой вспышки, если знак встанет сюда. 0 — вспышки не было.
    pub first: u8,
}

/// Носик горелки и накопителя. Последние четыре — диагонали.
const NOZZLES: [Place; 8] = [
    [6, -2, 3, 4],
    [-2, 6, 4, 3],
    [-9, -2, 3, 4],
    [-2, -9, 4, 3],
    [5, 5, 3, 3],
    [-8, 5, 3, 3],
    [-8, -8, 3, 3],
    [5, -8, 3, 3],
];
const GLASS: Rgba = Rgba::rgb(0.78, 0.90, 0.96);
const DARK_GLASS: Rgba = Rgba::opaque(0x3A4658);
const BRASS: Rgba = Rgba::opaque(0xC8743A);
pub(crate) const STEM: Rgba = Rgba::opaque(0x4E9A4A);
pub(crate) const STEM_D: Rgba = Rgba::opaque(0x356E3A);
pub(crate) const LEAF: Rgba = Rgba::opaque(0x7ACB3A);
const SOIL: Rgba = Rgba::opaque(0x6A4A36);
pub(crate) const PALE: Rgba = Rgba::opaque(0xFFF3B0);

fn beam(color: u8) -> Rgba {
    BEAM[usize::from(color & 7)]
}

impl Pen<'_> {
    pub fn burner(&mut self, look: &Burner) {
        let filled = look.burn > 0. && look.color != 0;
        let hot = filled && !look.off;
        let flame = if hot { beam(look.color) } else { SOOT };
        self.body(BODY, true, true);
        self.parts(&[(FRAME, [-5, -3, 8, 7]), (flame, [-4, -2, 6, 5])]);
        if hot {
            // Три языка дышат, иначе топка — неподвижный прямоугольник.
            for i in 0..3 {
                let wave = sin(self.time * 9. + f64::from(i)) * 2.;
                let tall = (2 + wave as i8).max(1);
                self.part([-3 + i * 2, 3 - tall, 2, tall], flame.lightened(0.3));
            }
        }
        self.nozzle(look.dir, FRAME);
        let gauge = if hot { flame } else { LAVA_HI };
        if filled {
            let level = round(5. * look.burn.min(1.)) as i8;
            self.parts(&[(SOOT, [5, -1, 2, 5]), (gauge, [5, 4 - level, 2, level])]);
        }
        for i in 0..look.stock.min(4) as i8 {
            self.part([5, -4 - 2 * i, 2, 1], gauge);
        }
        let lamp = match (look.off, hot) {
            (true, _) => LAMP_OFF,
            (_, true) => flame,
            _ => SCREEN,
        };
        self.lamp(-5., -5., lamp);
    }

    fn nozzle(&mut self, dir: u8, inside: Rgba) {
        let tip = NOZZLES[usize::from(dir & 7)];
        self.parts(&[(METAL_D, tip), (inside, inset(tip))]);
    }

    pub fn ember(&mut self, look: &Ember) {
        const TIPS: [Place; 4] = [[5, -3, 3, 3], [-1, 7, 3, 2], [-8, -3, 3, 3], [-1, -9, 3, 2]];
        let flame = beam(look.color);
        let glass = if look.on {
            flame.darkened(0.55)
        } else {
            SCREEN
        };
        self.parts(&[
            (FRAME, [-6, 2, 12, 6]),
            (METAL_D, [-5, 3, 10, 4]),
            (FRAME, [-5, -7, 10, 10]),
            (glass, [-4, -6, 8, 8]),
        ]);
        if look.on {
            let tall = 4 + round(sin(self.time * 7.)) as i8;
            self.part([-1, 1 - tall, 3, tall], flame);
            self.part([0, -tall, 1, 1], flame.lightened(0.5));
        }
        let tip = TIPS[usize::from(look.dir & 3)];
        let hole = if tip[3] > 2 { inset(tip) } else { tip };
        self.parts(&[(METAL_D, tip), (if look.on { flame } else { FRAME }, hole)]);
        if look.sunny && look.on {
            self.part([-6, -10, 2, 2], LAVA_HI);
            return;
        }
        for i in 0..look.coal.min(4) as i8 {
            self.part([-5 + 3 * i, 6, 2, 1], if look.on { flame } else { SOOT });
        }
    }

    pub fn collector(&mut self, dir: u8, on: bool) {
        const TIPS: [Place; 4] = [[6, -1, 3, 3], [-1, 7, 3, 2], [-9, -1, 3, 3], [-1, -8, 3, 2]];
        let glass = if on { GLASS } else { SCREEN };
        self.parts(&[
            (FRAME, [-7, -6, 14, 6]),
            (glass, [-6, -5, 12, 4]),
            (glass.lightened(0.25), [-6, -5, 3, 1]),
            (METAL_D, [-1, 0, 2, 3]),
        ]);
        self.body([-6, 3, 12, 5], true, false);
        let tip = TIPS[usize::from(dir & 3)];
        self.parts(&[
            (METAL_D, tip),
            (if on { Rgba::WHITE } else { FRAME }, inset(tip)),
        ]);
        if on {
            self.part([-1, -11, 3, 3], LAVA_HI);
        }
    }

    /// `stored` — запас 0…1, `giving` — рубильник на «отдавать», `shines` — луч выходит.
    pub fn accumulator(&mut self, dir: u8, color: u8, stored: f64, giving: bool, shines: bool) {
        let gauge = if color == 0 { SCREEN } else { beam(color) };
        self.body(BODY, true, false);
        self.part([-3, -5, 4, 10], SOOT);
        let level = round(10. * stored.clamp(0., 1.)) as i8;
        if level > 0 {
            self.part([-3, 5 - level, 4, level], gauge);
        }
        self.nozzle(dir & 3, if shines { beam(color) } else { FRAME });
        let lamp = match (giving, stored > 0.) {
            (true, true) => gauge,
            (true, false) => LAMP_OFF,
            _ => SCREEN,
        };
        self.lamp(4., -5., lamp);
    }

    /// `half` — полупрозрачное: часть луча идёт сквозь стекло.
    pub fn mirror(&mut self, dir: u8, half: bool) {
        const STRIPE: Rgba = Rgba::rgb(0.92, 0.96, 1.0);
        let (slash, shallow) = (dir % 2 == 0, dir & 7 >= 4);
        self.body(BODY, true, false);
        if half {
            for x in (-6..7_i8).filter(|x| x.rem_euclid(4) < 2) {
                let y = if slash { -x } else { x };
                let y = if shallow { y.div_euclid(2) } else { y };
                self.parts(&[
                    (FRAME, [x, y, 1, 1]),
                    (STRIPE, [x, y - 1, 1, 1]),
                    (BEAM[6], [x + 1, y, 1, 1]),
                ]);
            }
            let side = if slash { -4 } else { 4 };
            self.part([side - 1, -5, 2, 2], BEAM[6]);
            self.part([-side - 1, 3, 2, 2], BEAM[6]);
        } else if shallow {
            // Пологая полоска: на две точки вбок одна вверх. От крутой её отличишь без слов.
            for i in -3..4_i8 {
                let y = f64::from(if slash { -i } else { i });
                for k in [-0.5, 0.5] {
                    let x = f64::from(i * 2) + k;
                    self.rect(x, y, 1., 1., FRAME);
                    self.rect(x, y - 1., 1., 1., STRIPE);
                }
            }
            self.part([5, if slash { -3 } else { 2 }, 2, 2], STRIPE);
        } else {
            let shade = STRIPE.darkened(0.15);
            for x in -6..7 {
                let (y, side) = if slash { (-x, 1) } else { (x, -1) };
                self.parts(&[
                    (FRAME, [x, y, 1, 1]),
                    (STRIPE, [x, y - 1, 1, 1]),
                    (shade, [x + side, y, 1, 1]),
                ]);
            }
            self.part([4, if slash { -5 } else { 4 }, 2, 2], STRIPE);
        }
    }

    /// Остриё смотрит туда, куда уйдёт красный луч.
    pub fn prism(&mut self, dir: u8) {
        const TIPS: [(f32, f32); 4] = [(4., 0.), (0., 4.), (-4., 0.), (0., -4.)];
        let corner = |turn: u8| TIPS[usize::from((dir + turn) & 3)];
        let (tip, left, right) = (corner(0), corner(3), corner(1));
        self.body(BODY, true, false);
        let dot = |pen: &mut Self, (x, y): (f32, f32), size: f64, color: Rgba| {
            pen.rect(f64::from(x) - 1., f64::from(y) - 1., size, size, color);
        };
        for i in 0..5_u8 {
            let t = f64::from(i) / 4.;
            let between = |from: (f32, f32), to: (f32, f32), t: f64| {
                let t = t as f32;
                (from.0 + (to.0 - from.0) * t, from.1 + (to.1 - from.1) * t)
            };
            let at = between(between(left, right, t), tip, 1. - t * 0.15);
            dot(self, at, 2., if i % 2 == 0 { GLASS } else { FRAME });
        }
        dot(self, tip, 3., GLASS);
        for (x, y) in [left, right] {
            self.rect(x.into(), y.into(), 2., 2., FRAME);
        }
        for (at, color) in [(tip, BEAM[1]), (left, BEAM[2]), (right, BEAM[4])] {
            dot(self, at, 2., color);
        }
    }

    /// `color` — что сейчас смешалось, 0 — ничего.
    pub fn mixer(&mut self, dir: u8, color: u8) {
        const FACES: [(i8, i8); 4] = [(4, -2), (-2, 4), (-7, -2), (-2, -7)];
        let mix = if color == 0 { SCREEN } else { beam(color) };
        self.body(BODY, true, false);
        for (side, (x, y)) in (0..).zip(FACES) {
            let eye = if side == dir & 3 { mix } else { SCREEN };
            self.parts(&[(FRAME, [x, y, 3, 3]), (eye, [x + 1, y + 1, 1, 1])]);
        }
        self.parts(&[(FRAME, [-2, -2, 4, 4]), (mix, [-1, -1, 2, 2])]);
    }

    /// `lit` — сквозь стекло идёт луч.
    pub fn color_glass(&mut self, filter: u8, lit: bool) {
        let tint = beam(filter);
        let shade = |dark: f64, light: Rgba| if lit { light } else { tint.darkened(dark) };
        self.parts(&[
            (FRAME, [-7, -7, 14, 14]),
            (shade(0.55, tint), [-6, -6, 12, 12]),
            (tint.lightened(0.35), [-6, -6, 12, 1]),
            (shade(0.25, Rgba::WHITE), [-5, -4, 1, 5]),
            (shade(0.35, Rgba::WHITE), [3, 2, 2, 2]),
        ]);
    }

    /// `flash` — красный маяк только что выстрелил.
    pub fn pharos(&mut self, color: u8, lens: bool, flash: bool) {
        let glass = if color == 0 { SCREEN } else { beam(color) };
        self.body([-7, -1, 14, 9], color != 0, true);
        self.parts(&[
            (FRAME, [-2, -6, 4, 4]),
            (FRAME, [-5, -8, 10, 4]),
            (glass, [-4, -7, 8, 2]),
        ]);
        if lens {
            self.part([-6, -9, 12, 1], Rgba::rgb(0.95, 0.97, 1.0));
            self.part([-1, -10, 2, 2], Rgba::rgb(1.0, 0.98, 0.85));
        }
        match color {
            1 if flash => self.part([-3, -10, 6, 2], glass),
            2 => self.part([-3, -7, 2, 1], glass.lightened(0.3)),
            3 => self.part([-8, -12, 16, 6], glass.alpha(0.18)),
            4 => self.parts(&[(glass, [-6, -11, 2, 2]), (glass, [4, -11, 2, 2])]),
            7 => self.part([-1, -11, 2, 2], Rgba::WHITE),
            _ => (),
        }
    }

    /// `charge` — накоплено секунд заряда.
    pub fn siren(&mut self, charge: f64, charging: bool) {
        let ready = charge >= SIREN_RECHARGE - 0.01;
        self.body([-7, -6, 14, 14], charging || ready, true);
        self.parts(&[
            (FRAME, [-5, -10, 10, 4]),
            (METAL_D, [-3, -12, 6, 3]),
            (HAZARD, [-1, -14, 2, 3]),
        ]);
        let lamp = match (ready, charging) {
            (true, _) => BIO,
            (_, true) => HAZARD,
            _ => LAMP_OFF,
        };
        self.lamp(4., -3., lamp);
        self.part([-5, 2, 8, 3], SOOT);
        let share = (charge / SIREN_RECHARGE).clamp(0., 1.);
        let scale = if charging || ready { lamp } else { METAL_HI };
        self.rect(-5., 2., 8. * share, 3., scale);
    }

    /// Радужное ядро. `arcs` — цвета дуг по порядку и горит ли каждая, `relay` — сигнал пошёл.
    pub fn rainbow_core(&mut self, arcs: &[(u8, bool)], relay: bool) {
        const DIM: Rgba = Rgba::rgb(0.42, 0.44, 0.48).alpha(0.85);
        self.parts(&[
            (FRAME, [-7, -3, 14, 11]),
            (SCREEN, [-6, -2, 12, 9]),
            (METAL_D, [-6, -2, 12, 1]),
        ]);
        let full = !arcs.is_empty() && arcs.iter().all(|&(_, lit)| lit);
        let pulse = if full {
            0.55 + 0.45 * sin(self.time * 6.)
        } else {
            1.
        };
        for (k, &(color, lit)) in arcs.iter().enumerate() {
            let x = arcs.len() as f64 * -1.5 + k as f64 * 3.;
            if !lit {
                self.rect(x, -14., 2., 6., DIM);
                continue;
            }
            let ink = if full {
                beam(color).alpha(pulse)
            } else {
                beam(color)
            };
            self.rect(x, -14., 2., 6., ink);
            self.rect(x, -17., 2., 2., ink);
            self.rect(x - 1., -19., 2., 2., ink);
            self.rect(x + 1., -19., 2., 2., ink);
        }
        if full {
            self.part([-2, 1, 4, 3], Rgba::WHITE.alpha(0.35 + 0.4 * pulse));
        }
        if relay {
            self.part([-1, -8, 2, 2], Rgba::WHITE);
        }
    }

    pub(super) fn rainbow_core_icon(&mut self) {
        self.parts(&[
            (FRAME, [-7, 0, 14, 8]),
            (SCREEN, [-6, 1, 12, 6]),
            (METAL_D, [-6, 1, 12, 1]),
            (Rgba::WHITE.alpha(0.9), [-2, 3, 4, 3]),
        ]);
        for ((k, tall), color) in (0..).zip([3, 5, 6, 6, 5, 3]).zip(RAINBOW) {
            self.part([-6 + k * 2, -1 - tall, 2, tall], BEAM[color]);
        }
    }

    /// `halo` — ореол. У значка его нет.
    pub fn signal_lamp(&mut self, color: u8, halo: bool) {
        self.parts(&[(FRAME, [-5, 4, 10, 4]), (BRASS, [-4, 4, 8, 2])]);
        let glass = if color == 0 { DARK_GLASS } else { beam(color) };
        if color != 0 && halo {
            let middle = Vec2::new(0., -3.);
            self.canvas.disk(middle, 11., glass.alpha(0.18));
            self.canvas.disk(middle, 7., glass.alpha(0.25));
        }
        self.parts(&[(FRAME, [-4, -8, 8, 12]), (glass, [-3, -7, 6, 10])]);
        if color == 0 {
            self.part([-2, -6, 1, 3], FRAME);
        } else {
            self.part([-2, -6, 2, 3], glass.lightened(0.6));
        }
    }

    /// Фонарик-цветок. `halo` — ореол, у значка его нет.
    pub fn flower_lamp(&mut self, petal: Glow, halo: bool) {
        let color = petal.color(self.time, 0);
        let glass = color.unwrap_or(DARK_GLASS);
        self.parts(&[
            (STEM, [-1, 5, 2, 3]),
            (STEM.lightened(0.15), [1, 6, 3, 1]),
            (FRAME, [-5, 3, 10, 2]),
            (BRASS, [-4, 3, 8, 1]),
        ]);
        if color.is_some() && halo {
            let glow = 0.20 + 0.06 * sin(self.time * 2.2);
            let middle = Vec2::new(0., -2.);
            self.canvas.disk(middle, 12., glass.alpha(glow * 0.5));
            self.canvas.disk(middle, 8., glass.alpha(glow));
        }
        self.parts(&[
            (FRAME, [-4, -6, 8, 9]),
            (FRAME, [-5, -4, 10, 5]),
            (glass, [-3, -5, 6, 7]),
            (glass, [-4, -3, 8, 3]),
        ]);
        if color.is_some() {
            self.parts(&[
                (glass.lightened(0.55), [-1, -3, 2, 3]),
                (glass.lightened(0.35), [-3, -4, 1, 3]),
                (glass.darkened(0.18), [2, -1, 2, 2]),
            ]);
        } else {
            self.part([-3, -4, 1, 3], FRAME);
        }
        self.parts(&[(BRASS, [-2, -8, 4, 2]), (FRAME, [-2, -8, 4, 1])]);
    }

    /// `icon` — бутон внутри клетки, без ореола.
    pub fn light_bud(&mut self, look: &Bud, icon: bool) {
        let sprout = !icon && !look.open && !look.picked && look.grow < 1. / 3.;
        let color = look.tint.color(self.time, 0).unwrap_or(PALE);
        let top = match (sprout, look.open) {
            (true, _) => 1,
            (_, true) => -7,
            _ if icon => -1,
            _ => -2 - round(4. * look.grow.clamp(0., 1.)) as i8,
        };
        let shade = LEAF.darkened(0.12);
        self.parts(&[
            (SOIL, [-5, 6, 10, 2]),
            (SOIL.lightened(0.12), [-4, 5, 8, 1]),
            (STEM, [-1, top, 2, 5 - top]),
            (STEM_D, [0, top, 1, 5 - top]),
            (LEAF, [-4, 3, 3, 2]),
            (LEAF, [-5, 2, 2, 1]),
            (shade, [1, 3, 3, 2]),
            (shade, [3, 2, 2, 1]),
        ]);
        if !sprout && !icon {
            self.parts(&[(LEAF, [1, -1, 3, 1]), (shade, [-4, 0, 3, 1])]);
        }
        if look.lit != 0 && !look.open && !icon {
            // Луч лёг на росток: отклик виден сразу, а не через минуты роста.
            let pulse = 0.18 + 0.07 * sin(self.time * 4.);
            let head = Vec2::new(0., f64::from(top) - 1.);
            self.canvas.disk(head, 8., beam(look.lit).alpha(pulse));
        }
        if sprout {
            self.parts(&[
                (color, [-1, top - 2, 2, 2]),
                (color.lightened(0.4), [-1, top - 2, 1, 1]),
            ]);
        } else if look.open {
            self.blossom(look, color, top - 4);
        } else {
            let big = icon || look.grow >= 2. / 3.;
            let (half, tall) = if big { (3, 7) } else { (2, 5) };
            let rim = color.darkened(0.12);
            self.parts(&[
                (rim, [-half, top - tall + 1, half * 2, tall - 1]),
                (rim, [1 - half, top - tall, half * 2 - 2, 1]),
                (color, [1 - half, top - tall + 1, half - 1, tall - 2]),
                (
                    color.lightened(0.4),
                    [1 - half, top - tall + 1, 1, tall - 3],
                ),
                (STEM_D, [-half - 1, top - 1, half * 2 + 2, 1]),
                (STEM_D, [-half, top - 2, 1, 1]),
                (STEM_D, [half - 1, top - 2, 1, 1]),
            ]);
        }
        if look.grow > 0. && !look.open && !icon {
            self.progress(9., look.grow);
        }
    }

    /// Пять лепестков вокруг светлой середины. У радужного каждый своего цвета.
    fn blossom(&mut self, look: &Bud, color: Rgba, y: i8) {
        let glow = 0.20 + 0.07 * sin(self.time * 2.4);
        let head = Vec2::new(0., y.into());
        self.canvas.disk(head, 13., color.alpha(glow * 0.55));
        self.canvas.disk(head, 9., color.alpha(glow));
        let petals = [(0, -5), (5, -1), (3, 4), (-3, 4), (-5, -1)];
        for (k, (dx, dy)) in (0..).zip(petals) {
            let petal = look.tint.color(self.time, k).unwrap_or(color);
            let (x, y) = (dx - 2, y + dy - 2);
            self.parts(&[
                (petal.darkened(0.1), [x, y, 4, 4]),
                (petal, [x, y, 3, 3]),
                (petal.lightened(0.45), [x, y, 1, 1]),
            ]);
        }
        self.parts(&[(Rgba::WHITE, [-2, y - 2, 4, 4]), (PALE, [-1, y - 1, 2, 2])]);
        if let Some(voice) = look.voice {
            self.parts(&[(SOIL, [-1, y - 1, 1, 2]), (SOIL, [1, y - 1, 1, 2])]);
            if voice > 0. {
                self.canvas.disk(head, 11., color.alpha(0.45 * voice));
            }
        }
    }

    /// Экран 8 × 8 точек. `back` — матрица погасших точек из [`screen_back`].
    pub fn screen(&mut self, back: &Rc<Image>, look: &Screen) {
        const EDGES: [Place; 4] = [
            [8, -9, 1, 18],
            [-9, 8, 18, 1],
            [-9, -9, 1, 18],
            [-9, -9, 18, 1],
        ];
        self.canvas.picture(back, Vec2::new(-8., -8.), Rgba::WHITE);
        self.dots((-8, -8), &look.dots, beam(look.color));
        for (side, joined) in look.joined.into_iter().enumerate() {
            if !joined {
                self.part(EDGES[side], if side == 3 { METAL } else { METAL_D });
            }
        }
        if look.first != 0 {
            self.part([-6, 6, 12, 2], beam(look.first));
        }
    }

    pub(super) fn screen_icon(&mut self) {
        const LETTER_A: [u8; 8] = [56, 68, 68, 124, 68, 68, 68, 0];
        self.body(BODY, true, false);
        self.part([-7, -7, 14, 14], SCREEN);
        self.dots((-8, -7), &LETTER_A, BEAM[2]);
    }

    /// Точки знака, соседние в ряду — одним прямоугольником.
    fn dots(&mut self, (left, top): (i8, i8), rows: &[u8; 8], color: Rgba) {
        for (y, &row) in (0..).zip(rows) {
            let mut x = 0;
            while x < 8 {
                let run = (row << x).leading_ones() as i8;
                if run > 0 {
                    self.part([left + x * 2, top + y * 2, run * 2, 2], color);
                }
                x += run + 1;
            }
        }
    }
}

/// Погасшая матрица экрана.
pub fn screen_back() -> Image {
    let mut back = Image::new(16, 16);
    for y in 0..16 {
        for x in 0..16 {
            let dot = x % 2 == 0 && y % 2 == 0;
            back.set(x, y, if dot { SCREEN.lightened(0.07) } else { SCREEN });
        }
    }
    back
}
