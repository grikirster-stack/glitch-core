//! Рисунок странных существ (`_paint_puffer` и `_paint_bloat`): пыхтун в стёганом костюме с баллонами за
//! спиной и надувашка — от мятого мешка до полного роста.

use super::{Being, Kind, Strange};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, sin, smoothstep, Vec2},
};
use alloc::vec::Vec;
use core::f64::consts::FRAC_PI_2;

/// Рисунок крупнее своей сетки: пыхтун — по колено котику, надувашка — выше него.
pub(super) const PUFFER_ZOOM: f64 = 1.4;
const BLOAT_ZOOM: f64 = 1.25;
/// Рост пыхтуна в точках рисунка.
const PUFFER_TALL: f64 = 22.0;
/// Надувашка мягче этого — мешок на земле, а твёрже этого видно её лицо.
const SACK: f64 = 0.12;
const FACE: f64 = 0.55;

const WHITE: Rgba = Rgba::opaque(0xF4F0EA);
const SHADE: Rgba = Rgba::opaque(0xD2CAC6);
const SEAM: Rgba = Rgba::opaque(0xB4AAAE);
const OUTLINE: Rgba = Rgba::opaque(0x6A6076);
const DARK: Rgba = Rgba::opaque(0x1A1420);
const TANK: Rgba = Rgba::opaque(0x23466B);
const TANK_LIGHT: Rgba = Rgba::opaque(0x4A7CAE);
const METAL: Rgba = Rgba::opaque(0x9AA0AE);
const PYH_FACE: Rgba = Rgba::opaque(0xE89A7A);
const PUH_FACE: Rgba = Rgba::opaque(0xB492D2);
const LIPS: Rgba = Rgba::opaque(0xD8362E);
/// Надувашки: основа, тень и блик.
const RED: [Rgba; 3] = [
    Rgba::opaque(0xE04A34),
    Rgba::opaque(0xB0342A),
    Rgba::opaque(0xFF9072),
];
const PINK: [Rgba; 3] = [
    Rgba::opaque(0xF2B6D2),
    Rgba::opaque(0xD88AB2),
    Rgba::opaque(0xFCE2EE),
];
const MASK: Rgba = Rgba::opaque(0xF0ECF6);
const FUR: Rgba = Rgba::opaque(0x241E36);
const FUR_LIGHT: Rgba = Rgba::opaque(0x3E3660);
const ROZA_FACE: Rgba = Rgba::opaque(0xBCAACC);

/// Кисть. Рисунок крупнее своей сетки, смотрит туда же, куда существо, а лёжа повёрнут.
struct Brush<'a> {
    canvas: &'a mut Canvas,
    zoom: f64,
    facing: f64,
    turn: f64,
    /// Пыхтун дует и подпрыгивает: на столько точек опущено то, что рисуем дальше.
    down: f32,
}

impl Brush<'_> {
    fn part(&mut self, x: f32, y: f32, w: f32, h: f32, color: Rgba) {
        let y = y + self.down;
        let (zoom, ahead) = (self.zoom as f32, (self.zoom * self.facing) as f32);
        if self.turn != 0.0 {
            let corners = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)];
            let place = |(x, y)| Vec2 {
                x: x * ahead,
                y: y * zoom,
            };
            let corners = corners.map(|corner| place(corner).rotated(self.turn));
            return self.canvas.fan(&corners, color);
        }
        let (x, w) = (x * ahead, w * zoom);
        let x = if ahead < 0.0 { x - w } else { x };
        self.canvas.rect(Rect::new(x, y * zoom, w, h * zoom), color);
    }

    fn dot(&mut self, x: f32, y: f32, color: Rgba) {
        self.part(x, y, 1.0, 1.0, color);
    }

    /// Строки точек `[ряд, от, до]`: сначала контур вокруг всех, потом заливка.
    fn shape(&mut self, rows: &[[i32; 3]], color: Rgba, edge: Rgba) {
        let rows = rows.iter().map(|row| row.map(|at| at as f32));
        for [y, from, to] in rows.clone() {
            self.part(from - 1.0, y - 1.0, to - from + 3.0, 3.0, edge);
        }
        for [y, from, to] in rows {
            self.part(from, y, to - from + 1.0, 1.0, color);
        }
    }
}

impl Strange {
    /// Те, кто вылез, и воздух вокруг них.
    pub fn draw(&self, canvas: &mut Canvas) {
        let beings = self.beings.iter().filter(|being| being.out >= 1.0);
        beings.for_each(|being| being.draw(canvas, 0.0));
        canvas.move_to(Vec2::default());
        self.air.draw(canvas);
    }

    /// Те, кто вылезает или ныряет. Их рисуют под землёй: она закрывает то, что ещё в ней.
    pub fn draw_under(&self, canvas: &mut Canvas) {
        let is_between = |being: &&Being| being.out > 0.0 && being.out < 1.0;
        for being in self.beings.iter().filter(is_between) {
            let hides = 1.0 - smoothstep(0.0, 1.0, being.out);
            let sink = round(hides * (being.tall() + 2.0));
            being.draw(canvas, sink.into());
        }
        canvas.move_to(Vec2::default());
    }
}

impl Being {
    /// Рост надувашки в точках рисунка: от мешка на земле до полного.
    fn stature(&self) -> f64 {
        let full = if self.kind == Kind::Mak { 40.0 } else { 35.0 };
        5.0 + (full - 5.0) * smoothstep(0.0, 1.0, self.air)
    }

    /// Рост в точках мира.
    fn tall(&self) -> f64 {
        if self.kind.is_bloat() {
            let tall = self.stature();
            (tall + (10.0 - tall) * self.lies) * BLOAT_ZOOM
        } else {
            PUFFER_TALL * PUFFER_ZOOM
        }
    }

    /// `sink` — на столько точек оно ещё в земле.
    fn draw(&self, canvas: &mut Canvas, sink: f64) {
        let at = self.at.rounded().offset(0.0, sink);
        let facing = f64::from(self.facing);
        if !self.kind.is_bloat() {
            canvas.move_to(at);
            return self.puffer(&mut Brush {
                canvas,
                zoom: PUFFER_ZOOM,
                facing,
                turn: 0.0,
                down: 0.0,
            });
        }
        // Лёжа плывёт серединой над тем местом, где стояла: колпаком вперёд.
        let tall = self.stature();
        let shift = Vec2::new(-facing * tall * 0.5, -5.0) * self.lies * BLOAT_ZOOM;
        canvas.move_to(at + shift.rounded());
        self.bloat(&mut Brush {
            canvas,
            zoom: BLOAT_ZOOM,
            facing,
            turn: self.lies * FRAC_PI_2 * facing,
            down: 0.0,
        });
    }

    fn puffer(&self, brush: &mut Brush) {
        let is_spiky = self.kind == Kind::Puh;
        let blows = self.blows > 0.0;
        let bob = if blows && (self.age * 14.0) as i64 % 2 == 0 {
            -1.0
        } else {
            0.0
        };
        brush.down = bob;
        for x in [-8, -4] {
            let tank: Vec<_> = (-18..=-12).map(|y| [y, x, x + 2]).collect();
            brush.shape(&tank, TANK, DARK);
            brush.part(x as f32, -17.0, 1.0, 5.0, TANK_LIGHT);
            brush.dot(x as f32 + 1.0, -20.0, METAL);
        }
        brush.part(-7.0, -21.0, 6.0, 1.0, DARK);
        // Лапки стоят на месте, даже когда он пыхтит.
        brush.down = 0.0;
        brush.shape(&[[-2, -8, -5], [-1, -9, -5]], WHITE, OUTLINE);
        brush.shape(&[[-2, 3, 6], [-1, 3, 8]], WHITE, OUTLINE);
        brush.down = bob;
        self.puffer_body(brush, is_spiky);
        self.puffer_head(brush, is_spiky, blows);
    }

    /// Стёганый валик. По спине Пуха идёт гребень.
    fn puffer_body(&self, brush: &mut Brush, is_spiky: bool) {
        let body = [
            [-11, -5, 3],
            [-10, -7, 5],
            [-9, -8, 6],
            [-8, -8, 6],
            [-7, -8, 6],
            [-6, -8, 6],
            [-5, -8, 6],
            [-4, -8, 6],
            [-3, -7, 5],
        ];
        brush.shape(&body, WHITE, OUTLINE);
        brush.part(-8.0, -4.0, 15.0, 1.0, SHADE);
        brush.part(-7.0, -3.0, 13.0, 1.0, SHADE);
        for x in [-5.0, -2.0, 1.0, 4.0] {
            brush.part(x, -10.0, 1.0, 7.0, SEAM);
        }
        brush.part(-8.0, -7.0, 15.0, 1.0, SEAM);
        if is_spiky {
            for x in [-6, -2, 2] {
                let spike = [[-14, x, x], [-13, x, x + 1], [-12, x - 1, x + 1]];
                brush.shape(&spike, WHITE, OUTLINE);
            }
        }
    }

    /// Капюшон с окошком лица. Когда дует, щёки круглее.
    fn puffer_head(&self, brush: &mut Brush, is_spiky: bool, blows: bool) {
        let cheek = 10 + i32::from(blows);
        let hood = [
            [-19, 3, 8],
            [-18, 2, 9],
            [-17, 1, cheek],
            [-16, 1, cheek],
            [-15, 1, cheek],
            [-14, 1, cheek],
            [-13, 1, cheek],
            [-12, 1, 10],
            [-11, 2, 9],
        ];
        brush.shape(&hood, WHITE, OUTLINE);
        brush.part(1.0, -12.0, 9.0, 1.0, SHADE);
        let face = if is_spiky { PUH_FACE } else { PYH_FACE };
        brush.part(4.0, -17.0, 6.0, 6.0, OUTLINE);
        brush.part(5.0, -17.0, 5.0, 5.0, face);
        brush.part(4.0, -16.0, 1.0, 3.0, face);
        let blinks = self.age % 3.4 < 0.12;
        if !blinks {
            brush.dot(6.0, -16.0, DARK);
            brush.dot(8.0, -16.0, DARK);
        }
        if blows {
            brush.part(8.0, -14.0, 2.0, 2.0, DARK);
        } else {
            let lips = if is_spiky { LIPS } else { DARK };
            brush.part(7.0, -14.0, 2.0, 1.0, lips);
        }
        if is_spiky {
            for [x, y] in [[2, -20], [5, -22], [8, -21], [11, -18], [0, -17]] {
                brush.shape(&[[y, x, x], [y + 1, x, x + 1]], WHITE, OUTLINE);
            }
            return;
        }
        // Усик-шланг качается.
        let sway = round(sin(self.age * 2.4) * 1.2) as f32;
        brush.part(5.0, -21.0, 2.0, 1.0, METAL);
        brush.part(5.0, -23.0, 1.0, 2.0, WHITE);
        brush.part(5.0 + sway * 0.5, -25.0, 1.0, 2.0, WHITE);
        brush.part(5.0 + sway, -27.0, 1.0, 2.0, WHITE);
        brush.part(5.0 + sway, -28.0, 2.0, 1.0, SHADE);
    }

    fn bloat(&self, brush: &mut Brush) {
        let is_red = self.kind == Kind::Mak;
        let colors = if is_red { RED } else { PINK };
        let full = smoothstep(0.0, 1.0, self.air);
        if full < SACK {
            return sack(brush, colors);
        }
        let shiver = round(sin(self.age * 22.0) * self.shiver * 2.0);
        let half = round(11.0 - 3.0 * full) + shiver;
        let size = (half, round(self.stature()));
        if is_red {
            mak(brush, colors, size, full > FACE);
        } else {
            roza(brush, colors, size, full > FACE);
        }
    }
}

/// Сдутая: мятый мешок на земле с тёмной прорезью.
fn sack(brush: &mut Brush, [body, dark, light]: [Rgba; 3]) {
    let rows = [
        [-6, -6, 3],
        [-5, -10, 8],
        [-4, -13, 11],
        [-3, -15, 14],
        [-2, -16, 15],
        [-1, -16, 16],
    ];
    brush.shape(&rows, body, dark.darkened(0.25));
    brush.part(-13.0, -3.0, 8.0, 1.0, dark);
    brush.part(-2.0, -4.0, 9.0, 1.0, dark);
    brush.part(4.0, -2.0, 9.0, 1.0, dark);
    brush.part(-8.0, -5.0, 4.0, 1.0, light);
    brush.part(1.0, -6.0, 2.0, 1.0, light);
    brush.part(6.0, -4.0, 4.0, 2.0, DARK);
}

/// Мак: гроздь пузырей, а сверху остроконечный колпак с белым лицом.
fn mak(
    brush: &mut Brush,
    [body, dark, light]: [Rgba; 3],
    (half, high): (i32, i32),
    has_face: bool,
) {
    let neck = (high - 15).max(6);
    let share = |part: i32, whole: i32| f64::from(part) / f64::from(whole.max(1));
    let bubbles = (0..neck).map(|y| {
        let narrow = round(share(y, neck) * 3.0) + i32::from(y % 6 == 0);
        [-1 - y, narrow - half - 1, half + 1 - narrow]
    });
    let cap = (neck..high).map(|y| {
        let up = share(y - neck, high - neck);
        let brim = f64::from(half) + 2.0;
        let wide = round(if up < 0.25 {
            brim - 4.0 + 4.0 * (up / 0.25)
        } else {
            brim + (0.0 - brim) * (up * up)
        });
        [-1 - y, -wide, wide]
    });
    let rows: Vec<_> = bubbles.chain(cap).collect();
    brush.shape(&rows, body, dark.darkened(0.3));
    for y in (2..neck).step_by(6) {
        let y = -1.0 - y as f32;
        brush.part(-half as f32, y, (half * 2 + 1) as f32, 1.0, dark);
        for x in (2 - half..half - 1).step_by(5) {
            brush.part(x as f32, y - 3.0, 2.0, 1.0, light);
        }
    }
    if has_face {
        let top = (-neck - 9) as f32;
        brush.part(-4.0, top, 9.0, 9.0, DARK);
        brush.part(-3.0, top + 1.0, 7.0, 7.0, MASK);
        eyes(brush, top + 2.0, 2.0);
        brush.part(-1.0, top + 6.0, 3.0, 1.0, LIPS);
    }
}

/// Роза: гладкий купол, внутри которого тёмный мех и лицо.
fn roza(
    brush: &mut Brush,
    [body, dark, light]: [Rgba; 3],
    (half, high): (i32, i32),
    has_face: bool,
) {
    let row = |y: i32| {
        let left = f64::from(6 - (high - 1 - y));
        let wide = if left > 0.0 {
            (half - round(left * left * 0.2)).max(1)
        } else if y < 2 {
            half + 1
        } else {
            half
        };
        [-1 - y, -wide, wide]
    };
    let rows: Vec<_> = (0..high).map(row).collect();
    brush.shape(&rows, body, dark.darkened(0.3));
    let long = (high - 9).max(1) as f32;
    brush.part((1 - half) as f32, (6 - high) as f32, 2.0, long, light);
    brush.part((half - 1) as f32, (7 - high) as f32, 1.0, long, dark);
    if has_face {
        let fur = (high - 13).max(1) as f32;
        brush.part(-3.0, -fur - 1.0, 7.0, fur, FUR);
        brush.part(0.0, -fur, 1.0, fur - 1.0, FUR_LIGHT);
        let top = (5 - high) as f32;
        brush.part(-4.0, top, 9.0, 8.0, FUR);
        brush.part(-3.0, top + 1.0, 7.0, 6.0, ROZA_FACE);
        brush.part(-3.0, top, 7.0, 2.0, MASK);
        eyes(brush, top + 2.0, 1.0);
        brush.part(-1.0, top + 5.0, 3.0, 1.0, LIPS);
        brush.part(-2.0, top + 8.0, 5.0, 2.0, RED[0]);
    }
}

/// Брови, а на столько точек ниже — глаза.
fn eyes(brush: &mut Brush, brows: f32, down: f32) {
    brush.part(-3.0, brows, 3.0, 1.0, DARK);
    brush.part(1.0, brows, 3.0, 1.0, DARK);
    brush.dot(-2.0, brows + down, DARK);
    brush.dot(2.0, brows + down, DARK);
}
