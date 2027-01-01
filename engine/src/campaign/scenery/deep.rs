//! Шахта фонарщика в шестой главе: крепи вдоль спуска, его уголок с царапинами на стене и тёплая стенка в конце хода.
//! Она дышит, а когда за ней стучат, на ней проступают пять кругов: один большой и четыре поменьше.

use super::{lerp, side, Site, FRAME, TIMBER};
use crate::{
    body::TILE,
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    catalog::Rgba,
    knock::halo,
    math::{cos, sin, Vec2},
    world::{HALL_WIDE, SHAFT_DEPTH},
    worldgen::Cell,
};
use core::f64::consts::TAU;

const ROPE: Rgba = Rgba::opaque(0x9A7A52);
const CHALK: Rgba = Rgba::opaque(0xD8CDB8);
const CLOTH: Rgba = Rgba::opaque(0x7C4D5A);
const CLOTH_LIGHT: Rgba = Rgba::opaque(0x9A6472);
const TIN: Rgba = Rgba::opaque(0x8A8F98);
const GLOW: Rgba = Rgba::rgb(1.0, 0.72, 0.45);
/// Крепь стоит в шахте через столько рядов.
const FRAMES: i32 = 6;
/// Стенка от края к середине: во сколько раз меньше каждый круг и какого он цвета.
const WARMTH: [(f64, Rgba); 7] = [
    (1.0, Rgba::opaque(0x3F2A30)),
    (0.93, Rgba::opaque(0x553539)),
    (0.84, Rgba::opaque(0x704440)),
    (0.73, Rgba::opaque(0x8D5448)),
    (0.6, Rgba::opaque(0xA96550)),
    (0.46, Rgba::opaque(0xC27A59)),
    (0.32, Rgba::opaque(0xD88F62)),
];
/// Пять кругов: где середина каждого от середины стенки и какой он.
const PADS: [(f64, f64, f64, f64); 5] = [
    (0.0, 20.0, 27.0, 19.0),
    (-37.0, -7.0, 10.0, 12.5),
    (-13.5, -24.0, 10.5, 13.5),
    (13.5, -24.0, 10.5, 13.5),
    (37.0, -7.0, 10.0, 12.5),
];
const PAD: Rgba = Rgba::opaque(0xE88A7A);
const PAD_LIGHT: Rgba = Rgba::opaque(0xFFC9A0);
/// Вдох и выдох: столько секунд на оба и на столько стенка при этом растёт.
const BREATH: f64 = 5.0;
const SWELL: f64 = 0.035;

fn ellipse(pen: &mut Pen, (x, y): (f64, f64), (wide, tall): (f64, f64), ink: Rgba) {
    const CORNERS: i32 = 28;
    let corner = |i: i32| {
        let turn = TAU * f64::from(i) / f64::from(CORNERS);
        (x + cos(turn) * wide, y + sin(turn) * tall)
    };
    let corners: [(f64, f64); CORNERS as usize] = core::array::from_fn(|i| corner(i as i32));
    pen.shape(&corners, ink);
}

impl Site<'_> {
    pub(super) fn mine(&self, canvas: &mut Canvas) {
        let mut pen = Pen(canvas);
        if let Some(mouth) = self.cell(Station::Drift) {
            self.shaft(&mut pen, mouth);
        }
        if let Some(wick) = self.cell(Station::Wick) {
            self.camp(&mut pen, wick);
        }
        if let Some(wall) = self.cell(Station::Wall) {
            self.warm_wall(&mut pen, wall);
        }
    }

    /// Крепи: столбы вдоль стен, перекладины и раскосы между ними.
    fn shaft(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let (left, right) = (side(x - 1) + 2.0, side(x + 2) - 2.0);
        let (top, low) = (side(y + 2), side(y + SHAFT_DEPTH + 1));
        for post in [left, right] {
            pen.line((post, top), (post, low), 3.0, TIMBER);
        }
        let mut row = y + 2;
        while row < y + SHAFT_DEPTH - 2 {
            let beam = side(row);
            pen.line((left, beam), (right, beam), 3.0, TIMBER);
            let next = side(row + FRAMES / 2);
            pen.line((left, beam), (right, next), 1.0, TIMBER);
            row += FRAMES;
        }
    }

    /// Уголок фонарщика: лежанка, чайник на ящике и стена в царапинах. Зажгли лампу — их видно.
    fn camp(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let (middle, floor) = (side(x) + TILE * 0.5, side(y + 1));
        let is_lit = self.is_done(Station::Wick);
        if is_lit {
            let lamp = Vec2::new(middle, floor - 38.0);
            halo(pen.0, lamp, 110.0, GLOW.alpha(0.4));
            halo(pen.0, lamp, 54.0, GLOW.alpha(0.5));
        }
        // Точка, точка, тире — ряд за рядом.
        let chalk = CHALK.alpha(if is_lit { 0.95 } else { 0.4 });
        for row in 0..4 {
            for group in 0..3 {
                let (row, group) = (f64::from(row), f64::from(group));
                let left = middle - 62.0 + group * 19.0 + (row * 7.0) % 5.0;
                let high = floor - 52.0 + row * 9.0;
                for (from, long) in [(0.0, 2.0), (4.0, 2.0), (8.0, 7.0)] {
                    pen.line((left + from, high), (left + from + long, high), 2.0, chalk);
                }
            }
        }
        let bed = (middle + 20.0, floor - 7.0, 34.0, 7.0);
        pen.rect(bed, CLOTH);
        pen.rect((bed.0, bed.1, bed.2, 3.0), CLOTH_LIGHT);
        pen.rect((middle + 46.0, floor - 11.0, 10.0, 5.0), CHALK);
        pen.rect((middle - 54.0, floor - 12.0, 16.0, 12.0), TIMBER);
        pen.frame((middle - 54.0, floor - 12.0, 16.0, 12.0), 1.0, FRAME);
        pen.rect((middle - 50.0, floor - 20.0, 9.0, 8.0), TIN);
        pen.line(
            (middle - 41.0, floor - 18.0),
            (middle - 37.0, floor - 20.0),
            2.0,
            TIN,
        );
        pen.line(
            (middle - 49.0, floor - 21.0),
            (middle - 42.0, floor - 21.0),
            1.0,
            FRAME,
        );
        pen.line(
            (middle - 30.0, floor - 62.0),
            (middle - 30.0, floor - 58.0),
            1.0,
            ROPE,
        );
    }

    /// Тёплая стенка: она дышит, а за ней стучат.
    fn warm_wall(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let (middle, floor) = (side(x) + TILE * 0.5, side(y + 1));
        let breath = sin(self.age * TAU / BREATH);
        let push = self.world.knock.push();
        let grown = 1.0 + SWELL * breath + 0.02 * push;
        let (wide, tall) = (side(HALL_WIDE) + TILE * 0.5, side(5));
        let place = (middle, floor - tall * 0.78);
        halo(
            pen.0,
            Vec2::new(place.0, place.1),
            wide * 1.5,
            GLOW.alpha(0.35 + 0.25 * push),
        );
        for (share, ink) in WARMTH {
            ellipse(
                pen,
                place,
                (wide * share * grown, tall * share * grown),
                ink,
            );
        }
        let heart = lerp(0.18, 0.5, push) + 0.05 * breath;
        ellipse(pen, place, (wide * 0.3, tall * 0.42), GLOW.alpha(heart));
        // В покое круги едва видны, а стучат — их вдавливают с той стороны.
        let seen = lerp(0.16, 0.95, push);
        for (right, down, wide, tall) in PADS {
            let at = (place.0 + right * grown, place.1 + down * grown);
            let (wide, tall) = (wide + 2.5 * push, tall + 2.5 * push);
            ellipse(pen, at, (wide, tall), PAD.alpha(seen));
            let light = (wide * 0.62, tall * 0.62);
            ellipse(pen, (at.0, at.1 - 2.0), light, PAD_LIGHT.alpha(seen * 0.6));
        }
    }
}
