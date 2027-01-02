//! Письмо рудокопа: старые кости, раскоп, на дне которого тёплый бирюзовый мех, — а потом за холмами встают уши и хвост.

use super::{brood::purr, peak::wind, side, Site, WARM};
use crate::{
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    catalog::Rgba,
    globe::FUR,
    knock::halo,
    math::{cos, pow, sin, Vec2},
    world::RISES,
    worldgen::{letters::PIT, Cell},
};
use alloc::vec::Vec;
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const BONE: [Rgba; 3] = [c(0xBFAE8C), c(0xE9DFC6), c(0xFFF8E6)];
const STRIPE: Rgba = c(0x1F4F4E);
const TIP: Rgba = c(0xDDEFE2);
const PINK: Rgba = c(0xE79AA8);
const GLOW: Rgba = Rgba::rgb(1.0, 0.69, 0.42);
/// Где лежат кости мурозавра: череп и рёбра, столбцы от середины сцены.
const SKULL: i32 = -15;
const RIBS: i32 = -7;
/// Уши и хвост: столбцы от середины сцены. Полуширина уха и его высота, а растёт оно из-под земли — вот с такой глубины.
const EARS: [i32; 2] = [17, 28];
const TAIL: i32 = 3;
const EAR: (f64, f64) = (70.0, 158.0);
const ROOT: f64 = 40.0;
/// Пока они не поднялись, их не видно: они ниже на столько точек.
const SUNK: f64 = 190.0;

impl Site<'_> {
    /// Насколько поднялись уши и хвост: от нуля до единицы.
    fn risen(&self) -> f64 {
        if !self.is_done(Station::Ears) {
            return 0.0;
        }
        let is_last = self.mission.found.last() == Some(&Station::Ears);
        let share = if is_last {
            (self.mission.act.time / RISES).min(1.0)
        } else {
            1.0
        };
        share * share * (3.0 - 2.0 * share)
    }

    /// Всё, что за клетками мира: кости, а потом — уши и хвост самой Мурры.
    pub(super) fn flank(&self, canvas: &mut Canvas) {
        let (risen, age) = (self.risen(), self.age);
        if risen > 0.0 {
            let sunk = (1.0 - risen) * SUNK;
            for (i, (aside, way)) in EARS.into_iter().zip([-1.0, 1.0]).enumerate() {
                // Ушко изредка вздрагивает: приснилось что-то.
                let twitch = if (age + 1.3 * i as f64) % 3.4 > 3.1 {
                    7.0
                } else {
                    0.0
                };
                canvas.aside(self.ground(aside).offset(0.0, sunk), |canvas| {
                    ear(&mut Pen(canvas), way, twitch);
                });
            }
            let middle = side(EARS[1] - EARS[0]) * 0.5;
            canvas.aside(self.ground(EARS[0]).offset(middle, sunk), |canvas| {
                crown(&mut Pen(canvas));
            });
            canvas.aside(self.ground(TAIL).offset(0.0, sunk), |canvas| {
                tail(&mut Pen(canvas), age);
            });
        }
        canvas.aside(self.ground(SKULL), |canvas| skull(&mut Pen(canvas)));
        canvas.aside(self.ground(RIBS), |canvas| ribs(&mut Pen(canvas)));
    }

    /// Дно раскопа: мех там, где землю уже убрали.
    pub(super) fn flank_fur(&self, canvas: &mut Canvas) {
        let (aside, half, deep) = PIT;
        let bottom = self.ground(aside).offset(0.0, side(deep));
        let Cell { x, y } = self.world.land.camp;
        let space = self.world.space();
        let breath = 1.5 * sin(self.age * 1.9);
        let is_warm = self.mission.has(Station::Pit) || !self.mission.is_running();
        canvas.aside(bottom, |canvas| {
            if is_warm {
                let light = 0.3 + 0.06 * sin(self.age * 1.9);
                halo(canvas, Vec2::new(0.0, -4.0), 74.0, GLOW.alpha(light));
            }
            let mut pen = Pen(canvas);
            for column in -half..=half {
                if space.def(x + aside + column, y + deep).solid {
                    continue;
                }
                fur(&mut pen, side(column) - 8.0, breath, column);
            }
            if self.mission.act.held > 0.0 && self.mission.is_open(Station::Fur) {
                for i in 0..4 {
                    let share = (self.age * 0.5 + f64::from(i) * 0.25) % 1.0;
                    let x = 18.0 * sin(f64::from(i) * 2.1 + share);
                    heart(&mut pen, (x, -14.0 - 40.0 * share), PINK.alpha(1.0 - share));
                }
            }
            if self.mission.has(Station::Fur) {
                let high = -side(deep) - 40.0;
                wind(&mut pen, side(half) + 9.0, (0.0, high), self.age, WARM);
            }
        });
    }

    /// Гладят — и под лапой мурлычет.
    pub(super) fn flank_paw(&self, canvas: &mut Canvas) {
        if self.mission.act.held > 0.0 && self.mission.is_open(Station::Fur) {
            canvas.aside(self.world.hero.position, |canvas| {
                purr(&mut Pen(canvas), self.age, WARM);
            });
        }
    }
}

/// Клетка меха: верх в кисточках, полоска и шерстинки.
fn fur(pen: &mut Pen, left: f64, breath: f64, column: i32) {
    let high = -4.0 - breath;
    pen.rect((left, high, 16.0, 20.0 - high), FUR[1]);
    for i in 0..4 {
        let x = left + 4.0 * f64::from(i);
        let tall = 3.0 + f64::from((i * 7 + column * 5).rem_euclid(3));
        pen.shape(
            &[
                (x, high + 1.0),
                (x + 3.0, high - tall),
                (x + 5.0, high + 1.0),
            ],
            FUR[2],
        );
    }
    if column == 0 {
        pen.rect((left + 5.0, high + 2.0, 6.0, 18.0), STRIPE.alpha(0.55));
    }
    for i in 0..5 {
        let (x, y) = (
            left + f64::from((i * 5 + 2) % 14),
            high + 4.0 + 3.0 * f64::from(i),
        );
        pen.rect((x, y, 3.0, 1.0), FUR[3]);
    }
}

fn heart(pen: &mut Pen, (x, y): (f64, f64), ink: Rgba) {
    pen.rect((x - 3.0, y - 2.0, 3.0, 3.0), ink);
    pen.rect((x + 1.0, y - 2.0, 3.0, 3.0), ink);
    pen.rect((x - 2.0, y, 5.0, 3.0), ink);
    pen.rect((x - 1.0, y + 2.0, 3.0, 2.0), ink);
    pen.rect((x, y + 3.0, 1.0, 2.0), ink);
}

/// Точка края уха: `along` — от левого основания (−1) через кончик (0) к правому (1). Бока у него чуть выпуклые.
fn rim(along: f64, (half, tall): (f64, f64), lean: f64) -> (f64, f64) {
    let high = 1.0 - pow(along.abs(), 1.25);
    (along * half + lean * high, ROOT - (tall + ROOT) * high)
}

/// Ухо размером с гору: мохнатое по краю, розовое внутри.
fn ear(pen: &mut Pen, way: f64, twitch: f64) {
    let (half, tall) = (EAR.0, EAR.1 - twitch);
    let lean = way * (16.0 + twitch);
    let shape = |share: f64| -> [(f64, f64); 17] {
        let size = (half * share, tall * (0.25 + 0.75 * share));
        core::array::from_fn(|i| rim(i as f64 / 8.0 - 1.0, size, lean * share))
    };
    for i in 0..64 {
        let along = (f64::from(i) + 0.5) / 32.0 - 1.0;
        let (x, y) = rim(along, (half, tall), lean);
        let long = 5.0 + 2.0 * sin(f64::from(i) * 2.7);
        let out = if along < 0.0 { -0.6 } else { 0.6 };
        pen.line(
            (x - out * 4.0, y + 4.0),
            (x + out * long, y - long),
            3.0,
            FUR[0],
        );
    }
    pen.shape(&shape(1.0), FUR[0]);
    pen.shape(&shape(0.93), FUR[1]);
    pen.shape(&shape(0.66), PINK.darkened(0.12));
    pen.shape(&shape(0.56), PINK);
    // Пушок внутри.
    for i in 0..7 {
        let x = half * 0.5 * (f64::from(i) / 3.0 - 1.0);
        let high = 96.0 - 12.0 * (f64::from(i) - 3.0).abs();
        let ink = if i % 2 == 0 { TIP } else { FUR[3] };
        pen.shape(
            &[
                (x - 8.0, ROOT),
                (x + lean * 0.35, ROOT - high - 20.0),
                (x + 8.0, ROOT),
            ],
            ink,
        );
    }
}

/// Макушка между ушами: пологий мохнатый холм и полоски на лбу.
fn crown(pen: &mut Pen) {
    let (radius, rise, half) = (330.0, 40.0, 172.0);
    let top = |x: f64| x * x / (2.0 * radius) - rise;
    for (lower, ink) in [(-3.0, FUR[0]), (1.0, FUR[1])] {
        let arc = (0..=24).map(|i| half * (f64::from(i) / 12.0 - 1.0));
        let arc = arc.map(|x| (x, top(x) + lower));
        let hill: Vec<(f64, f64)> = arc.chain([(half, ROOT), (-half, ROOT)]).collect();
        pen.shape(&hill, ink);
    }
    for (x, tall) in [(-26.0, 22.0), (0.0, 30.0), (26.0, 22.0)] {
        pen.shape(
            &[
                (x - 5.0, -rise + 4.0),
                (x + 5.0, -rise + 4.0),
                (x + 1.0, -rise + 4.0 + tall),
            ],
            STRIPE,
        );
    }
    for i in 0..46 {
        let i = f64::from(i);
        let x = 0.94 * half * (2.0 * ((i * 0.618) % 1.0) - 1.0);
        let y = top(x) + 6.0 + 34.0 * ((i * 0.381) % 1.0);
        let ink = FUR[[2, 3, 0][i as usize % 3]];
        pen.rect((x, y, 5.0, 2.0), ink);
        pen.rect((x + 4.0, y + 2.0, 3.0, 2.0), ink);
    }
}

/// Хвост в полоску, кончик у него светлый, и он чуть качается.
fn tail(pen: &mut Pen, age: f64) {
    for i in 0..30 {
        let share = f64::from(i) / 29.0;
        let bend = -34.0 * sin(share * PI * 0.95) + 38.0 * share * share;
        let (x, y) = (bend + 9.0 * share * sin(age * 1.1), 24.0 - 140.0 * share);
        let ink = match i {
            25.. => TIP,
            _ if i / 4 % 2 == 0 => FUR[1],
            _ => STRIPE,
        };
        pen.disk((x, y), 15.0 - 3.0 * share, FUR[0]);
        pen.disk((x, y), 12.5 - 3.0 * share, ink);
    }
}

/// Череп мурозавра: он давно тут лежит и никого не пугает.
fn skull(pen: &mut Pen) {
    pen.disk((-4.0, -20.0), 21.0, BONE[0]);
    pen.disk((-5.0, -21.0), 19.0, BONE[1]);
    pen.shape(
        &[(6.0, -32.0), (40.0, -22.0), (42.0, -6.0), (6.0, -2.0)],
        BONE[1],
    );
    pen.rect((4.0, -4.0, 37.0, 4.0), BONE[0]);
    for way in [-1.0, 1.0] {
        pen.shape(
            &[
                (-5.0 + way * 16.0, -32.0),
                (-5.0 + way * 15.0, -52.0),
                (-5.0 + way * 4.0, -38.0),
            ],
            BONE[0],
        );
    }
    pen.disk((-2.0, -22.0), 6.0, c(0x4A3626));
    pen.rect((34.0, -19.0, 4.0, 3.0), c(0x4A3626));
    for i in 0..5 {
        let x = 12.0 + 6.0 * f64::from(i);
        pen.shape(&[(x, -8.0), (x + 2.0, -2.0), (x + 4.0, -8.0)], BONE[2]);
    }
}

/// Рёбра торчат из земли дугами.
fn ribs(pen: &mut Pen) {
    for i in 0..6 {
        let x = 20.0 * f64::from(i);
        let tall = 56.0 - 5.0 * (f64::from(i) - 2.0).abs();
        let points: [(f64, f64); 9] = core::array::from_fn(|step| {
            let turn = PI * 0.5 * step as f64 / 8.0;
            (x + 26.0 * (1.0 - cos(turn)), -tall * sin(turn))
        });
        pen.path(&points, 6.0, BONE[0]);
        pen.path(&points, 4.0, BONE[1]);
    }
    pen.line((20.0, -57.0), (128.0, -52.0), 7.0, BONE[0]);
    pen.line((20.0, -58.0), (128.0, -53.0), 4.0, BONE[1]);
}
