//! Вещи у стены сруба: по ним видно, чей это дом.

use super::{
    c,
    look::{Cabin, Prop, Season},
    Painter, OUT, SNOW, WINDOW,
};
use crate::{
    math::Vec2,
    pixels::{edge, Grid},
};

impl Painter<'_> {
    /// `x` — левый край, вещь стоит на земле.
    pub(super) fn prop(&mut self, prop: Prop, x: i32, cabin: &Cabin) {
        let (wood, bark, plank) = (c(0x8A5636), c(0x56331F), c(0xD8A868));
        let (iron, coal, red) = (c(0x5E6B78), c(0x2E2A30), c(0xED1C24));
        let (trim, at) = (cabin.trim, (x, 0));
        let point = |dx: f64, y: f64| Vec2::new(f64::from(x) + dx, y);
        match prop {
            Prop::Bench => {
                let bars = [
                    (1, -12, 2, 12, bark),
                    (19, -12, 2, 12, bark),
                    (1, -12, 20, 2, wood),
                    (1, -12, 20, 1, plank),
                    (0, -6, 22, 2, wood),
                    (0, -6, 22, 1, plank),
                    (0, -4, 22, 1, bark),
                    (4, -8, 9, 2, trim),
                    (4, -8, 9, 1, trim.lightened(0.25)),
                ];
                self.bars(at, &bars);
            }
            Prop::Yarn => {
                let (straw, pink) = (c(0x8A6238), c(0xF28AB0));
                let bars = [
                    (1, -5, 10, 5, c(0xB8875A)),
                    (0, -6, 12, 1, straw),
                    (2, -4, 1, 3, straw),
                    (5, -4, 1, 3, straw),
                    (8, -4, 1, 3, straw),
                ];
                self.bars(at, &bars);
                self.circle(point(4., -8.), 3., trim);
                self.circle(point(8., -9.), 2.5, pink);
                let threads = [(3, -9, 2, 1, trim.darkened(0.25)), (11, -3, 1, 3, pink)];
                self.bars(at, &threads);
            }
            Prop::Lantern => {
                let bars = [
                    (0, -1, 5, 1, bark),
                    (1, -7, 3, 6, WINDOW),
                    (2, -5, 1, 3, c(0xFF9A30)),
                    (0, -8, 5, 1, bark),
                    (1, -9, 3, 1, bark),
                    (2, -10, 1, 1, bark),
                    (0, -7, 1, 6, bark),
                    (4, -7, 1, 6, bark),
                ];
                self.bars(at, &bars);
            }
            Prop::Pots => {
                for (k, flower) in (0..).zip([red, c(0xFFD84A), c(0xFF8AC0)]) {
                    let tall = 5 + k * 2 % 3;
                    let bars = [
                        (1, -tall, 5, tall, c(0xB8705A)),
                        (0, -tall - 1, 7, 2, c(0xD08A6E)),
                        (3, -tall - 4, 1, 3, c(0x3E8E3A)),
                        (2, -tall - 6, 3, 3, flower),
                        (3, -tall - 5, 1, 1, c(0xFFF8EE)),
                    ];
                    self.bars((x + k * 7, 0), &bars);
                }
            }
            Prop::Anvil => {
                let bars = [
                    (3, -6, 11, 6, wood),
                    (3, -6, 11, 1, plank),
                    (5, -4, 1, 4, bark),
                    (10, -3, 1, 3, bark),
                    (6, -8, 6, 2, iron.darkened(0.2)),
                    (2, -11, 14, 3, iron),
                    (0, -10, 2, 1, iron),
                    (2, -11, 14, 1, iron.lightened(0.35)),
                    (13, -12, 4, 1, bark),
                    (11, -13, 3, 2, iron.darkened(0.3)),
                ];
                self.bars(at, &bars);
            }
            Prop::Barrel => {
                let bars = [
                    (1, -14, 11, 14, wood),
                    (0, -11, 13, 8, wood),
                    (4, -13, 1, 13, bark),
                    (8, -13, 1, 13, bark),
                    (0, -11, 13, 1, iron),
                    (0, -4, 13, 1, iron),
                    (1, -15, 11, 2, c(0x6FB8E0)),
                    (3, -15, 4, 1, c(0xD6F0FF)),
                    (1, -14, 1, 13, wood.lightened(0.2)),
                ];
                self.bars(at, &bars);
            }
            Prop::Coal => {
                let (ember, dust) = (c(0xF0A030), c(0x5A5560));
                let bars = [
                    (0, -2, 14, 2, coal),
                    (2, -4, 10, 2, coal),
                    (5, -6, 5, 2, coal),
                    (3, -3, 1, 1, ember),
                    (8, -5, 1, 1, ember),
                    (11, -2, 1, 1, ember),
                    (6, -3, 2, 1, dust),
                    (2, -1, 2, 1, dust),
                    (10, -4, 2, 1, dust),
                ];
                self.bars(at, &bars);
            }
            Prop::Horseshoe => {
                let bars = [
                    (0, 0, 2, 7, iron),
                    (7, 0, 2, 7, iron),
                    (1, 6, 7, 2, iron),
                    (2, 8, 5, 1, iron),
                    (0, 0, 1, 6, iron.lightened(0.35)),
                    (0, 2, 1, 1, coal),
                    (7, 2, 1, 1, coal),
                    (4, 7, 1, 1, coal),
                ];
                self.bars((x, -30), &bars);
            }
            Prop::Mailbox => {
                let bars = [
                    (4, -11, 2, 11, bark),
                    (0, -18, 10, 7, edge(trim)),
                    (1, -17, 8, 5, trim),
                    (1, -17, 8, 1, trim.lightened(0.25)),
                    (3, -15, 4, 1, cabin.bar()),
                    (10, -19, 1, 5, bark),
                    (10, -19, 2, 2, red),
                ];
                self.bars(at, &bars);
            }
            Prop::Ball => {
                self.circle(point(3.5, -3.5), 3.5, red);
                let bars = [(1, -4, 6, 1, c(0xFFF8EE)), (2, -6, 2, 1, c(0xFF8A8A))];
                self.bars(at, &bars);
            }
            Prop::Can => {
                let tin = c(0x7FA6C8);
                let dark = tin.darkened(0.3);
                let body = [
                    (3, -7, 6, 7, tin),
                    (3, -7, 6, 1, tin.lightened(0.3)),
                    (3, -1, 6, 1, dark),
                ];
                self.bars(at, &body);
                self.line(point(9., -3.), point(11., -7.), tin, 1);
                let handle = [
                    (10, -8, 2, 1, dark),
                    (1, -6, 2, 1, dark),
                    (0, -6, 1, 4, dark),
                    (1, -3, 2, 1, dark),
                ];
                self.bars(at, &handle);
            }
            Prop::Pumpkin => {
                let skin = c(0xF08A24);
                let bars = [
                    (1, -6, 7, 6, skin),
                    (0, -5, 9, 4, skin),
                    (3, -6, 1, 6, skin.darkened(0.2)),
                    (5, -6, 1, 6, skin.darkened(0.2)),
                    (1, -5, 1, 2, skin.lightened(0.3)),
                    (4, -8, 1, 2, c(0x3E8E3A)),
                ];
                self.bars(at, &bars);
            }
            Prop::Crate => {
                let slat = c(0xC49A62);
                let bars = [
                    (0, -8, 13, 8, edge(slat)),
                    (1, -7, 11, 6, slat),
                    (1, -4, 11, 1, slat.darkened(0.25)),
                ];
                self.bars(at, &bars);
                for left in [3, 7, 10] {
                    self.circle(point(left.into(), -10.), 2., c(0xD8382E));
                    self.bars(at, &[(left - 1, -11, 1, 1, c(0xFF9A8A))]);
                }
            }
            Prop::Sled => {
                let bars = [
                    (0, -1, 18, 1, bark),
                    (18, -3, 1, 2, bark),
                    (17, -4, 2, 1, bark),
                    (3, -4, 1, 3, bark),
                    (13, -4, 1, 3, bark),
                    (1, -6, 15, 2, c(0xD8483E)),
                    (1, -6, 15, 1, c(0xF07A6E)),
                    (2, -7, 13, 1, SNOW),
                ];
                self.bars(at, &bars);
            }
            Prop::Skis => {
                for (left, paint) in [(0, c(0xD8483E)), (3, c(0x4A7AC8))] {
                    let foot = f64::from(left);
                    self.line(point(foot, -1.), point(foot + 3., -24.), paint, 1);
                    let tip = [(left + 3, -26, 2, 1, paint), (left + 3, -25, 1, 1, paint)];
                    self.bars(at, &tip);
                }
                self.bars(at, &[(0, -2, 6, 2, SNOW)]);
            }
            Prop::Shovel => {
                let bars = [
                    (2, -18, 1, 16, wood),
                    (1, -24, 3, 1, bark),
                    (2, -24, 1, 6, wood),
                    (0, -6, 5, 6, iron),
                    (0, -6, 5, 1, iron.lightened(0.35)),
                    (-1, -2, 7, 2, SNOW),
                ];
                self.bars(at, &bars);
            }
            Prop::Woodstack => {
                for row in 0..2 {
                    for k in 0..3 - row {
                        let left = 3. + f64::from(row) * 2.5 + f64::from(k) * 5.5;
                        self.log_end(point(left, -3. - f64::from(row) * 5.), 2.8, 2.);
                    }
                }
                if cabin.season != Season::Summer {
                    self.bars(at, &[(4, -11, 10, 2, SNOW)]);
                }
            }
            Prop::Scope => {
                let pivot = point(7., -11.);
                for foot in [0., 7., 14.] {
                    self.line(pivot, point(foot, 0.), bark, 1);
                }
                let (eye, tip) = (pivot.offset(-4., 3.), pivot.offset(6., -7.));
                self.line(eye, tip, OUT, 4);
                self.line(eye, tip, c(0xE3DDCD), 2);
                self.bars(at, &[(12, -20, 3, 3, c(0xE3B341))]);
            }
        }
    }
}
