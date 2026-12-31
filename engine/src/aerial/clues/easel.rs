//! Доска на ножках у антенны. На ней то же дело, что и в окне, только снимок — цветной квадратик, а друг со звезды —
//! огонёк на ночном листке.

use super::{
    art::{ball, c, dot, head, part, thread, CORK, CREAM, INK, NIGHT, PAPER, PINK, THREAD, TINTS},
    art::{Yarn, PINS, WOOD},
};
use crate::{
    afar::{tales::tale, Name, ROUND},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::tone,
    math::{round, Vec2},
};

/// Половина ширины, высота пробки, ножки и во сколько раз шире картинка писем.
const HALF: f32 = 17.0;
const HIGH: f32 = 30.0;
const LEGS: f32 = 8.0;
const WIDER: f64 = 1.5;
/// Во сколько раз больше картинка сказки: она бывает и шире, и выше.
const STARRY: (f64, f64) = (1.3, 1.05);
/// Снимок прилетает за столько секунд, а потом за столько же к нему тянут нитку.
const LANDS_IN: f64 = 0.35;
const PULLS: f64 = 0.7;
/// Верх доски вместе с контуром над землёй: выше неё встают облачка.
pub const EASEL_TOP: f64 = (LEGS + HIGH + 1.0) as f64;
/// Клубок спрыгивает с доски и катится, столько точек в секунду, и столько секунд его видно.
const FALLS: f64 = 0.5;
const SPEED: f64 = 34.0;
const ROLLS_FOR: f64 = 3.4;
const SKY: Rgba = c(0x2B3270);

/// Какое дело на доске.
#[derive(Clone, Copy, Debug)]
pub enum BoardCase<'a> {
    /// Кто стучит: чьи снимки висят, по порядку, и замкнулась ли нитка.
    Letters { pins: &'a [u8], is_solved: bool },
    /// Сказка этого хоровода и друзья, которые свою строчку уже рассказали.
    Stars { round: usize, friends: &'a [Name] },
}

/// Доска на ножках. Начало координат — земля под её серединой.
#[derive(Clone, Copy, Debug)]
pub struct Easel<'a> {
    pub case: BoardCase<'a>,
    pub yarn: Yarn,
    /// На сколько точек ниже середины земля под левой ножкой и под правой.
    pub legs: [f32; 2],
    /// Сколько секунд назад повесили последний снимок.
    pub age: f64,
    /// «Меньше глитча»: снимок просто висит.
    pub calm: bool,
}

fn pin(land: usize) -> Vec2 {
    let (x, y) = PINS[land];
    at_middle(f64::from(x) * WIDER, f64::from(y))
}

/// Точка доски, отсчитанная от середины пробки.
fn at_middle(right: f64, down: f64) -> Vec2 {
    let middle = -f64::from(LEGS + HIGH * 0.5) - 1.0;
    Vec2::new(round(right).into(), round(middle + down).into())
}

fn strand(canvas: &mut Canvas, a: Vec2, b: Vec2) {
    canvas.stroke(a.offset(0.5, 0.5), b.offset(0.5, 0.5), 1.0, THREAD[1]);
}

impl Easel<'_> {
    pub fn draw(&self, canvas: &mut Canvas) {
        for (x, low) in [(-HALF + 4.0, self.legs[0]), (HALF - 6.0, self.legs[1])] {
            let leg = Rect::new(x, -LEGS, 2.0, LEGS + low);
            part(canvas, &[leg], WOOD[1]);
        }
        let board = Rect::new(-HALF, -LEGS - HIGH, HALF * 2.0, HIGH);
        part(canvas, &[board], WOOD[1]);
        canvas.rect(Rect { h: 1.0, ..board }, WOOD[0]);
        canvas.rect(
            Rect::new(board.x, board.bottom() - 1.0, board.w, 1.0),
            WOOD[2],
        );
        let inside = board.grow(-2.0);
        canvas.rect(inside, CORK[1]);
        let crumbs = [
            (5, 4),
            (21, 7),
            (12, 17),
            (25, 21),
            (3, 22),
            (17, 12),
            (8, 10),
        ];
        for (x, y) in crumbs {
            canvas.rect(
                Rect::new(inside.x + x as f32, inside.y + y as f32, 2.0, 1.0),
                CORK[if x % 2 == 0 { 0 } else { 2 }],
            );
        }
        match self.case {
            BoardCase::Letters { pins, is_solved } => self.letters(canvas, pins, is_solved),
            BoardCase::Stars { round, friends } => stars(canvas, inside, round, friends),
        }
        self.yarn(canvas);
    }

    /// Снимки из писем и нитка между ними.
    fn letters(&self, canvas: &mut Canvas, pins: &[u8], is_solved: bool) {
        canvas.aside(at_middle(0.0, 1.0), |canvas| {
            if is_solved {
                for x in [-7.0, 3.0] {
                    canvas.rect(Rect::new(x + 1.0, 1.0, 3.0, 1.0), CREAM);
                    dot(canvas, x, 0.0, CREAM);
                    dot(canvas, x + 4.0, 0.0, CREAM);
                }
                canvas.rect(Rect::new(-1.0, 4.0, 2.0, 1.0), PINK);
            } else {
                question(canvas, INK);
            }
        });
        let last = pins.last().map(|&land| usize::from(land));
        let [lands, pulled] = if self.calm {
            [1.0, 1.0]
        } else {
            let share = |from: f64, takes: f64| ((self.age - from) / takes).clamp(0.0, 1.0);
            [share(0.0, LANDS_IN), share(LANDS_IN, PULLS)]
        };
        for &land in pins {
            let land = usize::from(land);
            let away = if last == Some(land) { 1.0 - lands } else { 0.0 };
            let at = pin(land).offset(0.0, -round(12.0 * away) as f64);
            canvas.aside(at, |canvas| {
                let paper = PAPER[0].alpha(1.0 - 0.6 * away);
                canvas.rect(Rect::new(-3.0, -1.0, 7.0, 6.0), paper);
                canvas.rect(Rect::new(-2.0, 0.0, 5.0, 3.0), TINTS[land]);
            });
        }
        thread(canvas, pins, pin, (last, pulled), strand);
        for &land in pins {
            let at = pin(land.into());
            dot(canvas, at.x, at.y, head(land.into()));
        }
    }

    /// Клубок лежит на раме, а потом катится по траве.
    fn yarn(&self, canvas: &mut Canvas) {
        let home = Vec2::new(11.0, -f64::from(LEGS) - 4.0);
        match self.yarn {
            Yarn::Hangs => canvas.aside(home, |canvas| ball(canvas, 2.0, 0.6)),
            Yarn::Rolls(time) if time < ROLLS_FOR => {
                let falls = (time / FALLS).min(1.0);
                let ground = f64::from(self.legs[1]) - 2.0;
                let y = home.y() + (ground - home.y()) * falls * falls;
                let away = (time - 0.5 * FALLS).max(0.0) * SPEED;
                let fades = ((ROLLS_FOR - time) * 2.0).min(1.0);
                let at = Vec2::new(home.x() + away, y).rounded();
                canvas.faded(fades, |canvas| {
                    canvas.aside(at, |canvas| ball(canvas, 2.0, away / 2.0));
                });
            }
            Yarn::Rolls(_) | Yarn::Gone => {}
        }
    }
}

/// «?» в семь точек высотой.
fn question(canvas: &mut Canvas, color: Rgba) {
    let dots = [
        (-1, -2),
        (0, -3),
        (1, -3),
        (2, -2),
        (2, -1),
        (1, 0),
        (0, 1),
        (0, 3),
    ];
    for (x, y) in dots {
        dot(canvas, x as f32, y as f32, color);
    }
}

/// Ночной листок: огоньки друзей, нитка между ними и пустые места тех, кого ещё не нашли.
fn stars(canvas: &mut Canvas, inside: Rect, round: usize, friends: &[Name]) {
    let sheet = inside.grow(-1.0);
    canvas.rect(sheet, NIGHT);
    canvas.rect(sheet.grow(-1.0), SKY);
    let place = |i: usize| {
        let (x, y) = tale(round).picture[i];
        at_middle(f64::from(x) * STARRY.0, f64::from(y) * STARRY.1)
    };
    for i in 1..friends.len() {
        strand(canvas, place(i - 1), place(i));
    }
    if friends.len() == ROUND {
        strand(canvas, place(ROUND - 1), place(0));
    }
    for i in 0..ROUND {
        let at = place(i);
        canvas.aside(at, |canvas| match friends.get(i) {
            Some(name) => {
                let color = tone(name.notes()[0]).lightened(0.25);
                canvas.rect(Rect::new(-1.0, 0.0, 3.0, 1.0), color);
                canvas.rect(Rect::new(0.0, -1.0, 1.0, 3.0), color);
                dot(canvas, 0.0, 0.0, Rgba::WHITE);
            }
            None => dot(canvas, 0.0, 0.0, CREAM.alpha(0.35)),
        });
    }
}
