//! Куклы своей сказки: герой, встречный и пропажа, какими их выбрал игрок. У носка, клубка и камешка есть глаза: в сказке
//! они живые. Герой и встречный стоят на своих лапках, остальные куклы держатся за середину.

use super::{
    super::own::{Friend, What, Who},
    c, cat, dot, kitten, night, part, paw, rows,
    seed::{self, note},
    sock, star, Cue, CREAM, GOLD, KIR, OUTLINE, PINK, SOCK, STEEL,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    math::Vec2,
    theater::Side,
};
use alloc::vec::Vec;

const MOON: [Rgba; 3] = [c(0xFFF3C4), c(0xFFE08A), c(0xD9B25E)];
const CHEESE: [Rgba; 3] = [c(0xFFE68A), c(0xFFC93C), c(0xCF8E1A)];
const PAPER: [Rgba; 3] = [c(0xF6E9C8), c(0xD9C08E), c(0xE0483E)];

/// Два глаза: левый верхний угол первого и сколько точек до второго. Глядят вправо или влево.
fn eyes(canvas: &mut Canvas, (x, y): (f32, f32), gap: f32, is_left: bool) {
    for x in [x, x + gap] {
        canvas.rect(Rect::new(x, y, 2.0, 2.0), CREAM);
        dot(canvas, if is_left { x } else { x + 1.0 }, y + 1.0, OUTLINE);
    }
}

/// Кукла с серединой на столько точек выше лапок.
fn above(canvas: &mut Canvas, up: f64, draw: impl FnOnce(&mut Canvas)) {
    canvas.aside(Vec2::new(0.0, -up), draw);
}

pub(super) fn hero(canvas: &mut Canvas, who: Who, cue: Cue) {
    match who {
        Who::You => above(canvas, 5.0, |canvas| cat(canvas, [cue.fur, GOLD], 1.0)),
        Who::Mouse => above(canvas, 4.0, night::mouse),
        Who::Kitten => above(canvas, 5.0, |canvas| kitten(canvas, tone(SCALE[1]))),
        Who::Sock => above(canvas, 5.0, |canvas| alive(canvas, Side::Right)),
        Who::Ball => above(canvas, 8.0, |canvas| {
            super::ball(canvas, cue.spin);
            eyes(canvas, (-3.0, -3.0), 4.0, false);
            smile(canvas, (-1.0, 2.0));
        }),
        Who::Pebble => above(canvas, 5.0, pebble),
    }
}

/// Встречный приходит справа и глядит на героя.
pub(super) fn mate(canvas: &mut Canvas, friend: Friend, cue: Cue) {
    match friend {
        Friend::Paw => above(canvas, 7.0, |canvas| paw(canvas, cue.room)),
        Friend::Eye => above(canvas, 6.0, |canvas| seed::far_eye(canvas, cue.time)),
        Friend::Kir => above(canvas, 5.0, |canvas| cat(canvas, KIR, -1.0)),
        Friend::Singer => {
            above(canvas, 5.0, |canvas| kitten(canvas, tone(SCALE[4])));
            let over = Vec2::new(-1.0, -16.0);
            canvas.aside(over, |canvas| note(canvas, 4, cue.time));
        }
        Friend::Sock => above(canvas, 5.0, |canvas| alive(canvas, Side::Left)),
    }
}

/// Носок с глазами: глядит туда же, куда смотрит его нос.
fn alive(canvas: &mut Canvas, side: Side) {
    sock(canvas, side);
    let left = if side == Side::Left { -1.0 } else { -3.0 };
    canvas.rect(Rect::new(left, -3.0, 4.0, 1.0), SOCK[0]);
    eyes(canvas, (left, -4.0), 2.0, side == Side::Left);
}

fn smile(canvas: &mut Canvas, (x, y): (f32, f32)) {
    canvas.rect(Rect::new(x, y + 1.0, 2.0, 1.0), OUTLINE);
    dot(canvas, x - 1.0, y, OUTLINE);
    dot(canvas, x + 2.0, y, OUTLINE);
}

/// Камешек побольше того, что летал в молоко: у него видно лицо.
fn pebble(canvas: &mut Canvas) {
    let stone = [
        Rect::new(-6.0, -3.0, 12.0, 6.0),
        Rect::new(-4.0, -5.0, 8.0, 9.0),
    ];
    part(canvas, &stone, STEEL[1]);
    canvas.rect(Rect::new(-4.0, -5.0, 6.0, 1.0), STEEL[0]);
    canvas.rect(Rect::new(-6.0, -3.0, 2.0, 2.0), STEEL[0]);
    canvas.rect(Rect::new(-4.0, 3.0, 8.0, 1.0), STEEL[2]);
    canvas.rect(Rect::new(4.0, 1.0, 2.0, 2.0), STEEL[2]);
    eyes(canvas, (-2.0, -3.0), 4.0, false);
    smile(canvas, (0.0, 1.0));
}

/// Пропажа: не шире двенадцати точек, чтобы влезла и в облачко, и под бок к Мурре.
pub(super) fn lost(canvas: &mut Canvas, what: What) {
    match what {
        What::Moon => {
            let disc: Vec<Rect> = rows(6.0).collect();
            part(canvas, &disc, MOON[1]);
            canvas.rect(Rect::new(-3.0, -5.0, 3.0, 1.0), MOON[0]);
            canvas.rect(Rect::new(-5.0, -2.0, 1.0, 2.0), MOON[0]);
            for (x, y, side) in [(-2.0, -3.0, 2.0), (1.0, 0.0, 3.0), (-3.0, 2.0, 2.0)] {
                canvas.rect(Rect::new(x, y, side, side - 1.0), MOON[2]);
            }
        }
        What::Cheese => {
            let wedge = [
                Rect::new(4.0, -5.0, 2.0, 1.0),
                Rect::new(1.0, -4.0, 5.0, 1.0),
                Rect::new(-1.0, -3.0, 7.0, 1.0),
                Rect::new(-4.0, -2.0, 10.0, 1.0),
                Rect::new(-6.0, -1.0, 12.0, 6.0),
            ];
            part(canvas, &wedge, CHEESE[1]);
            canvas.rect(Rect::new(-6.0, -1.0, 12.0, 1.0), CHEESE[0]);
            for (x, y, side) in [(-4.0, 2.0, 2.0), (1.0, 1.0, 3.0), (2.0, -3.0, 2.0)] {
                canvas.rect(Rect::new(x, y, side, side), CHEESE[2]);
            }
        }
        What::Sock => sock(canvas, Side::Left),
        What::Song => {
            let ink = tone(SCALE[2]);
            let pair = [
                Rect::new(-5.0, 2.0, 4.0, 3.0),
                Rect::new(1.0, 1.0, 4.0, 3.0),
                Rect::new(-2.0, -5.0, 1.0, 8.0),
                Rect::new(4.0, -6.0, 1.0, 8.0),
                Rect::new(-2.0, -6.0, 7.0, 2.0),
            ];
            part(canvas, &pair, ink);
            canvas.rect(Rect::new(-2.0, -6.0, 7.0, 1.0), ink.lerp(Rgba::WHITE, 0.5));
        }
        What::Milk => night::mug(canvas),
        What::Star => {
            let rays = [
                Rect::new(-1.0, -5.0, 2.0, 10.0),
                Rect::new(-5.0, -1.0, 10.0, 2.0),
                Rect::new(-3.0, -3.0, 6.0, 6.0),
            ];
            part(canvas, &rays, GOLD);
            canvas.rect(Rect::new(-2.0, -2.0, 2.0, 2.0), Rgba::WHITE);
        }
    }
}

/// Облачко мыслей, а в нём — чего не хватает. Пузырьки идут от того, кто думает: он слева.
pub(super) fn thought(canvas: &mut Canvas, what: What) {
    for (x, y, side) in [(-15.0, 12.0, 2.0), (-13.0, 8.0, 3.0)] {
        part(canvas, &[Rect::new(x, y, side, side)], CREAM);
    }
    let cloud = [
        Rect::new(-10.0, -8.0, 20.0, 16.0),
        Rect::new(-12.0, -5.0, 24.0, 10.0),
        Rect::new(-7.0, -9.0, 8.0, 18.0),
        Rect::new(3.0, -9.0, 5.0, 18.0),
    ];
    part(canvas, &cloud, CREAM);
    lost(canvas, what);
}

pub(super) fn letter(canvas: &mut Canvas) {
    let sheet = Rect::new(-6.0, -4.0, 12.0, 8.0);
    part(canvas, &[sheet], PAPER[0]);
    for i in 0..5u8 {
        let i = f32::from(i);
        dot(canvas, -6.0 + i, -4.0 + i, PAPER[1]);
        dot(canvas, 5.0 - i, -4.0 + i, PAPER[1]);
    }
    canvas.rect(Rect::new(-1.0, 0.0, 2.0, 2.0), PAPER[2]);
}

/// Звезда с лицом: зажмурилась — и чихнула.
pub(super) fn spark(canvas: &mut Canvas, time: f64) {
    let rays = [
        Rect::new(-2.0, -8.0, 4.0, 16.0),
        Rect::new(-8.0, -2.0, 16.0, 4.0),
        Rect::new(-5.0, -5.0, 10.0, 10.0),
    ];
    part(canvas, &rays, GOLD);
    let is_shut = time * 0.7 % 1.0 < 0.45;
    for x in [-3.0, 1.0] {
        if is_shut {
            canvas.rect(Rect::new(x, -1.0, 2.0, 1.0), OUTLINE);
        } else {
            canvas.rect(Rect::new(x, -2.0, 1.0, 2.0), OUTLINE);
        }
    }
    let mouth = if is_shut {
        Rect::new(-1.0, 1.0, 2.0, 2.0)
    } else {
        Rect::new(-1.0, 2.0, 2.0, 1.0)
    };
    canvas.rect(mouth, OUTLINE);
    canvas.rect(Rect::new(-5.0, 0.0, 2.0, 1.0), PINK);
    canvas.rect(Rect::new(3.0, 0.0, 2.0, 1.0), PINK);
    canvas.aside(Vec2::new(7.0, -6.0), |canvas| star(canvas, Rgba::WHITE));
}
