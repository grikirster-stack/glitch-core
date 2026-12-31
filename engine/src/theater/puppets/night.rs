//! Куклы двух сказок о ночном небе. Молоко, которое кто-то пролил через всю сцену: кувшин, следы, капли — и звёзды, из
//! которых дорожка сложена на самом деле. И луна, у которой каждую ночь не хватает другого бочка, а рядом сыр, мышь и
//! солнце.

use super::{
    super::{Slice, Trail},
    c, dot, part, rows, CREAM, GOLD, OUTLINE, PINK, STEEL,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{cos, round, sin, sqrt, Vec2},
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

/// Свет, середина и тень.
const MILK: [Rgba; 3] = [c(0xFFFFFF), c(0xEFEBFF), c(0xBDB8E8)];
const CLAY: [Rgba; 3] = [c(0x9CC4FF), c(0x5C8FE0), c(0x33569C)];
const MOON: [Rgba; 3] = [c(0xFFF3C4), c(0xFFE08A), c(0xD9B25E)];
const CHEESE: [Rgba; 3] = [c(0xFFE68A), c(0xFFC93C), c(0xCF8E1A)];
const MOUSE: [Rgba; 2] = [c(0xBFC2D2), c(0x8C90A6)];
const SUN: [Rgba; 2] = [c(0xFFEE9A), c(0xFFB938)];
/// Тёмный бок луны: она никуда не делась.
const DIM: Rgba = c(0x3A3F78);
const PRINT: Rgba = c(0x6E69B4);

/// Половина сцены: дальше столбы балаганчика.
const HALF: i32 = 22;
const RADIUS: f64 = 8.0;

// ------------------------------------------------------------------ МОЛОКО

/// Как идёт дорожка: слева выше, справа ниже, и чуть волной.
fn course(x: i32) -> f32 {
    let x = f64::from(x);
    round(0.24 * x + 2.5 * sin(x * 0.2)) as f32
}

/// Кувшин наклонился вправо, и из носика льётся.
pub(super) fn jug(canvas: &mut Canvas) {
    // Строка, левый край и ширина: горлышко, шейка, круглый бок. Чем выше строка, тем она правее — кувшин кренится.
    const BODY: [(i32, i32, i32); 15] = [
        (-8, -4, 9),
        (-7, -4, 9),
        (-6, -3, 6),
        (-5, -3, 6),
        (-4, -3, 6),
        (-3, -4, 8),
        (-2, -5, 10),
        (-1, -6, 12),
        (0, -6, 12),
        (1, -6, 12),
        (2, -6, 12),
        (3, -6, 12),
        (4, -5, 10),
        (5, -5, 10),
        (6, -4, 8),
    ];
    const HANDLE: [(i32, i32, i32); 7] = [
        (-5, -7, 4),
        (-4, -8, 2),
        (-3, -9, 2),
        (-2, -9, 2),
        (-1, -9, 2),
        (0, -9, 3),
        (1, -8, 2),
    ];
    let lean = |(y, left, wide): (i32, i32, i32)| {
        let left = left - round(f64::from(y) * 0.35);
        Rect::new(left as f32, y as f32, wide as f32, 1.0)
    };
    part(canvas, &HANDLE.map(lean), CLAY[2]);
    let body = BODY.map(lean);
    let stream = [
        Rect::new(8.0, -7.0, 2.0, 2.0),
        Rect::new(9.0, -5.0, 2.0, 7.0),
    ];
    part(canvas, &stream, MILK[1]);
    part(canvas, &body, CLAY[1]);
    for row in body {
        canvas.rect(Rect { w: 2.0, ..row }, CLAY[0]);
        let shade = Rect::new(row.right() - 2.0, row.y, 2.0, 1.0);
        canvas.rect(shade, CLAY[2]);
    }
    canvas.rect(lean((-8, -3, 8)), MILK[0]);
    // На боку нарисована капля.
    for row in [(-1, -1, 1), (0, -1, 2), (1, -2, 4), (2, -2, 4), (3, -1, 2)] {
        canvas.rect(lean(row), CREAM);
    }
}

/// Дорожка через всю сцену: молоко, оно же вблизи, молоко, которое светится, или звёзды.
pub(super) fn trail(canvas: &mut Canvas, look: Trail, time: f64) {
    if look == Trail::Stars {
        return stars(canvas, time);
    }
    let half = if look == Trail::Near { 5.0 } else { 2.0 };
    for x in -HALF..HALF {
        let (left, y) = (x as f32, course(x));
        let column = Rect::new(left, y - half, 1.0, half * 2.0 + 1.0);
        if look == Trail::Glows {
            let level = 0.2 + 0.12 * sin(time * 2.4 + f64::from(x) * 0.3);
            let halo = Rect::new(left, column.y - 3.0, 1.0, column.h + 6.0);
            canvas.rect(halo, MILK[0].alpha(level));
        }
        let edge = Rect::new(left, column.y - 1.0, 1.0, column.h + 2.0);
        canvas.rect(edge, OUTLINE);
        canvas.rect(column, MILK[1]);
        canvas.rect(Rect { h: 1.0, ..column }, MILK[0]);
        canvas.rect(Rect::new(left, y + half, 1.0, 1.0), MILK[2]);
    }
    if look == Trail::Milk {
        for (x, phase) in [(-9, 0.0), (4, 0.4), (15, 0.7)] {
            let share = (time * 0.5 + phase) % 1.0;
            let y = course(x) + 3.0 + round(6.0 * share * share) as f32;
            canvas.rect(Rect::new(x as f32, y, 2.0, 2.0), MILK[1].alpha(1.0 - share));
        }
    }
}

/// Вблизи дорожка рассыпалась на звёзды, и каждая мерцает по-своему.
fn stars(canvas: &mut Canvas, time: f64) {
    for x in -HALF..HALF {
        let y = course(x);
        canvas.rect(Rect::new(x as f32, y - 5.0, 1.0, 11.0), MILK[2].alpha(0.16));
        canvas.rect(Rect::new(x as f32, y - 3.0, 1.0, 7.0), MILK[2].alpha(0.22));
    }
    for i in 0..34 {
        let x = -HALF + 1 + (i * 17) % 42;
        let y = course(x) + ((i * 5) % 9 - 4) as f32;
        let level = 0.6 + 0.4 * sin(time * (2.0 + f64::from(i % 5) * 0.6) + f64::from(i));
        let color = if i % 4 == 0 { GOLD } else { MILK[0] };
        dot(canvas, x as f32, y, color.alpha(level));
        if i % 5 == 0 {
            for (right, down) in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
                dot(canvas, x as f32 + right, y + down, color.alpha(level * 0.7));
            }
        }
    }
}

/// Следы маленьких лапок поверх молока: подушечка и три пальчика. Шагали слева направо, то одной лапкой, то другой.
pub(super) fn prints(canvas: &mut Canvas) {
    for (i, x) in [-19, -11, -3, 5, 13].into_iter().enumerate() {
        let (left, y) = (x as f32, course(x + 2) + (i % 2) as f32 * 3.0 - 1.0);
        canvas.rect(Rect::new(left + 1.0, y, 3.0, 2.0), PRINT);
        for (toe, up) in [(0.0, 1.0), (2.0, 2.0), (4.0, 1.0)] {
            dot(canvas, left + toe, y - up, PRINT);
        }
    }
}

pub(super) fn pebble(canvas: &mut Canvas) {
    let stone = [
        Rect::new(-2.0, -1.0, 4.0, 2.0),
        Rect::new(-1.0, -2.0, 2.0, 4.0),
    ];
    part(canvas, &stone, STEEL[1]);
    dot(canvas, -1.0, -1.0, STEEL[0]);
}

/// Кружка обычного молока: она не светится.
pub(super) fn mug(canvas: &mut Canvas) {
    let handle = [
        Rect::new(3.0, -2.0, 2.0, 1.0),
        Rect::new(5.0, -1.0, 1.0, 3.0),
        Rect::new(3.0, 2.0, 2.0, 1.0),
    ];
    part(canvas, &handle, CLAY[2]);
    part(canvas, &[Rect::new(-5.0, -4.0, 8.0, 8.0)], CLAY[1]);
    canvas.rect(Rect::new(-5.0, -4.0, 1.0, 8.0), CLAY[0]);
    canvas.rect(Rect::new(-5.0, 0.0, 8.0, 1.0), CREAM);
    canvas.rect(Rect::new(-4.0, -5.0, 6.0, 2.0), MILK[1]);
    canvas.rect(Rect::new(-4.0, -5.0, 6.0, 1.0), MILK[0]);
}

/// Семь капель врозь, и каждая мигает в своё время.
pub(super) fn drops(canvas: &mut Canvas, time: f64) {
    for i in 0..7 {
        let x = -18 + 6 * i;
        let y = course(x) + if i % 2 == 0 { -2.0 } else { 3.0 };
        let speed = 2.2 + 0.7 * f64::from(i * 3 % 5);
        let level = 0.35 + 0.65 * sin(time * speed + f64::from(i) * 1.3).abs();
        let at = Vec2::new(f64::from(x), f64::from(y));
        canvas.aside(at, |canvas| {
            let shape = [
                Rect::new(0.0, -3.0, 1.0, 1.0),
                Rect::new(-1.0, -2.0, 3.0, 4.0),
                Rect::new(-2.0, -1.0, 5.0, 2.0),
            ];
            part(canvas, &shape, DIM.lerp(MILK[1], level));
            dot(canvas, -1.0, -1.0, MILK[0].alpha(level));
        });
    }
}

// ------------------------------------------------------------------ ЛУНА

/// Строки луны, от которых видна доля от `from` до `to`: минус единица — левый край, единица — правый.
fn lit(from: f64, to: f64) -> impl Iterator<Item = Rect> {
    rows(RADIUS).filter_map(move |row| {
        let half = f64::from(row.right());
        let (left, right) = (round(half * from) as f32, round(half * to) as f32);
        (left < right).then(|| Rect::new(left, row.y, right - left, 1.0))
    })
}

fn craters(canvas: &mut Canvas, shown: &[Rect]) {
    for (x, y, w, h) in [
        (-4.0, -4.0, 3.0, 2.0),
        (2.0, 1.0, 3.0, 2.0),
        (-3.0, 3.0, 2.0, 2.0),
        (-7.0, 0.0, 1.0, 2.0),
    ] {
        let spot = Rect::new(x, y, w, h);
        if (0..h as i32).all(|row| {
            let line = Rect::new(x, y + row as f32, w, 1.0);
            shown.iter().any(|rect| rect.encloses(line))
        }) {
            canvas.rect(spot, MOON[2]);
        }
    }
}

/// То, что осталось от луны.
pub(super) fn slice(canvas: &mut Canvas, what: Slice) {
    let shown: Vec<Rect> = match what {
        // Откушено справа сверху, со следами зубов.
        Slice::Bitten => {
            let bite = |y: f32| {
                let y = f64::from(y) + 2.5;
                (y.abs() < 5.0).then(|| 7.0 - sqrt(25.0 - y * y))
            };
            let rest = rows(RADIUS).map(|row| match bite(row.y) {
                Some(edge) => {
                    let tooth = if row.y as i32 % 2 == 0 { 0.0 } else { 1.0 };
                    let right = row.right().min(round(edge) as f32 + tooth);
                    Rect::new(row.x, row.y, right - row.x, 1.0)
                }
                None => row,
            });
            rest.collect()
        }
        Slice::Horn => lit(-1.0, -0.4).collect(),
        Slice::Nail => lit(0.66, 1.0).collect(),
    };
    part(canvas, &shown, MOON[1]);
    if let Some(top) = shown.first() {
        canvas.rect(*top, MOON[0]);
    }
    craters(canvas, &shown);
}

/// Луна целая, а солнце ходит вокруг: сторона, где оно, светлая. `turn` — где солнце сейчас: ноль — перед луной.
fn lamp(canvas: &mut Canvas, turn: f64) {
    let (aside, near) = (sin(turn), cos(turn));
    let sun = |canvas: &mut Canvas| {
        let at = Vec2::new(15.0 * aside, 9.5 * near - 1.0);
        canvas.aside(at.rounded(), |canvas| sun(canvas, 4.2 + near, turn));
    };
    if near < 0.0 {
        sun(canvas);
    }
    let whole: Vec<Rect> = rows(RADIUS).collect();
    part(canvas, &whole, DIM);
    let (from, to) = if aside >= 0.0 {
        (-near, 1.0)
    } else {
        (-1.0, near)
    };
    let shown: Vec<Rect> = lit(from, to).collect();
    shown.iter().for_each(|&rect| canvas.rect(rect, MOON[1]));
    craters(canvas, &shown);
    if near >= 0.0 {
        sun(canvas);
    }
}

fn sun(canvas: &mut Canvas, radius: f64, turn: f64) {
    for ray in 0..8 {
        let way = Vec2::from_angle(f64::from(ray) / 8.0 * TAU + turn * 0.7);
        for far in [radius + 1.6, radius + 2.6] {
            let at = (way * far).rounded();
            dot(canvas, at.x, at.y, SUN[1]);
        }
    }
    for (radius, color) in [(radius, SUN[1]), (radius - 1.4, SUN[0])] {
        rows(radius).for_each(|rect| canvas.rect(rect, color));
    }
}

/// Солнце стоит слева, и светлый бок у луны слева. Потом оно переходит направо.
pub(super) fn sunny(canvas: &mut Canvas, time: f64) {
    let side = if time % 5.0 < 2.5 { -0.25 } else { 0.25 };
    lamp(canvas, side * TAU);
}

/// Полный круг за шесть секунд: от целой луны до тёмной и обратно.
pub(super) fn phases(canvas: &mut Canvas, time: f64) {
    lamp(canvas, time / 6.0 * TAU);
}

/// Сыр такой же круглый и жёлтый, только дырки насквозь.
pub(super) fn cheese(canvas: &mut Canvas) {
    let disc: Vec<Rect> = rows(RADIUS).collect();
    part(canvas, &disc, CHEESE[1]);
    canvas.rect(Rect::new(-4.0, -7.0, 6.0, 1.0), CHEESE[0]);
    for (x, y, side) in [
        (-5.0, -4.0, 3.0),
        (1.0, -2.0, 4.0),
        (-4.0, 2.0, 3.0),
        (3.0, 4.0, 2.0),
    ] {
        canvas.rect(Rect::new(x, y, side, side), CHEESE[2]);
        canvas.rect(Rect::new(x, y, side, 1.0), OUTLINE.alpha(0.5));
    }
}

pub(super) fn mouse(canvas: &mut Canvas) {
    let ears = [
        Rect::new(-6.0, -7.0, 4.0, 4.0),
        Rect::new(2.0, -7.0, 4.0, 4.0),
    ];
    part(canvas, &ears, MOUSE[1]);
    for ear in ears {
        canvas.rect(ear.grow(-1.0), PINK);
    }
    let head = [
        Rect::new(-4.0, -4.0, 8.0, 6.0),
        Rect::new(-2.0, 2.0, 4.0, 1.0),
    ];
    part(canvas, &head, MOUSE[0]);
    for x in [-3.0, 2.0] {
        canvas.rect(Rect::new(x, -2.0, 1.0, 2.0), OUTLINE);
    }
    canvas.rect(Rect::new(-1.0, 1.0, 2.0, 1.0), PINK);
}

/// Фонарик светит вправо и вверх.
pub(super) fn torch(canvas: &mut Canvas) {
    for i in 0..13 {
        let (far, wide) = (i as f32, round(f64::from(i) * 0.7) as f32);
        let beam = Rect::new(2.0 + far, -2.0 - wide, 1.0, 5.0 + 2.0 * wide);
        canvas.rect(beam, GOLD.alpha(0.34 * (1.0 - f64::from(i) / 13.0)));
    }
    part(canvas, &[Rect::new(-5.0, -1.0, 5.0, 3.0)], CLAY[1]);
    part(canvas, &[Rect::new(0.0, -2.0, 2.0, 5.0)], STEEL[1]);
    canvas.rect(Rect::new(1.0, -1.0, 1.0, 3.0), GOLD);
}
