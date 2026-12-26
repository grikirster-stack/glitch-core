//! Зима: шапки на крышах, сосульки, сугробы у стен и снеговик.

use super::{c, ledges::height, roof::lowered, Painter, DOOR, SNOW, SNOW_SHADE};
use crate::{
    catalog::Rgba,
    math::{floor, round, sin, Vec2},
    pixels::Grid,
    rng::Rng,
};
use core::f64::consts::TAU;

const ICICLE: Rgba = c(0xD8EEFA);

impl Painter<'_> {
    /// Валик снега по верху крыши и короткие сосульки по нижнему краю.
    pub(super) fn snow_cap(&mut self, line: &[Vec2], thick: f64) {
        for (k, color) in (0..).zip([SNOW, SNOW, SNOW, SNOW_SHADE]) {
            self.polyline(&lowered(line, -thick * 0.4 - 2. + f64::from(k)), color);
        }
        for (side, pair) in (0..).zip(lowered(line, thick * 0.6).windows(2)) {
            let (from, to) = (pair[0], pair[1]);
            let count = (from.distance_to(to) / 9.) as i32;
            for k in 0..count {
                let drop = from.lerp(to, (f64::from(k) + 0.5) / f64::from(count));
                let long = 2 + (k * 7 + side * 3) % 3;
                self.bars(
                    (round(drop.x()), round(drop.y())),
                    &[(0, 0, 1, long, ICICLE)],
                );
            }
        }
    }

    /// Толстая шапка сруба: по нижнему краю волна с голубой тенью, на свесах снег ниже.
    /// Зимой с карниза висят длинные сосульки.
    pub(super) fn deep_snow(&mut self, line: &[Vec2], thick: f64, has_icicles: bool) {
        let (first, last) = (line[0], line[line.len() - 1]);
        let salt = (first.x() * 131. - first.y() * 17.) as i64;
        let mut rng = Rng::new(self.house.seed ^ salt);
        let wave = rng.between(0., TAU as f32);
        let (start, end) = (-floor(-first.x()), floor(last.x()) - 1);
        for x in start..=end {
            let at = f64::from(x);
            let top = round(height(line, at + 0.5) - thick * 0.4);
            let slow = 0.9 * sin(at * 0.15 + wave * 2.);
            let mut deep = 5 + round(1.3 * sin(at * 0.42 + wave) + slow);
            if x - start < 2 || end - x < 2 {
                deep += 3;
            }
            let bars = [
                (0, -3, 1, 1, c(0xC8D6E6)),
                (0, -2, 1, deep + 2, SNOW),
                (0, deep, 1, 1, SNOW_SHADE),
            ];
            self.bars((x, top), &bars);
        }
        if !has_icicles {
            return;
        }
        let (door, above) = (self.house.door, -self.house.door_height());
        let mut x = f64::from(start) + rng.between(1., 4.);
        while x < f64::from(end) - 1. {
            let top = round(height(line, x + 0.5) + thick * 0.6);
            let mut long = rng.int(3, 8);
            if rng.chance(0.3) {
                long = rng.int(10, 16);
            }
            long = long.min(-top - 4);
            if x > door - 3. && x < door + DOOR + 3. {
                long = long.min(above as i32 - top - 2);
            }
            self.icicle(round(x), top, long);
            x += rng.between(5., 10.);
        }
    }

    /// Сверху шире, к кончику в одну точку.
    fn icicle(&mut self, x: i32, y: i32, long: i32) {
        if long < 2 {
            return;
        }
        let wide = (long / 2).max(1);
        let bars = [
            (-1, 0, 3, 1, ICICLE),
            (0, 0, 1, wide, Rgba::WHITE),
            (1, 0, 1, wide, c(0xA9CBE6)),
            (0, wide, 1, long - wide, ICICLE),
            (0, long - 1, 1, 1, SNOW_SHADE),
        ];
        self.bars((x, y), &bars);
    }

    /// Иней по углам окна.
    pub(super) fn frost(&mut self, x: i32, y: i32, size: i32) {
        let ice = Rgba::rgb(0.94, 0.98, 1.).alpha(0.9);
        for (x, y) in [(x, y), (x + size - 4, y), (x, y + size - 4)] {
            self.bars(
                (x, y),
                &[(0, 0, 4, 1, ice), (0, 0, 1, 4, ice), (1, 1, 1, 1, ice)],
            );
        }
        let corner = (x + size, y + size);
        self.bars(corner, &[(-4, -1, 4, 1, ice), (-1, -4, 1, 4, ice)]);
    }

    /// Сугробы вдоль стены мимо двери.
    pub(super) fn drifts(&mut self) {
        let door = self.house.door as i32;
        let (mut x, mut k) = (0, 0);
        while x < self.house.width() as i32 - 4 {
            let wide = 10 + k * 7 % 5;
            if x + wide < door - 2 || x > door + DOOR as i32 + 2 {
                let bars = [
                    (1, -3, wide - 2, 3, SNOW),
                    (0, -2, wide, 2, SNOW),
                    (2, -1, wide - 4, 1, SNOW_SHADE),
                ];
                self.bars((x, 0), &bars);
            }
            x += wide;
            k += 1;
        }
    }

    /// Снеговик у стены, `x` — его середина, `face` — куда смотрит: -1 влево, 1 вправо.
    pub(super) fn snowman(&mut self, x: i32, face: i32) {
        let at = |dx: f64, dy: f64| Vec2::new(f64::from(x) + dx, dy);
        for (up, radius) in [(8., 8.), (21., 6.), (31., 5.)] {
            let center = at(0., -up);
            self.circle(center, radius + 1., c(0xA9BCD2));
            self.circle(center, radius, SNOW_SHADE);
            self.circle(center.offset(-1., -1.), radius - 1., SNOW);
        }
        let (coal, twig) = (c(0x2E2A30), c(0x6A4030));
        for side in [-1., 1.] {
            let (base, tip) = (at(side * 6., -22.), at(side * 14., -28.));
            self.line(base, tip, twig, 1);
            let middle = base.lerp(tip, 0.6).rounded();
            self.line(middle, middle.offset(0., -3.), twig, 1);
            self.line(tip, tip.offset(side * 2., 0.), twig, 1);
        }
        let head = x + face;
        self.bars((head, -32), &[(-2, -1, 1, 2, coal), (1, -1, 1, 2, coal)]);
        for k in 0..5 {
            let shift = if face > 0 { 1 + k } else { -2 - k };
            let tall = if k < 3 { 2 } else { 1 };
            self.bars((head, -32), &[(shift, 2, 1, tall, c(0xF08A24))]);
        }
        for up in [25, 21, 17, 10] {
            self.bars((x, -up), &[(0, 0, 1, 1, coal)]);
        }
    }
}
