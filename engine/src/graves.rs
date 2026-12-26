//! Рисунок могилки (scripts/entities/grave.gd). Камень с холмиком запекается один раз, а огонёк
//! свечки, пузырьки, искры, цветы и пыль живут поверх него.
//!
//! Форму, гравировку и украшение выбирает номер могилки, поэтому двух одинаковых не бывает.

use crate::{
    canvas::{Canvas, Draw, Rect},
    cat::Look,
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::{edge, Grid, Image, Sheet},
    terrain::Biome,
    world::{Grave, Spot, DUST},
};
use alloc::{rc::Rc, vec::Vec};

/// Лист рисунка вокруг подножия.
pub const AREA: Rect = Rect::new(-18., -36., 36., 38.);

const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const WHITE: Rgba = Rgba::WHITE;
const GRASS: Rgba = Rgba::opaque(0x7CC25A);
const PETAL: Rgba = Rgba::opaque(0xF7B6CF);
const HEART: Rgba = Rgba::opaque(0xFFD39A);

#[derive(Clone, Copy, PartialEq)]
enum Shape {
    Round,
    Cross,
    Obelisk,
    Paw,
    Heart,
    Fish,
}

/// Что вырезано на камне.
#[derive(Clone, Copy)]
enum Sign {
    Paw,
    Fish,
    Heart,
    Nine,
    Star,
    Moon,
}

/// Что лежит рядом.
#[derive(Clone, Copy, PartialEq)]
enum Decor {
    Candle,
    Fishbone,
    Yarn,
    Mouse,
    Milk,
    Bell,
    Nothing,
}

/// Основа, тень, блик и свой цвет места.
fn tones(spot: Spot) -> [Rgba; 4] {
    let tones = match spot {
        Spot::Meadow => [0xA49CB0, 0x746C82, 0xCEC6DA, 0x7CC25A],
        Spot::Snow => [0xB4C0D2, 0x7E8CA4, 0xE2EAF4, 0xF6FAFF],
        Spot::Mushroom => [0xF2E6D0, 0xC8B89E, 0xFFF8EC, 0xE0483E],
        Spot::Cave => [0x7B6786, 0x4E3F5C, 0xA08AAE, 0x7FE6D2],
        Spot::Deep => [0x3A2E44, 0x1E1626, 0x5A4A66, 0xFF9A4A],
        Spot::Water => [0xF4C8B8, 0xC8907E, 0xFFE8E0, 0x3FA37A],
        Spot::Lava | Spot::Ash => [0x4A3A38, 0x241A1A, 0x6A5450, 0xFF7A30],
        Spot::Village => [0xA86E44, 0x7A4A2C, 0xC89260, 0xE03A5A],
        Spot::Camp => [0xC8C2B8, 0x8A847C, 0xECE6DC, 0x7FE6D2],
        Spot::Peak => [0x9CA3B4, 0x6C7386, 0xC8CEDC, 0xF6FAFF],
        Spot::City => [0xBDB6C6, 0x8A8496, 0xE4DEEC, 0xFFD84A],
        Spot::Forest => [0x8A9A8A, 0x5E6E60, 0xB4C4B4, 0x4E8A3E],
        Spot::Bones => [0xD8B88A, 0xA88A60, 0xF0D8B0, 0xEDE2C8],
    };
    tones.map(Rgba::opaque)
}

fn decor(grave: &Grave) -> Decor {
    use Decor::*;
    grave.pick(&[Candle, Fishbone, Yarn, Mouse, Milk, Bell, Nothing], 5)
}

/// Камень с холмиком. `biome` — край: в Грибном лесу трава лиловая.
pub fn bake(grave: &Grave, biome: Biome) -> Image {
    let mut mason = Mason {
        sheet: Sheet::new(AREA),
        grave,
        tones: tones(grave.spot),
    };
    mason.carve(biome);
    mason.sheet.image
}

struct Mason<'a> {
    sheet: Sheet,
    grave: &'a Grave,
    tones: [Rgba; 4],
}

type Bar = (f64, f64, f64, f64);

impl Mason<'_> {
    fn bar(&mut self, (x, y, w, h): Bar, color: Rgba) {
        self.sheet.bar(x, y, w, h, color);
    }

    fn bars(&mut self, bars: &[Bar], color: Rgba) {
        for &bar in bars {
            self.bar(bar, color);
        }
    }

    fn circle(&mut self, x: f64, y: f64, radius: f64, color: Rgba) {
        self.sheet.circle(Vec2::new(x, y), radius, color);
    }

    fn polygon(&mut self, points: &[(f64, f64)], color: Rgba) {
        let points: Vec<_> = points.iter().map(|&(x, y)| Vec2::new(x, y)).collect();
        self.sheet.polygon(&points, color);
    }

    fn carve(&mut self, biome: Biome) {
        use Shape::*;
        let spot = self.grave.spot;
        // Холмик земли, а на дне озера — песка.
        let mound = Rgba::opaque(if spot == Spot::Water {
            0xC8A878
        } else {
            0x8A6A50
        });
        self.bar((-11., -2., 22., 3.), edge(mound));
        self.bar((-10., -2., 20., 2.), mound);
        match spot {
            Spot::Mushroom => self.mushroom(),
            Spot::Cave => self.cairn(),
            Spot::Water => self.shell(),
            _ => self.stone(
                self.grave
                    .pick(&[Round, Cross, Obelisk, Paw, Heart, Fish], 3),
            ),
        }
        self.decor();
        let grass = match spot {
            Spot::Meadow | Spot::Village | Spot::Camp | Spot::Mushroom | Spot::City
                if biome == Biome::Mushroom =>
            {
                Rgba::opaque(0x9A72D0)
            }
            Spot::Meadow | Spot::Village | Spot::Camp | Spot::Mushroom | Spot::City => GRASS,
            _ => return,
        };
        for x in [-9., -6., 5., 8.] {
            self.bars(&[(x, -4., 1., 2.), (x + 1., -3., 1., 1.)], grass);
        }
    }

    /// Камень: контур, блик слева, тень справа, гравировка и бантик.
    fn stone(&mut self, shape: Shape) {
        let [base, dark, light, accent] = self.tones;
        let mut parts: &[Bar] = &[];
        let mut face = (0., -12.);
        match shape {
            Shape::Cross => {
                parts = &[(-2., -26., 5., 24.), (-7., -21., 15., 5.)];
                face = (0., -10.);
            }
            Shape::Obelisk => {
                let outer = [(-6., -2.), (6., -2.), (4., -24.), (0., -30.), (-4., -24.)];
                let inner = [(-5., -2.), (5., -2.), (3., -24.), (0., -29.), (-3., -24.)];
                self.polygon(&outer, OUTLINE);
                self.polygon(&inner, base);
                self.bar((-4., -22., 1., 19.), light);
                self.bar((3., -22., 1., 19.), dark);
            }
            Shape::Heart => {
                self.circle(-3.5, -14.5, 4.2, OUTLINE);
                self.circle(3.5, -14.5, 4.2, OUTLINE);
                self.polygon(&[(-8., -15.), (8., -15.), (0., -5.)], OUTLINE);
                self.circle(-3.5, -14.5, 3.4, base);
                self.circle(3.5, -14.5, 3.4, base);
                self.polygon(&[(-7., -14.), (7., -14.), (0., -6.)], base);
                parts = &[(-2., -6., 5., 4.)];
                face = (0., -13.);
            }
            Shape::Fish => {
                self.circle(-1., -14., 6.5, OUTLINE);
                self.polygon(&[(4., -14.), (10., -20.), (10., -8.)], OUTLINE);
                self.circle(-1., -14., 5.5, base);
                self.polygon(&[(4., -14.), (9., -18.), (9., -10.)], base);
                self.bar((-5., -16., 1., 1.), OUTLINE);
                parts = &[(-3., -8., 5., 6.)];
                face = (-1., -13.);
            }
            Shape::Round | Shape::Paw => {
                parts = &[(-6., -18., 13., 16.)];
                self.circle(0.5, -18., 7.2, OUTLINE);
                if shape == Shape::Paw {
                    self.toes(2.6, OUTLINE);
                }
            }
        }
        for &(x, y, w, h) in parts {
            self.bar((x - 1., y - 1., w + 2., h + 2.), OUTLINE);
        }
        if matches!(shape, Shape::Round | Shape::Paw) {
            self.circle(0.5, -18., 6.2, base);
            if shape == Shape::Paw {
                self.toes(1.7, base);
            }
        }
        for &(x, y, w, h) in parts {
            self.bar((x, y, w, h), base);
            self.bar((x, y, 1., h), light);
            self.bar((x + w - 1., y, 1., h), dark);
        }
        self.engrave(face, self.sign(), dark);
        match self.grave.spot {
            Spot::Snow | Spot::Peak => {
                // Снежная шапка лежит на верху формы.
                let top = match shape {
                    Shape::Round => -25.,
                    Shape::Paw => -28.,
                    Shape::Cross => -27.,
                    Shape::Obelisk => -30.,
                    Shape::Heart => -19.,
                    Shape::Fish => -21.,
                };
                let thin = matches!(shape, Shape::Cross | Shape::Obelisk);
                let half = if thin { 2. } else { 5. };
                self.bar((-half, top, half * 2. + 1., 2.), accent);
                self.bar((-half + 1., top - 1., half * 2. - 1., 1.), accent);
            }
            spot @ (Spot::Deep | Spot::Lava | Spot::Ash) => {
                let hot = if spot == Spot::Deep {
                    0xFF9A5C
                } else {
                    0xFF7A30
                };
                let cracks = [(-3., -9., 1., 3.), (-2., -11., 1., 2.), (2., -6., 1., 3.)];
                self.bars(&cracks, Rgba::opaque(hot));
            }
            Spot::Bones => {
                self.bar((8., -3., 8., 3.), OUTLINE);
                self.bar((9., -2., 6., 1.), accent);
            }
            Spot::Forest => {
                // Мох у подножия и шишка рядом.
                self.bar((-8., -3., 17., 2.), accent);
                self.bar((-6., -4., 5., 1.), accent.lightened(0.25));
                self.bar((10., -5., 3., 4.), OUTLINE);
                self.bar((11., -4., 1., 2.), Rgba::opaque(0x9A6A3E));
            }
            Spot::Camp => self.bar((-5., -8., 11., 1.), Rgba::opaque(0xE3B341)),
            Spot::City => {
                // Кирпичный постамент, как клумбы у городских домов.
                self.bar((-9., -6., 19., 5.), OUTLINE);
                self.bar((-8., -5., 17., 3.), Rgba::opaque(0xB5654A));
                self.bar((-8., -5., 17., 1.), Rgba::opaque(0xD08A6A));
                let seams = [(-3., -4., 1., 2.), (3., -4., 1., 2.)];
                self.bars(&seams, Rgba::opaque(0x8E4A36));
            }
            _ => {}
        }
        let bow = self.coat();
        self.bar((-8., -20., 5., 4.), OUTLINE);
        self.bars(&[(-7., -19., 1., 2.), (-5., -19., 1., 2.)], bow);
        self.bar((-6., -19., 1., 1.), bow.darkened(0.3));
    }

    fn toes(&mut self, radius: f64, color: Rgba) {
        for x in [-4.5, 0.5, 5.5] {
            self.circle(x, -25., radius, color);
        }
    }

    /// Цвет котика, чья это могилка.
    fn coat(&self) -> Rgba {
        Look(self.grave.coat.into()).fur()
    }

    fn sign(&self) -> Sign {
        use Sign::*;
        self.grave.pick(&[Paw, Fish, Heart, Nine, Star, Moon], 4)
    }

    fn engrave(&mut self, at: (f64, f64), sign: Sign, color: Rgba) {
        let bars: &[(i32, i32, i32, i32)] = match sign {
            Sign::Paw => &[(-1, 0, 3, 2), (-2, -2, 1, 1), (0, -3, 1, 1), (2, -2, 1, 1)],
            Sign::Fish => &[(-2, -1, 3, 2), (1, -2, 1, 1), (1, 1, 1, 1)],
            Sign::Heart => &[
                (-2, -2, 2, 1),
                (1, -2, 2, 1),
                (-2, -1, 5, 1),
                (-1, 0, 3, 1),
                (0, 1, 1, 1),
            ],
            Sign::Nine => &[
                (-1, -3, 3, 1),
                (-1, -2, 1, 1),
                (1, -2, 1, 4),
                (-1, -1, 3, 1),
                (-1, 2, 2, 1),
            ],
            Sign::Star => &[(0, -2, 1, 5), (-2, 0, 5, 1)],
            Sign::Moon => &[(-1, -2, 2, 1), (-2, -1, 1, 3), (-1, 2, 2, 1)],
        };
        let (x, y) = (round(at.0), round(at.1));
        for &(dx, dy, w, h) in bars {
            let (left, top) = (x + dx, y + dy);
            self.sheet
                .block((left, top), (left + w - 1, top + h - 1), color);
        }
    }

    /// Грибной лес: шляпка в пятнышках и ножка с табличкой.
    fn mushroom(&mut self) {
        let [base, dark, light, _] = self.tones;
        let cap = self.grave.pick(&[0xE0483E, 0xA880E0, 0xF2A03A], 6);
        self.bar((-4., -14., 9., 13.), OUTLINE);
        self.bar((-3., -14., 7., 12.), base);
        self.bar((-3., -14., 1., 12.), light);
        let outer = [
            (-11., -13.),
            (11., -13.),
            (7., -22.),
            (0., -25.),
            (-7., -22.),
        ];
        let inner = [
            (-10., -14.),
            (10., -14.),
            (6., -21.),
            (0., -24.),
            (-6., -21.),
        ];
        self.polygon(&outer, OUTLINE);
        self.polygon(&inner, Rgba::opaque(cap));
        let spots = [(-5., -18., 2., 2.), (1., -21., 2., 2.), (5., -17., 2., 2.)];
        self.bars(&spots, WHITE);
        self.engrave((0.5, -8.), self.sign(), dark);
    }

    /// Пещера: горка камней и светящийся кристалл.
    fn cairn(&mut self) {
        let [base, _, light, crystal] = self.tones;
        let stones = [
            (-5., -4., 4.5),
            (4., -4., 4.),
            (-1., -10., 4.2),
            (1., -16., 3.2),
        ];
        for (x, y, radius) in stones {
            self.circle(x, y, radius + 1., OUTLINE);
        }
        for (x, y, radius) in stones {
            self.circle(x, y, radius, base);
            self.bar((x - 2., y - 2., 2., 1.), light);
        }
        self.bar((0., -26., 3., 8.), OUTLINE);
        self.bar((1., -25., 1., 6.), crystal);
        self.bar((-2., -23., 2., 5.), OUTLINE);
        self.bar((-1., -22., 1., 3.), crystal);
        self.bar((1., -25., 1., 1.), WHITE);
    }

    /// Дно озера: ракушка и водоросли.
    fn shell(&mut self) {
        let [base, dark, light, weed] = self.tones;
        self.circle(0., -9., 8., OUTLINE);
        self.circle(0., -9., 7., base);
        for k in 0..4 {
            let k = f64::from(k);
            self.bar((-6. + k, -15. + k * 3., 12. - k * 2., 1.), dark);
        }
        self.bar((-5., -13., 2., 1.), light);
        for x in [-10., 9.] {
            for k in 0..6 {
                let y = -2. - f64::from(k) * 2.;
                self.bar((x + f64::from(k % 2), y, 1., 2.), weed);
            }
        }
        self.engrave((0., -8.), Sign::Fish, dark);
    }

    /// Украшение справа на холмике.
    fn decor(&mut self) {
        let bone = Rgba::opaque(0xEDE6D8);
        let pink = Rgba::opaque(0xF2B8C8);
        match decor(self.grave) {
            Decor::Candle => {
                self.bar((7., -8., 4., 6.), OUTLINE);
                self.bar((8., -7., 2., 5.), Rgba::opaque(0xFFF2D8));
            }
            Decor::Fishbone => {
                self.bars(
                    &[
                        (6., -4., 7., 1.),
                        (7., -6., 1., 5.),
                        (9., -6., 1., 5.),
                        (11., -6., 1., 5.),
                        (13., -5., 2., 3.),
                    ],
                    bone,
                );
            }
            Decor::Yarn => {
                let wool = self.coat();
                self.circle(9., -5., 3.2, OUTLINE);
                self.circle(9., -5., 2.4, wool);
                self.bar((7., -5., 4., 1.), wool.darkened(0.3));
            }
            Decor::Mouse => {
                self.bar((6., -5., 5., 3.), OUTLINE);
                self.bar((7., -4., 3., 2.), Rgba::opaque(0xA8A0B0));
                self.bars(&[(6., -6., 1., 1.), (11., -3., 2., 1.)], pink);
            }
            Decor::Milk => {
                self.bar((6., -5., 6., 3.), OUTLINE);
                self.bar((7., -5., 4., 2.), Rgba::opaque(0x7AA8E8));
                self.bar((7., -5., 4., 1.), WHITE);
            }
            Decor::Bell => {
                self.circle(9., -5., 2.6, OUTLINE);
                self.circle(9., -5., 1.8, Rgba::opaque(0xF2C84A));
                self.bar((9., -3., 1., 1.), OUTLINE);
            }
            Decor::Nothing => {}
        }
    }
}

/// Могилка на своём месте. `stone` — её камень из [`bake`], `time` — часы рисунка, секунды.
/// В лапах она вдвое меньше.
pub fn draw(canvas: &mut Canvas, grave: &Grave, stone: &Rc<Image>, time: f64) {
    let zoom = if grave.carried { 0.5 } else { 1. };
    let scaled = |rect: Rect| {
        let [x, y, w, h] = [rect.x, rect.y, rect.w, rect.h].map(|side| side * zoom);
        Rect::new(x, y, w, h)
    };
    canvas.move_to(Vec2::default());
    let first = canvas.list.len();
    draw_live(canvas, grave, time);
    let live = canvas.list.split_off(first);
    canvas.move_to(grave.at);
    let whole = Rect::new(0., 0., stone.width as f32, stone.height as f32);
    canvas.region(stone, scaled(AREA), whole, WHITE);
    for draw in live {
        if let Draw::Rect(rect, color) = draw {
            canvas.rect(scaled(rect), color);
        }
    }
}

/// То, что шевелится: огоньки, пузырьки, искры, принесённые цветы и пыль из-под упавшей могилки.
pub fn draw_live(canvas: &mut Canvas, grave: &Grave, time: f64) {
    let mut dot = |x: f64, y: f64, w: f64, h: f64, color: Rgba| {
        let at = Vec2::new(x, y).rounded();
        Grid::rect(canvas, Rect::new(at.x, at.y, w as f32, h as f32), color);
    };
    if decor(grave) == Decor::Candle && grave.spot != Spot::Water {
        let flame = sin(time * 9. + (grave.seed % 7) as f64) * 0.5 + 0.5;
        dot(
            8.,
            -11.,
            2.,
            3.,
            Rgba::rgb(1., (0.75 + 0.2 * flame) as f32, 0.3),
        );
        dot(8., -12. - f64::from(round(flame)), 1., 1., WHITE);
    }
    match grave.spot {
        Spot::Water => {
            for k in 0..3 {
                let k = f64::from(k);
                let up = (time * 0.6 + k * 0.33) % 1.;
                let color = Rgba::rgb(0.85, 0.95, 1.).alpha(1. - up);
                dot(-3. + k * 3., -18. - up * 30., 2., 2., color);
            }
        }
        Spot::Lava => {
            let flame = sin(time * 7.) * 0.5 + 0.5;
            let y = f64::from(round(flame * 2.));
            let fire = Rgba::rgb(1., (0.55 + 0.3 * flame) as f32, 0.2);
            dot(-1., -32. - y, 3., 4., fire);
            dot(0., -31. - y, 1., 2., Rgba::opaque(0xFFE8A0));
        }
        Spot::Ash => {
            for k in 0..3 {
                let k = f64::from(k);
                let up = (time * 0.45 + k * 0.37) % 1.;
                let color = Rgba::rgb(1., (0.55 + 0.3 * up) as f32, 0.2).alpha(1. - up);
                dot(-5. + k * 4., -24. - up * 12., 1., 1., color);
            }
        }
        Spot::Camp if time % 1.4 < 0.7 => dot(4., -16., 1., 1., WHITE),
        Spot::Cave if (time + (grave.seed % 5) as f64) % 2. < 0.15 => dot(3., -27., 1., 1., WHITE),
        _ => {}
    }
    for k in 0..grave.flowers {
        let x = -9. + f64::from(k) * 3.;
        for (dx, dy, w, color) in [
            (-1., -2., 1., PETAL),
            (-2., -1., 3., PETAL),
            (-1., 0., 1., PETAL),
        ] {
            dot(x + dx, -3. + dy, w, 1., color);
        }
        dot(x - 1., -4., 1., 1., HEART);
    }
    if grave.dust > 0. {
        let gone = 1. - grave.dust / DUST;
        for k in 0..6 {
            let side = if k % 2 == 0 { 1. } else { -1. };
            let x = side * (8. + f64::from(k) * 1.5 + gone * 9.);
            let y = -2. - gone * f64::from(2 + k % 3 * 2);
            dot(x, y, 2., 2., Rgba::rgb(0.80, 0.72, 0.62).alpha(1. - gone));
        }
    }
}
