//! Рисунок доски: большая в окне и маленькая на ножках у антенны. Снимки, булавки и нитка у них общие, только на
//! маленькой снимок — цветной квадратик.

use super::SHOTS;
use crate::{
    canvas::{Canvas, Rect},
    cat::OUTLINE,
    catalog::Rgba,
    echo::{song::SCALE, tone},
    globe::FUR,
    math::{cos, round, sin, sqrt, Vec2},
    seven::LANDS,
    terrain::Biome,
};
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Свет, середина и тень.
const CORK: [Rgba; 3] = [c(0xD2A878), c(0xBC8F60), c(0x9C7248)];
const WOOD: [Rgba; 3] = [c(0xA87A4E), c(0x7E5636), c(0x553824)];
const PAPER: [Rgba; 2] = [c(0xFFF8EA), c(0xDCCBAC)];
const THREAD: [Rgba; 3] = [c(0xFF8A76), c(0xE0483C), c(0x7A2430)];
const INK: Rgba = c(0x7E5236);
const PINK: Rgba = c(0xFFAEC9);
const GOLD: Rgba = c(0xFFD977);
const CREAM: Rgba = c(0xFFF4EA);
const NIGHT: Rgba = c(0x1C1430);
/// Каким цветом снимок этого края виден издали.
const TINTS: [Rgba; SHOTS] = [
    c(0xA9D8F7),
    c(0xB98AE0),
    c(0xF0B268),
    c(0x8FA8D6),
    c(0xE0563C),
    c(0x3E8A62),
    c(0xE8CF98),
];

/// Где на доске булавки, вправо и вниз от середины, по порядку писем: щека, ухо, макушка, второе ухо, щека, подбородок.
pub const PINS: [(i8, i8); SHOTS] = [
    (-8, 4),
    (-8, -9),
    (-3, -5),
    (3, -5),
    (8, -9),
    (8, 4),
    (0, 9),
];

/// Большая доска вместе с рамой.
pub const BOARD: (f32, f32) = (344.0, 300.0);
const FRAME: f32 = 6.0;
const MIDDLE: (f64, f64) = (172.0, 149.0);
const SPREAD: (f64, f64) = (13.4, 11.0);
/// Снимок висит на булавке, а картинка на нём — с белыми полями.
const PHOTO: (f32, f32) = (62.0, 46.0);
/// Где на снимке булавка: в таком углу, чтобы нитка картинку не закрывала.
const HOLDS: [(f32, f32); SHOTS] = [
    (57.0, 5.0),
    (57.0, 41.0),
    (31.0, 4.0),
    (31.0, 4.0),
    (5.0, 41.0),
    (5.0, 5.0),
    (31.0, 4.0),
];
const SHOT: (f32, f32) = (56.0, 34.0);
const EDGE: f32 = 3.0;

/// Маленькая доска: половина ширины, высота пробки, ножки и во сколько раз картинка шире.
const HALF: f32 = 17.0;
const HIGH: f32 = 30.0;
const LEGS: f32 = 8.0;
const WIDER: f64 = 1.5;
/// Снимок прилетает за столько секунд, а потом за столько же к нему тянут нитку.
const LANDS_IN: f64 = 0.35;
const PULLS: f64 = 0.7;
/// Верх маленькой доски вместе с контуром над землёй: выше неё встают облачка.
pub const EASEL_TOP: f64 = (LEGS + HIGH + 1.0) as f64;
/// Клубок спрыгивает с доски и катится, столько точек в секунду, и столько секунд его видно.
const FALLS: f64 = 0.5;
const SPEED: f64 = 34.0;
const ROLLS_FOR: f64 = 3.4;

/// Где клубок.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Yarn {
    /// На конце нитки.
    Hangs,
    /// Укатывается, и столько секунд уже.
    Rolls(f64),
    Gone,
}

/// Цвет булавки — голос того, кто написал письмо: тот же, что на перекличке.
fn head(land: usize) -> Rgba {
    let home = Biome::ALL[land + 1];
    let seat = LANDS.iter().position(|&at| at == home);
    tone(SCALE[seat.unwrap_or_default()])
}

/// Контур в точку вокруг всех прямоугольников, потом заливка: выходит один силуэт.
fn part(canvas: &mut Canvas, rects: &[Rect], color: Rgba) {
    for rect in rects {
        canvas.rect(rect.grow(1.0), OUTLINE);
    }
    for &rect in rects {
        canvas.rect(rect, color);
    }
}

fn dot(canvas: &mut Canvas, x: f32, y: f32, color: Rgba) {
    canvas.rect(Rect::new(x, y, 1.0, 1.0), color);
}

/// Нитка между булавками, которые уже висят: от письма к следующему, а собрались все — и от последнего к первому.
/// `pulled` — сколько прошла нитка к снимку `last`.
fn thread(
    canvas: &mut Canvas,
    pins: &[u8],
    place: impl Fn(usize) -> Vec2,
    (last, pulled): (Option<usize>, f64),
    draw: impl Fn(&mut Canvas, Vec2, Vec2),
) {
    let hangs = |land: usize| pins.contains(&(land as u8));
    for from in 0..SHOTS {
        let to = (from + 1) % SHOTS;
        let is_closing = to == 0;
        if !hangs(from) || !hangs(to) || is_closing && pins.len() < SHOTS {
            continue;
        }
        let (mut a, mut b) = (place(from), place(to));
        if pulled < 1.0 {
            if last == Some(to) {
                b = a.lerp(b, pulled);
            } else if last == Some(from) {
                a = b.lerp(a, pulled);
            }
        }
        draw(canvas, a, b);
    }
}

// ---------------------------------------------------------------------- БОЛЬШАЯ ДОСКА

/// Доска в окне. Начало координат — её левый верхний угол.
#[derive(Clone, Copy, Debug)]
pub struct Corkboard<'a> {
    /// Чьи снимки висят, по порядку.
    pub pins: &'a [u8],
    pub is_solved: bool,
    pub yarn: Yarn,
    /// Какой снимок выбрали.
    pub chosen: usize,
    /// Часы рисунка.
    pub time: f64,
    /// «Меньше глитча»: ничего не качается.
    pub calm: bool,
}

impl Corkboard<'_> {
    /// Где на доске булавка этого письма.
    fn pin(land: usize) -> Vec2 {
        let (x, y) = PINS[land];
        Vec2::new(
            MIDDLE.0 + f64::from(x) * SPREAD.0,
            MIDDLE.1 + f64::from(y) * SPREAD.1,
        )
        .rounded()
    }

    /// Место снимка: висит он там или ещё нет.
    pub fn photo(land: usize) -> Rect {
        let (Vec2 { x, y }, (right, down)) = (Self::pin(land), HOLDS[land]);
        Rect::new(x - right, y - down, PHOTO.0, PHOTO.1)
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        cork(canvas);
        if self.is_solved {
            self.face(canvas);
        } else {
            question(canvas);
        }
        for land in 0..SHOTS {
            let paper = Self::photo(land);
            if self.pins.contains(&(land as u8)) {
                canvas.rect(paper.moved(Vec2::new(2.0, 3.0)), c(0x3A2418).alpha(0.35));
                canvas.rect(paper, PAPER[0]);
                canvas.rect(
                    Rect::new(paper.x, paper.bottom() - 1.0, paper.w, 1.0),
                    PAPER[1],
                );
                canvas.rect(
                    Rect::new(paper.right() - 1.0, paper.y, 1.0, paper.h),
                    PAPER[1],
                );
                let corner = Vec2 {
                    x: paper.x + EDGE,
                    y: paper.y + EDGE,
                };
                canvas.aside(corner, |canvas| self.shot(canvas, land));
                // Подпись карандашом: разобрать её нельзя, а видно, что она есть.
                for (x, wide) in [(6.0, 9.0), (17.0, 5.0), (24.0, 13.0)] {
                    let x = paper.x + x + (land % 3) as f32 * 3.0;
                    canvas.rect(Rect::new(x, paper.bottom() - 5.0, wide, 1.0), PAPER[1]);
                }
            } else {
                missing(canvas, paper);
            }
            if land == self.chosen {
                canvas.frame(paper.grow(2.0), 2.0, GOLD);
            }
        }
        let strand = |canvas: &mut Canvas, a: Vec2, b: Vec2| {
            canvas.stroke(
                a.offset(1.0, 2.0),
                b.offset(1.0, 2.0),
                2.0,
                THREAD[2].alpha(0.55),
            );
            canvas.stroke(a, b, 2.0, THREAD[1]);
        };
        thread(canvas, self.pins, Self::pin, (None, 1.0), strand);
        for &land in self.pins {
            let at = Self::pin(usize::from(land));
            canvas.aside(at, |canvas| {
                part(
                    canvas,
                    &[Rect::new(-2.0, -2.0, 4.0, 4.0)],
                    head(land.into()),
                );
                dot(canvas, -1.0, -1.0, Rgba::WHITE);
            });
        }
        if self.yarn == Yarn::Hangs {
            let end = self.pins.last().map(|&land| Self::photo(land.into()));
            // Висит у последнего снимка, а пока их нет, лежит на раме.
            let at = end.map_or(Vec2::new(316.0, 284.0), |photo| Vec2 {
                x: photo.right() - 4.0,
                y: photo.bottom() - 1.0,
            });
            canvas.aside(at, |canvas| ball(canvas, 7.0, 0.6));
        }
    }

    /// Нитку узнали: спящие глаза, нос и усы проступают на пробке.
    fn face(&self, canvas: &mut Canvas) {
        let breath = if self.calm {
            0.0
        } else {
            1.5 * sin(self.time * 1.6)
        };
        let ink = CREAM;
        canvas.aside(Vec2::new(MIDDLE.0, 167.0), |canvas| {
            for side in [-1.0, 1.0] {
                let eye = Vec2::new(side * 50.0, -10.0);
                canvas.arc(eye, 16.0, (0.15 * PI, 0.85 * PI), 14, 3.0, ink);
                for lash in [-1.0, 0.0, 1.0] {
                    let from = eye.offset(lash * 10.0, 13.0 - lash.abs() * 3.0);
                    canvas.stroke(from, from.offset(lash * 3.0, 5.0), 2.0, ink);
                }
                for row in [-1.0, 0.0, 1.0] {
                    let from = Vec2::new(side * 30.0, 28.0 + row * 7.0);
                    let to = from.offset(side * 50.0, row * 6.0 - 3.0 + breath);
                    canvas.stroke(from, to, 2.0, ink.alpha(0.8));
                }
            }
            canvas.triangle(
                [
                    Vec2::new(-8.0, 14.0),
                    Vec2::new(8.0, 14.0),
                    Vec2::new(0.0, 22.0),
                ],
                PINK,
            );
            for side in [-1.0, 1.0] {
                let cheek = Vec2::new(side * 8.0, 23.0);
                canvas.arc(cheek, 8.0, (0.05 * PI, 0.95 * PI), 10, 2.0, ink);
            }
        });
    }

    /// Картинка снимка, 56 × 34.
    fn shot(&self, canvas: &mut Canvas, land: usize) {
        let time = if self.calm { 0.4 } else { self.time };
        match land {
            0 => lighthouse(canvas, time),
            1 => tea(canvas),
            2 => door(canvas),
            3 => mountain(canvas, time),
            4 => core(canvas, time),
            5 => dream(canvas, time),
            _ => fur(canvas, time),
        }
    }
}

/// Пробка в деревянной раме.
fn cork(canvas: &mut Canvas) {
    let (wide, tall) = BOARD;
    let board = Rect::new(0.0, 0.0, wide, tall);
    canvas.rect(board, OUTLINE);
    canvas.rect(board.grow(-1.0), WOOD[1]);
    canvas.rect(Rect::new(1.0, 1.0, wide - 2.0, 1.0), WOOD[0]);
    canvas.rect(Rect::new(1.0, 1.0, 1.0, tall - 2.0), WOOD[0]);
    canvas.rect(Rect::new(1.0, tall - 2.0, wide - 2.0, 1.0), WOOD[2]);
    canvas.rect(Rect::new(wide - 2.0, 1.0, 1.0, tall - 2.0), WOOD[2]);
    let inside = board.grow(-FRAME);
    canvas.rect(inside.grow(1.0), WOOD[2]);
    canvas.rect(inside, CORK[1]);
    // Крошки пробки: светлые и тёмные, всегда на одних местах.
    let (across, down) = (inside.w as u32 - 3, inside.h as u32 - 2);
    let mut seed = 7_u32;
    for i in 0..420 {
        seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
        let (x, y) = ((seed >> 8) % across, (seed >> 16) % down);
        let crumb = Rect::new(
            inside.x + x as f32,
            inside.y + y as f32,
            if i % 3 == 0 { 3.0 } else { 2.0 },
            1.0,
        );
        canvas.rect(crumb, CORK[if i % 2 == 0 { 0 } else { 2 }]);
    }
}

/// Кого ищут: отпечаток лапы, а под ним — знак вопроса.
fn question(canvas: &mut Canvas) {
    canvas.aside(Vec2::new(MIDDLE.0, 184.0), |canvas| {
        for (x, y, half) in [(-20, -8, 6), (-8, -19, 6), (8, -19, 6), (20, -8, 6)] {
            canvas.disk(Vec2::new(x.into(), y.into()), half.into(), INK);
        }
        canvas.disk(Vec2::new(0.0, 6.0), 12.0, INK);
        canvas.rect(Rect::new(-14.0, 6.0, 28.0, 9.0), INK);
        canvas.disk(Vec2::new(-8.0, 13.0), 6.0, INK);
        canvas.disk(Vec2::new(8.0, 13.0), 6.0, INK);
        let sign: [(f32, f32, f32, f32); 6] = [
            (-4.0, -1.0, 8.0, 2.0),
            (-5.0, 0.0, 2.0, 3.0),
            (3.0, 0.0, 2.0, 4.0),
            (0.0, 4.0, 4.0, 2.0),
            (-1.0, 5.0, 2.0, 4.0),
            (-1.0, 11.0, 2.0, 2.0),
        ];
        for (x, y, wide, tall) in sign {
            canvas.rect(Rect::new(x, y, wide, tall), CORK[0]);
        }
    });
}

/// Снимка ещё нет: пунктир на его месте.
fn missing(canvas: &mut Canvas, paper: Rect) {
    let mut x = paper.x;
    while x < paper.right() - 1.0 {
        for y in [paper.y, paper.bottom() - 1.0] {
            canvas.rect(Rect::new(x, y, 4.0, 1.0), WOOD[2].alpha(0.75));
        }
        x += 8.0;
    }
    let mut y = paper.y;
    while y < paper.bottom() - 1.0 {
        for x in [paper.x, paper.right() - 1.0] {
            canvas.rect(Rect::new(x, y, 1.0, 4.0), WOOD[2].alpha(0.75));
        }
        y += 8.0;
    }
}

/// Клубок такого радиуса.
fn ball(canvas: &mut Canvas, radius: f64, spin: f64) {
    let half = radius as i32;
    let row = |y: i32| {
        let height = f64::from(y) + 0.5;
        let wide = round(sqrt((radius * radius - height * height).max(0.0))) as f32;
        Rect::new(-wide, y as f32, wide * 2.0, 1.0)
    };
    for y in -half..half {
        canvas.rect(row(y).grow(1.0), OUTLINE);
    }
    for y in -half..half {
        canvas.rect(row(y), THREAD[1]);
    }
    // Нитки: две дуги крутятся вместе с клубком. На маленьком хватит блика и тени.
    let threads = if radius > 3.0 { -4..=4 } else { 0..=0 };
    for (turn, tint) in [(0.0, THREAD[2]), (0.5, THREAD[0])] {
        for i in threads.clone() {
            let along = f64::from(i) * 0.24;
            let angle = spin + turn * PI + along;
            let reach = radius * (0.66 - 0.22 * cos(along * 2.2));
            let (x, y) = (round(reach * cos(angle)), round(reach * sin(angle)));
            dot(canvas, x as f32, y as f32, tint);
        }
    }
}

// ---------------------------------------------------------------------- СНИМКИ

/// Небо или стена полосами сверху вниз.
fn bands<const N: usize>(canvas: &mut Canvas, bands: [(f32, u32); N]) {
    let mut y = 0.0;
    for (tall, color) in bands {
        canvas.rect(Rect::new(0.0, y, SHOT.0, tall), c(color));
        y += tall;
    }
}

/// Котик в полный рост, лапки — в начале координат.
fn kitty(canvas: &mut Canvas, (x, y): (f32, f32), coat: Rgba, eyes: Rgba, facing: f32) {
    canvas.aside(Vec2 { x, y }, |canvas| {
        let tail = Rect::new(if facing > 0.0 { -7.0 } else { 5.0 }, -7.0, 2.0, 5.0);
        let head = facing;
        let shape = [
            tail,
            Rect::new(-4.0, -7.0, 8.0, 7.0),
            Rect::new(-5.0 + head, -14.0, 10.0, 8.0),
            Rect::new(-5.0 + head, -17.0, 3.0, 3.0),
            Rect::new(2.0 + head, -17.0, 3.0, 3.0),
        ];
        part(canvas, &shape, coat);
        for x in [-3.0, 1.0] {
            canvas.rect(Rect::new(x + head * 2.0, -11.0, 2.0, 2.0), eyes);
        }
    });
}

/// Круг по строкам, без сглаживания.
fn round_of(canvas: &mut Canvas, middle: (f32, f32), radius: f64, color: Rgba) {
    let half = radius as i32;
    for row in -half..=half {
        let height = f64::from(row);
        let wide = round(sqrt((radius * radius - height * height).max(0.0))) as f32;
        canvas.rect(
            Rect::new(
                middle.0 - wide,
                middle.1 + row as f32,
                wide * 2.0 + 1.0,
                1.0,
            ),
            color,
        );
    }
}

/// Дужки стука от точки вверх. Они расходятся и тают.
fn knocks(canvas: &mut Canvas, at: (f64, f64), time: f64, color: Rgba) {
    for i in 0..3 {
        let share = (time * 0.5 + f64::from(i) / 3.0) % 1.0;
        let radius = 3.0 + 10.0 * share;
        let color = color.alpha(1.0 - share);
        for step in -3..=3 {
            let angle = -0.5 * PI + f64::from(step) * 0.26;
            let (x, y) = (at.0 + radius * cos(angle), at.1 + radius * sin(angle));
            dot(canvas, round(x) as f32, round(y) as f32, color);
        }
    }
}

/// Снег: маяк светит, а стучат из-под сугроба.
fn lighthouse(canvas: &mut Canvas, time: f64) {
    bands(canvas, [(9.0, 0x1B2A52), (9.0, 0x2C4474), (16.0, 0x4C6A9E)]);
    for (x, y) in [(5, 4), (27, 3), (36, 9), (47, 5), (52, 13), (30, 15)] {
        dot(canvas, x as f32, y as f32, CREAM.alpha(0.8));
    }
    let beam = [
        Vec2::new(18.0, 6.0),
        Vec2::new(56.0, 1.0),
        Vec2::new(56.0, 15.0),
    ];
    canvas.triangle(beam, GOLD.alpha(0.35));
    let tower = [
        Rect::new(10.0, 10.0, 8.0, 17.0),
        Rect::new(11.0, 3.0, 6.0, 7.0),
    ];
    part(canvas, &tower, CREAM);
    canvas.rect(Rect::new(10.0, 13.0, 8.0, 4.0), c(0xD9483B));
    canvas.rect(Rect::new(10.0, 21.0, 8.0, 4.0), c(0xD9483B));
    canvas.rect(Rect::new(12.0, 4.0, 4.0, 4.0), GOLD);
    part(canvas, &[Rect::new(11.0, 1.0, 6.0, 2.0)], c(0xA8322A));
    canvas.rect(Rect::new(0.0, 25.0, SHOT.0, 9.0), c(0xCFE2F7));
    canvas.rect(Rect::new(0.0, 25.0, SHOT.0, 1.0), Rgba::WHITE);
    canvas.rect(Rect::new(26.0, 23.0, 24.0, 3.0), c(0xE9F3FF));
    canvas.rect(Rect::new(29.0, 22.0, 18.0, 1.0), Rgba::WHITE);
    knocks(canvas, (38.0, 33.0), time, c(0x2F8FD0));
}

/// Грибной лес: котик пьёт чай, и тень напротив — тоже.
fn tea(canvas: &mut Canvas) {
    bands(
        canvas,
        [(10.0, 0x35265A), (10.0, 0x4A3674), (14.0, 0x64498F)],
    );
    part(canvas, &[Rect::new(45.0, 13.0, 4.0, 15.0)], CREAM);
    let cap = [
        Rect::new(38.0, 8.0, 18.0, 5.0),
        Rect::new(41.0, 5.0, 12.0, 3.0),
    ];
    part(canvas, &cap, c(0xE0588C));
    for (x, y) in [(41, 9), (47, 6), (51, 10)] {
        canvas.rect(Rect::new(x as f32, y as f32, 2.0, 2.0), CREAM);
    }
    part(canvas, &[Rect::new(3.0, 19.0, 3.0, 9.0)], CREAM);
    part(canvas, &[Rect::new(0.0, 15.0, 9.0, 4.0)], c(0xF0924E));
    canvas.rect(Rect::new(0.0, 28.0, SHOT.0, 6.0), c(0x4F8A5C));
    canvas.rect(Rect::new(0.0, 28.0, SHOT.0, 1.0), c(0x7CC07A));
    kitty(canvas, (18.0, 30.0), c(0xF2C08A), OUTLINE, 1.0);
    kitty(canvas, (37.0, 30.0), NIGHT, c(0xC79BFF), -1.0);
    for x in [24.0, 28.0] {
        part(canvas, &[Rect::new(x, 22.0, 3.0, 3.0)], CREAM);
        dot(canvas, x + 1.0, 19.0, CREAM.alpha(0.6));
        dot(canvas, x + 2.0, 17.0, CREAM.alpha(0.4));
    }
}

/// Город котиков: на табличке над дверью написать нечего.
fn door(canvas: &mut Canvas) {
    bands(canvas, [(8.0, 0xF2A25E), (9.0, 0xF7BE78), (17.0, 0xFBD79A)]);
    for (x, high) in [(0.0, 17.0), (47.0, 20.0)] {
        part(canvas, &[Rect::new(x, 32.0 - high, 9.0, high)], c(0xC98A66));
        canvas.rect(Rect::new(x + 3.0, 36.0 - high, 3.0, 4.0), c(0xFFE58A));
    }
    part(canvas, &[Rect::new(11.0, 11.0, 34.0, 21.0)], c(0xE8B083));
    let roof = [
        Rect::new(8.0, 8.0, 40.0, 3.0),
        Rect::new(11.0, 5.0, 34.0, 3.0),
        Rect::new(15.0, 3.0, 26.0, 2.0),
    ];
    part(canvas, &roof, c(0x9A3F4C));
    for x in [14.0, 37.0] {
        part(canvas, &[Rect::new(x, 18.0, 5.0, 6.0)], c(0xFFE58A));
        canvas.rect(Rect::new(x + 2.0, 18.0, 1.0, 6.0), c(0xC98A66));
    }
    part(canvas, &[Rect::new(24.0, 20.0, 8.0, 12.0)], c(0x70462F));
    dot(canvas, 30.0, 26.0, GOLD);
    part(canvas, &[Rect::new(21.0, 12.0, 14.0, 6.0)], CREAM);
    // Знак вопроса вместо имени.
    for (x, y) in [(27, 13), (28, 13), (29, 14), (28, 15), (28, 17)] {
        dot(canvas, x as f32, y as f32, c(0xD9483B));
    }
    canvas.rect(Rect::new(0.0, 32.0, SHOT.0, 2.0), c(0xA7765A));
}

/// Горы: вершина поднимается и опускается, и видно, где она была.
fn mountain(canvas: &mut Canvas, time: f64) {
    bands(
        canvas,
        [(10.0, 0x7DB2EE), (10.0, 0xA6CEF8), (14.0, 0xD3EAFF)],
    );
    let breath = round(1.5 + 1.5 * sin(time * 1.6));
    let peak = |canvas: &mut Canvas, middle: f32, top: i32, slope: f64, color: [u32; 2]| {
        for row in top..29 {
            let half = round(f64::from(row - top + 1) * slope) as f32;
            let left = Rect::new((middle - half).max(0.0), row as f32, half, 1.0);
            let right = Rect::new(middle, row as f32, half.min(SHOT.0 - middle), 1.0);
            let is_snow = row - top < 7;
            let light = if is_snow { Rgba::WHITE } else { c(color[0]) };
            let dark = if is_snow { c(0xC5D6EE) } else { c(color[1]) };
            canvas.rect(left, light);
            canvas.rect(right, dark);
        }
    };
    peak(canvas, 45.0, 13, 0.9, [0x93A2C8, 0x7685AE]);
    let top = 7 - breath;
    // Пунктиром — где вершина была на вдохе.
    for i in (0..20).step_by(3) {
        let (x, y) = (f64::from(i) * 0.95, f64::from(i));
        for side in [-1.0, 1.0] {
            dot(
                canvas,
                round(21.0 + side * (x + 2.0)) as f32,
                y as f32 + 1.0,
                Rgba::WHITE,
            );
        }
    }
    peak(canvas, 21.0, top, 0.85, [0x7C89B2, 0x5E6A94]);
    for (x, y, wide) in [(0.0, 28.0, 18.0), (12.0, 30.0, 26.0), (32.0, 27.0, 24.0)] {
        canvas.rect(Rect::new(x, y, wide, 34.0 - y), Rgba::WHITE.alpha(0.9));
    }
}

/// Адский край: котик приложил ухо к Ядру, а внутри кто-то есть.
fn core(canvas: &mut Canvas, time: f64) {
    bands(
        canvas,
        [(9.0, 0x2A0F22), (10.0, 0x4A162A), (15.0, 0x74222F)],
    );
    canvas.rect(Rect::new(0.0, 30.0, SHOT.0, 4.0), c(0xFF7A3C));
    canvas.rect(Rect::new(0.0, 30.0, SHOT.0, 1.0), c(0xFFC860));
    let glow = 0.5 + 0.5 * sin(time * 2.4);
    round_of(canvas, (36.0, 16.0), 13.0, GOLD.alpha(0.18 + 0.12 * glow));
    round_of(canvas, (36.0, 16.0), 11.0, OUTLINE);
    round_of(canvas, (36.0, 16.0), 10.0, c(0xFFB454));
    round_of(canvas, (36.0, 16.0), 8.0, c(0xFFE29A));
    // Тот, кто внутри, спит клубочком.
    let shade = c(0xC4682E);
    round_of(canvas, (36.0, 18.0), 4.0, shade);
    for x in [32.0, 38.0] {
        canvas.rect(Rect::new(x, 12.0, 3.0, 4.0), shade);
    }
    for x in [34.0, 38.0] {
        canvas.rect(Rect::new(x - 1.0, 18.0, 2.0, 1.0), c(0xFFE29A));
    }
    kitty(canvas, (15.0, 30.0), c(0x9AA0B8), CREAM, 1.0);
}

/// Ёлочный лес: котёнок спит, и снится ему тень с рыбкой.
fn dream(canvas: &mut Canvas, time: f64) {
    bands(
        canvas,
        [(10.0, 0x10262F), (10.0, 0x163A40), (14.0, 0x1F4F4E)],
    );
    for (middle, top) in [(7, 5), (50, 8)] {
        for row in top..28 {
            let tier = (row - top) % 8;
            let half = (tier / 2 + (row - top) / 6 + 1).min(6);
            let from = (middle - half).max(0);
            let to = (middle + half + 1).min(56);
            canvas.rect(
                Rect::new(from as f32, row as f32, (to - from) as f32, 1.0),
                c(if tier < 2 { 0x4FA876 } else { 0x2E7A58 }),
            );
        }
    }
    canvas.rect(Rect::new(0.0, 28.0, SHOT.0, 6.0), c(0xDCE9F2));
    // Сон — облачком.
    let cloud = CREAM;
    for (x, y, wide, tall) in [
        (23.0, 3.0, 20.0, 12.0),
        (21.0, 5.0, 24.0, 8.0),
        (25.0, 2.0, 16.0, 14.0),
    ] {
        canvas.rect(Rect::new(x, y, wide, tall), cloud);
    }
    round_of(canvas, (24.0, 18.0), 1.0, cloud);
    dot(canvas, 22.0, 21.0, cloud);
    let hop = if sin(time * 3.0) > 0.3 { 1.0 } else { 0.0 };
    let shade = c(0x3A2B5E);
    for (x, y, wide, tall) in [
        (27.0, 8.0, 6.0, 4.0),
        (26.0, 5.0, 2.0, 2.0),
        (30.0, 5.0, 2.0, 2.0),
        (26.0, 6.0, 6.0, 3.0),
        (33.0, 6.0, 1.0, 3.0),
    ] {
        canvas.rect(Rect::new(x, y - hop, wide, tall), shade);
    }
    canvas.rect(Rect::new(37.0, 9.0, 4.0, 2.0), c(0xE0483C));
    canvas.rect(Rect::new(41.0, 8.0, 1.0, 4.0), c(0xE0483C));
    // Клубочек с ушками.
    let coat = c(0x9FE0D2);
    let body = [
        Rect::new(12.0, 23.0, 16.0, 7.0),
        Rect::new(14.0, 21.0, 12.0, 2.0),
        Rect::new(11.0, 19.0, 3.0, 3.0),
        Rect::new(17.0, 19.0, 3.0, 3.0),
    ];
    part(canvas, &body, coat);
    for x in [12.0, 17.0] {
        canvas.rect(Rect::new(x, 25.0, 3.0, 1.0), OUTLINE);
    }
    dot(canvas, 15.0, 27.0, PINK);
    canvas.rect(Rect::new(22.0, 28.0, 6.0, 1.0), c(0x6FB8AC));
}

/// Костяной край: под рёбрами мурозавра — тёплый полосатый бок.
fn fur(canvas: &mut Canvas, time: f64) {
    bands(canvas, [(8.0, 0xF4DCA8), (8.0, 0xEBCB8E), (18.0, 0xC79A5E)]);
    // Рёбра торчат из песка.
    for x in [5.0, 13.0, 41.0, 49.0] {
        let lean = if x < 28.0 { 1.0 } else { -1.0 };
        let bone = [
            Rect::new(x, 4.0, 2.0, 13.0),
            Rect::new(x + lean, 2.0, 2.0, 3.0),
        ];
        part(canvas, &bone, CREAM);
    }
    canvas.rect(Rect::new(0.0, 16.0, SHOT.0, 1.0), c(0xDDB276));
    // Яма, а на дне — мех. Он дышит.
    let breath = round(0.5 + 0.5 * sin(time * 1.6)) as f32;
    canvas.rect(Rect::new(9.0, 17.0, 38.0, 17.0), c(0x7A5534));
    canvas.rect(Rect::new(10.0, 16.0, 36.0, 18.0), c(0x8E6540));
    for row in 0..12 {
        let y = f64::from(row) + 0.5;
        let wide = round(18.0 * sqrt(1.0 - (y / 12.5) * (y / 12.5))) as f32;
        let line = Rect::new(28.0 - wide, 33.0 - row as f32 - breath, wide * 2.0, 1.0);
        canvas.rect(line, FUR[if row > 8 { 3 } else { 2 }]);
        if row % 4 < 2 {
            for x in [18.0, 27.0, 36.0] {
                if (x - 28.0_f32).abs() + 2.0 < wide {
                    canvas.rect(Rect::new(x, line.y, 4.0, 1.0), FUR[0]);
                }
            }
        }
    }
    canvas.rect(Rect::new(10.0, 33.0, 36.0, 1.0), FUR[2]);
    let up = (time * 0.6 % 1.0) as f32;
    let color = c(0xE0588C).alpha(f64::from(1.0 - up));
    for (x, y, wide) in [(26.0, 0.0, 2.0), (29.0, 0.0, 2.0), (26.0, 1.0, 5.0)] {
        canvas.rect(Rect::new(x, 11.0 - 6.0 * up + y, wide, 1.0), color);
    }
    canvas.rect(Rect::new(27.0, 13.0 - 6.0 * up, 3.0, 1.0), color);
    dot(canvas, 28.0, 14.0 - 6.0 * up, color);
}

// ---------------------------------------------------------------------- ДОСКА У АНТЕННЫ

/// Доска на ножках. Начало координат — земля под её серединой.
#[derive(Clone, Copy, Debug)]
pub struct Easel<'a> {
    pub pins: &'a [u8],
    pub is_solved: bool,
    pub yarn: Yarn,
    /// На сколько точек ниже середины земля под левой ножкой и под правой.
    pub legs: [f32; 2],
    /// Сколько секунд назад повесили последний снимок.
    pub age: f64,
    /// «Меньше глитча»: снимок просто висит.
    pub calm: bool,
}

impl Easel<'_> {
    fn pin(land: usize) -> Vec2 {
        let (x, y) = PINS[land];
        let middle = -f64::from(LEGS + HIGH * 0.5) - 1.0;
        Vec2::new(
            round(f64::from(x) * WIDER).into(),
            round(middle + f64::from(y)).into(),
        )
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        let (left, top) = (-HALF, -LEGS - HIGH);
        for (x, low) in [(-HALF + 4.0, self.legs[0]), (HALF - 6.0, self.legs[1])] {
            let leg = Rect::new(x, -LEGS, 2.0, LEGS + low);
            part(canvas, &[leg], WOOD[1]);
        }
        let board = Rect::new(left, top, HALF * 2.0, HIGH);
        part(canvas, &[board], WOOD[1]);
        canvas.rect(Rect { h: 1.0, ..board }, WOOD[0]);
        canvas.rect(Rect::new(left, board.bottom() - 1.0, board.w, 1.0), WOOD[2]);
        let inside = board.grow(-2.0);
        canvas.rect(inside, CORK[1]);
        for (x, y) in [
            (5, 4),
            (21, 7),
            (12, 17),
            (25, 21),
            (3, 22),
            (17, 12),
            (8, 10),
        ] {
            canvas.rect(
                Rect::new(inside.x + x as f32, inside.y + y as f32, 2.0, 1.0),
                CORK[if x % 2 == 0 { 0 } else { 2 }],
            );
        }
        let middle = Vec2::new(0.0, f64::from(top + HIGH * 0.5));
        if self.is_solved {
            canvas.aside(middle, |canvas| {
                for x in [-7.0, 3.0] {
                    canvas.rect(Rect::new(x + 1.0, 1.0, 3.0, 1.0), CREAM);
                    dot(canvas, x, 0.0, CREAM);
                    dot(canvas, x + 4.0, 0.0, CREAM);
                }
                canvas.rect(Rect::new(-1.0, 4.0, 2.0, 1.0), PINK);
            });
        } else {
            canvas.aside(middle, |canvas| {
                for (x, y) in [
                    (-1, -2),
                    (0, -3),
                    (1, -3),
                    (2, -2),
                    (2, -1),
                    (1, 0),
                    (0, 1),
                    (0, 3),
                ] {
                    dot(canvas, x as f32, y as f32 + 1.0, INK);
                }
            });
        }
        let last = self.pins.last().map(|&land| usize::from(land));
        let lands = if self.calm {
            1.0
        } else {
            (self.age / LANDS_IN).min(1.0)
        };
        let pulled = if self.calm {
            1.0
        } else {
            ((self.age - LANDS_IN) / PULLS).clamp(0.0, 1.0)
        };
        for &land in self.pins {
            let land = usize::from(land);
            let away = if last == Some(land) { 1.0 - lands } else { 0.0 };
            let at = Self::pin(land).offset(0.0, -round(12.0 * away) as f64);
            canvas.aside(at, |canvas| {
                canvas.rect(
                    Rect::new(-3.0, -1.0, 7.0, 6.0),
                    PAPER[0].alpha(1.0 - 0.6 * away),
                );
                canvas.rect(Rect::new(-2.0, 0.0, 5.0, 3.0), TINTS[land]);
            });
        }
        let strand = |canvas: &mut Canvas, a: Vec2, b: Vec2| {
            canvas.stroke(a.offset(0.5, 0.5), b.offset(0.5, 0.5), 1.0, THREAD[1]);
        };
        thread(canvas, self.pins, Self::pin, (last, pulled), strand);
        for &land in self.pins {
            let at = Self::pin(land.into());
            dot(canvas, at.x, at.y, head(land.into()));
        }
        self.yarn(canvas);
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
