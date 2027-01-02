//! Письмо летуна: ветер вдоль горы, море облаков под вершиной, а под ним — Мурра, круглая и мохнатая.

use super::{side, Site};
use crate::{
    body::TILE,
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    catalog::Rgba,
    globe::FUR,
    math::{cos, sin, Vec2},
    world::{BREATH, WIND},
    worldgen::letters::{PILLAR, ROOM, SUMMIT, TUNNELS},
};
use core::f64::consts::{PI, TAU};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const AIR: Rgba = c(0xF2FAFF);
/// Облака: низ, середина и верх.
const CLOUD: [Rgba; 3] = [c(0xA9C1DC), c(0xD6E4F3), c(0xFFFFFF)];
/// Море облаков: верх на столько точек ниже вершины, клубы через столько и на столько в стороны.
const SEA: f64 = 198.0;
const PUFFS: f64 = 44.0;
const WIDE: f64 = 440.0;
/// Мурра под облаками: в стороне от горы, ниже вершины и радиус.
const MURRA: (f64, f64, f64) = (-152.0, 334.0, 212.0);
/// Во сколько раз она больше на вдохе.
const SWELL: f64 = 0.018;
/// Сама гора за клетками мира: склоны светлый и тёмный, пещерки и снег. Полуширина у вершины и на сколько шире у подножия.
const ROCK: [Rgba; 2] = [c(0x8F6B58), c(0x75543F)];
const SNOW: [Rgba; 2] = [c(0xF4F8FC), c(0xC9D9EA)];
const CAVE: Rgba = c(0x3E2A24);
const CAVE_EDGE: Rgba = c(0x5A3F34);
const SLOPE: (f64, f64) = (50.0, 205.0);
const LEDGE: f64 = 20.0;
/// Выше этой доли горы лежит снег.
const SNOWLINE: f64 = 0.7;
/// Края на её боку, от серединки: в долях радиуса, и цвет.
const LANDS: [(f64, f64, f64, u32); 7] = [
    (-0.66, -0.48, 0.13, 0xE8F4FF),
    (-0.36, -0.68, 0.12, 0xA98BE0),
    (0.02, -0.72, 0.13, 0xFFD77E),
    (0.38, -0.6, 0.12, 0x9AA4B4),
    (0.64, -0.38, 0.11, 0xE8602F),
    (-0.18, -0.38, 0.12, 0x2E8A5A),
    (0.22, -0.32, 0.11, 0xE9DFC6),
];

/// Струи вверх между двумя высотами, и стрелочки, чтобы было видно, куда несёт.
pub(super) fn wind(pen: &mut Pen, half: f64, (low, high): (f64, f64), age: f64, ink: Rgba) {
    let tall = low - high;
    pen.rect((-half, high, 2.0 * half, tall), ink.alpha(0.07));
    let streaks = (tall / 15.0) as i32;
    for i in 0..streaks {
        let i = f64::from(i);
        let phase = (age * 0.55 + i * 0.618) % 1.0;
        let x = half * 0.92 * (2.0 * ((i * 0.7549) % 1.0) - 1.0);
        let light = (sin(phase * PI) * 2.4).min(1.0) * 0.5;
        let y = low - tall * phase;
        pen.rect(
            (x, y, 2.0, 16.0 + 10.0 * ((i * 0.37) % 1.0)),
            ink.alpha(light),
        );
    }
    let arrows = (tall / 62.0) as i32;
    for i in 0..arrows.max(1) {
        let along = (age * 84.0 + 62.0 * f64::from(i)) % tall;
        let light = (sin(along / tall * PI) * 3.0).min(1.0) * 0.85;
        let y = low - along;
        pen.path(
            &[(-10.0, y + 9.0), (0.0, y), (10.0, y + 9.0)],
            3.0,
            ink.alpha(light),
        );
    }
}

/// Облачко с тенью снизу.
fn cloud(pen: &mut Pen, (x, y): (f64, f64), size: f64) {
    puff(pen, (x, y + 4.0), size, CLOUD[1]);
    puff(pen, (x, y), size * 0.94, CLOUD[2]);
}

fn puff(pen: &mut Pen, (x, y): (f64, f64), size: f64, ink: Rgba) {
    for (right, down, share) in [(-0.9, 0.25, 0.72), (0.0, 0.0, 1.0), (0.95, 0.3, 0.68)] {
        pen.disk((x + size * right, y + size * down), size * share, ink);
    }
}

/// Мурра с такой высоты: леса закручены, как шёрстка, две горы — точно ушки.
fn murra(pen: &mut Pen, radius: f64) {
    for way in [-1.0, 1.0] {
        let (x, y) = (way * 0.6 * radius, -0.76 * radius);
        for (half, tall, ink) in [(0.25, 0.42, FUR[0]), (0.17, 0.3, FUR[2])] {
            let peak = (x + way * 0.1 * radius, y - tall * radius);
            pen.shape(
                &[
                    (x - half * radius, y + 0.24 * radius),
                    peak,
                    (x + half * radius, y + 0.24 * radius),
                ],
                ink,
            );
        }
    }
    // Мохнатый край.
    for i in 0..84 {
        let turn = PI + PI * (f64::from(i) + 0.5) / 84.0;
        let long = radius + 5.0 + 4.0 * sin(f64::from(i) * 2.3);
        let lean = turn + 0.035;
        pen.line(
            (radius * 0.96 * cos(turn), radius * 0.96 * sin(turn)),
            (long * cos(lean), long * sin(lean)),
            3.0,
            FUR[0],
        );
    }
    pen.disk((0.0, 0.0), radius, FUR[0]);
    pen.disk((-2.0, 3.0), radius - 5.0, FUR[1]);
    for (share, ink) in [
        (0.86, FUR[2]),
        (0.7, FUR[0]),
        (0.54, FUR[2]),
        (0.38, FUR[0]),
    ] {
        let sweep = (PI * 1.06, PI * 1.94);
        pen.arc((0.0, 4.0), share * radius, sweep, 40, 7.0, ink);
    }
    // Шерстинки.
    for i in 0..120 {
        let i = f64::from(i);
        let turn = PI + PI * ((i * 0.618) % 1.0);
        let far = radius * (0.3 + 0.64 * ((i * 0.381) % 1.0));
        let (x, y) = (far * cos(turn), far * sin(turn));
        let ink = FUR[[0, 3, 2][i as usize % 3]];
        pen.rect((x, y, 5.0, 2.0), ink);
        pen.rect((x + 4.0, y + 2.0, 3.0, 2.0), ink);
    }
    // Края — пятна в этой шерсти, у каждого свой цвет.
    for (x, y, size, ink) in LANDS {
        let (x, y, size) = (x * radius, y * radius, size * radius);
        for (aside, down, share) in [(-0.5, 0.15, 0.62), (0.45, 0.2, 0.58), (0.0, -0.1, 0.74)] {
            pen.disk((x + aside * size, y + down * size), share * size, c(ink));
        }
        pen.rect(
            (x - 0.3 * size, y - 0.4 * size, 0.5 * size, 2.0),
            c(ink).lightened(0.4),
        );
        pen.rect(
            (x + 0.1 * size, y + 0.25 * size, 0.5 * size, 2.0),
            c(ink).darkened(0.2),
        );
    }
}

/// Полуширина горы на такой высоте, доля от всей: склоны в уступах.
fn slope(share: f64, way: f64) -> f64 {
    let low = 1.0 - share;
    let jag = 7.0 * sin(share * 31.0 + way) + 4.0 * sin(share * 67.0 - way);
    SLOPE.0 + SLOPE.1 * low * low.max(0.25) + jag * low.min(0.5)
}

/// Сама гора: уступ за уступом, снег на верхушке, а в пещерках темно и прохладно. Начало координат — земля на вершине.
fn mountain(pen: &mut Pen, age: f64) {
    let tall = side(SUMMIT);
    let steps = (tall / LEDGE) as i32;
    let level = |share: f64| tall * (1.0 - share);
    for step in 0..steps {
        let (low, high) = (
            f64::from(step) / f64::from(steps),
            f64::from(step + 1) / f64::from(steps),
        );
        let inks = if low >= SNOWLINE { SNOW } else { ROCK };
        for (way, ink) in [-1.0, 1.0].into_iter().zip(inks) {
            let wide = |share: f64| way * slope(share, way);
            let ledge = [
                (0.0, level(low)),
                (wide(low), level(low)),
                (wide(high), level(high)),
                (0.0, level(high)),
            ];
            pen.shape(&ledge, ink);
            // Трещинки: камень не гладкий.
            let crack = wide(low) * (0.35 + 0.4 * ((f64::from(step) * 0.618) % 1.0));
            pen.rect((crack, level(low) - 9.0, 13.0, 2.0), ink.darkened(0.12));
        }
    }
    // Снег сползает по склонам языками.
    for way in [-1.0, 1.0] {
        let ink = SNOW[usize::from(way > 0.0)];
        for i in 0..4 {
            let edge = slope(SNOWLINE, way) * way;
            let (from, to) = (
                edge * (0.4 + 0.15 * f64::from(i)),
                edge * (0.55 + 0.15 * f64::from(i)),
            );
            let drop = 20.0 + 13.0 * f64::from((i * 5 + 2) % 4);
            pen.shape(
                &[
                    (from, level(SNOWLINE)),
                    (to, level(SNOWLINE)),
                    ((from + to) * 0.5, level(SNOWLINE) + drop),
                ],
                ink,
            );
        }
    }
    let (left, right) = (
        -side(PILLAR.1 - PILLAR.0 + 1) * 0.5,
        side(PILLAR.1 - PILLAR.0 + 1) * 0.5,
    );
    for (cave, floor) in TUNNELS.into_iter().enumerate() {
        let low = side(SUMMIT - floor);
        let high = low - side(ROOM);
        pen.rect((left, high, right - left, low - high), CAVE);
        for (x, wide, drop) in [(-44.0, 18.0, 16.0), (-12.0, 12.0, 11.0), (16.0, 20.0, 18.0)] {
            pen.shape(
                &[(x, high), (x + wide * 0.5, high + drop), (x + wide, high)],
                CAVE_EDGE,
            );
        }
        for (i, (x, ink)) in [(-30.0, 0x7FE6D2), (6.0, 0xA98BE0), (34.0, 0xFFD77E)]
            .into_iter()
            .enumerate()
        {
            let light = 0.55 + 0.35 * sin(age * 1.7 + i as f64 * 2.0 + cave as f64);
            let tip = low - 9.0 - 3.0 * i as f64;
            pen.shape(
                &[(x - 3.0, low), (x, tip), (x + 4.0, low)],
                c(ink).alpha(light),
            );
        }
    }
}

impl Site<'_> {
    /// Земля на вершине, под её серединой.
    fn summit(&self) -> Option<Vec2> {
        Some(self.foot(Station::Crest)?.offset(TILE * 0.5, 0.0))
    }

    /// Мурра и море облаков. Разогнали его лапой — оно расходится в обе стороны.
    pub(super) fn peak(&self, canvas: &mut Canvas) {
        let Some(summit) = self.summit() else {
            return;
        };
        let parted = self.parted();
        canvas.aside(summit, |canvas| {
            mountain(&mut Pen(canvas), self.age);
            if parted > 0.0 {
                let (x, y, radius) = MURRA;
                // Гора, на которой стоят, ходит вместе с котиком, а Мурра под ней — дышит.
                let swell = 1.0 + SWELL * sin(self.age * TAU / BREATH);
                canvas.aside(Vec2::new(x, y), |canvas| {
                    canvas.faded(parted, |canvas| murra(&mut Pen(canvas), radius * swell));
                });
            }
            self.sea(&mut Pen(canvas), parted);
        });
    }

    fn parted(&self) -> f64 {
        if self.is_done(Station::Vista) {
            let share = self.mission.act.peak.parted();
            share * share * (3.0 - 2.0 * share)
        } else {
            0.0
        }
    }

    fn sea(&self, pen: &mut Pen, parted: f64) {
        if parted >= 1.0 {
            return;
        }
        let count = (2.0 * WIDE / PUFFS) as i32;
        for (row, ink) in [(0, CLOUD[1]), (1, CLOUD[2]), (2, CLOUD[1]), (3, CLOUD[0])] {
            let row = f64::from(row);
            let drift = (self.age * (3.0 + row)) % PUFFS;
            for i in 0..count {
                let x = -WIDE + PUFFS * (f64::from(i) + 0.5 * (row % 2.0)) + drift;
                let y = SEA + 24.0 * row + 7.0 * sin(f64::from(i) * 2.1 + row);
                let aside = x.signum() * parted * (WIDE * 1.3 + 40.0 * row);
                puff(
                    pen,
                    (x + aside, y),
                    27.0 + 4.0 * sin(f64::from(i) * 1.3),
                    ink,
                );
            }
        }
    }

    /// Ветер по обе стороны горы, облака у её боков — и стрелки там, где гора качается.
    pub(super) fn peak_wind(&self, canvas: &mut Canvas) {
        for (column, top) in self.mission.winds() {
            let foot = self.ground(column);
            let high = -side(top) - 34.0;
            canvas.aside(foot, |canvas| {
                wind(&mut Pen(canvas), WIND, (0.0, high), self.age, AIR);
            });
        }
        let Some(summit) = self.summit() else {
            return;
        };
        let parted = self.parted();
        canvas.aside(summit, |canvas| {
            let mut pen = Pen(canvas);
            snow_cap(&mut pen);
            if parted < 1.0 {
                for (x, y, size) in [
                    (-62.0, 214.0, 20.0),
                    (58.0, 222.0, 23.0),
                    (4.0, 240.0, 22.0),
                ] {
                    let way = if x < 0.0 { -1.0 } else { 1.0 };
                    let drift = 4.0 * sin(self.age * 0.6 + x);
                    cloud(&mut pen, (x + drift + way * parted * 420.0, y), size);
                }
            }
        });
        let (sway, is_breathing) = (self.mission.sway(), self.mission.is_open(Station::Breath));
        if is_breathing {
            canvas.aside(summit, |canvas| {
                for x in [-66.0, 66.0] {
                    arrow(&mut Pen(canvas), (x, -26.0), sway);
                }
            });
        }
    }
}

/// Снег на самой вершине: он свисает с края, а под ним — камень.
fn snow_cap(pen: &mut Pen) {
    let half = side(PILLAR.1 - PILLAR.0 + 1) * 0.5 + 2.0;
    for (i, drop) in [7.0, 15.0, 9.0, 20.0, 12.0, 17.0, 8.0, 13.0]
        .into_iter()
        .enumerate()
    {
        let wide = half * 2.0 / 8.0;
        let left = -half + wide * i as f64;
        pen.rect((left, 0.0, wide, 9.0), SNOW[0]);
        pen.shape(
            &[
                (left, 8.0),
                (left + wide, 8.0),
                (left + wide * 0.5, 8.0 + drop),
            ],
            SNOW[0],
        );
        pen.rect((left + 2.0, 3.0, wide * 0.5, 2.0), SNOW[1]);
    }
}

/// Стрелка вверх и вниз: светлее тот конец, куда сейчас идёт гора.
fn arrow(pen: &mut Pen, (x, y): (f64, f64), sway: f64) {
    let high = c(0xFFD77E);
    pen.rect((x - 2.0, y - 12.0, 4.0, 24.0), high.alpha(0.75));
    for way in [-1.0, 1.0] {
        let light = if sway * way > 0.0 { 1.0 } else { 0.45 };
        let tip = y + way * 21.0;
        pen.shape(
            &[
                (x - 9.0, tip - way * 10.0),
                (x, tip),
                (x + 9.0, tip - way * 10.0),
            ],
            high.alpha(light),
        );
    }
}
