//! Куклы: каждая — несколько прямоугольников с контуром, как и весь реквизит радистов. Рисуются вокруг своей середины,
//! палочку к ним приделывает балаганчик.

mod night;
mod own;
mod seed;

use super::{Puppet, Show, Side};
use crate::{
    afar::tales::tale,
    canvas::{Canvas, Rect},
    cat::OUTLINE,
    catalog::Rgba,
    echo::{song::SCALE, tone},
    globe::FUR,
    math::{cos, floor, round, sin, sqrt, Vec2},
};
use core::f64::consts::TAU;
pub(super) use seed::flower;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Свет, середина и тень пряжи, меха лапы и железа.
const YARN: [Rgba; 3] = [c(0xFF8A76), c(0xE0483C), c(0xA32B2E)];
const PAW: [Rgba; 2] = [c(0x8FD0C4), c(0x5FAAA4)];
const TOES: Rgba = c(0xFFAEC9);
const STEEL: [Rgba; 3] = [c(0xFFFFFF), c(0xC8CED8), c(0x8A92A2)];
const GOLD: Rgba = c(0xFFD977);
const CREAM: Rgba = c(0xFFF4EA);
const WAVE: Rgba = c(0xB8FFF0);
const WOOD: [Rgba; 2] = [c(0xC08A55), c(0x8E6236)];
const GRASS: [Rgba; 2] = [c(0x8CCB6A), c(0x4F8A4C)];
const SOCK: [Rgba; 3] = [c(0xFF6F91), c(0xFFF4EA), c(0xC2476B)];
const TIM: [Rgba; 2] = [c(0xC3B6E8), c(0xD9483B)];
const KIR: [Rgba; 2] = [c(0x5A5670), c(0x6FBF73)];
const PINK: Rgba = c(0xFFAEC9);
/// Радиус клубка.
const BALL: f64 = 7.0;

/// Контур в точку вокруг всех прямоугольников, потом заливка: выходит один силуэт.
pub(super) fn part(canvas: &mut Canvas, rects: &[Rect], color: Rgba) {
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

/// Что нужно кукле, кроме места: чья сказка, мех зрителя, часы, насколько она повернулась и сколько точек от неё до
/// правой кулисы.
#[derive(Clone, Copy)]
pub(super) struct Cue {
    pub show: Show,
    pub fur: Rgba,
    pub time: f64,
    pub spin: f64,
    pub room: f32,
}

impl Puppet {
    /// Низ куклы под её серединой: отсюда вниз идёт палочка. `None` — держится без палочки.
    pub(super) fn stick(self) -> Option<f32> {
        Some(match self {
            Self::Fish => 5.0,
            Self::Tim | Self::Kir | Self::You | Self::Kitten(_) => 5.0,
            Self::Sock(_) => 5.0,
            Self::Jug => 4.0,
            Self::Torch => 3.0,
            Self::Mouse => 3.0,
            Self::Star | Self::Glint | Self::Pebble => 2.0,
            Self::Letter => 4.0,
            Self::Spark => 6.0,
            Self::Hero | Self::Mate => 0.0,
            _ => return None,
        })
    }

    pub(super) fn draw(self, canvas: &mut Canvas, cue: Cue) {
        match self {
            Self::Ball => ball(canvas, cue.spin),
            Self::Paw => paw(canvas, cue.room),
            Self::Asleep => asleep(canvas),
            Self::Star => star(canvas, GOLD),
            Self::Thread(knots) => {
                let round = match cue.show {
                    Show::Stars(round) => round,
                    Show::Own(_) => 0,
                };
                thread(canvas, round, knots);
            }
            Self::Fish => fish(canvas),
            Self::Antenna => antenna(canvas, cue.time),
            Self::Glint => glint(canvas, cue.time),
            Self::Tim => cat(canvas, TIM, 1.0),
            Self::Kir => cat(canvas, KIR, -1.0),
            Self::Radio => radio(canvas, cue.time),
            Self::Waves => waves(canvas, cue.time),
            Self::Kitten(which) => kitten(canvas, tone(SCALE[which % SCALE.len()])),
            Self::Sock(side) => sock(canvas, side),
            Self::Hill => hill(canvas),
            Self::Murra => murra(canvas, cue.time),
            Self::Purr => purr(canvas, cue.time),
            Self::Snore => snore(canvas, cue.time),
            Self::Eye(glance) => seed::eye(canvas, glance, cue.time),
            Self::Pupil => seed::pupil(canvas),
            Self::Tower => seed::tower(canvas, cue.time),
            Self::Moon => seed::moon(canvas),
            Self::Tag(which) => seed::tag(canvas, which),
            Self::Telescope => seed::telescope(canvas, cue.time),
            Self::You => seed::you(canvas, cue.fur),
            Self::Choir(voices) => seed::choir(canvas, voices, cue.time),
            Self::Note(which) => seed::note(canvas, which, cue.time),
            Self::Tree => seed::tree(canvas, cue.time),
            Self::Jug => night::jug(canvas),
            Self::Trail(look) => night::trail(canvas, look, cue.time),
            Self::Prints => night::prints(canvas),
            Self::Pebble => night::pebble(canvas),
            Self::Mug => night::mug(canvas),
            Self::Drops => night::drops(canvas, cue.time),
            Self::Slice(what) => night::slice(canvas, what),
            Self::Sunny => night::sunny(canvas, cue.time),
            Self::Phases => night::phases(canvas, cue.time),
            Self::Cheese => night::cheese(canvas),
            Self::Mouse => night::mouse(canvas),
            Self::Torch => night::torch(canvas),
            Self::Letter => own::letter(canvas),
            Self::Spark => own::spark(canvas, cue.time),
            Self::Hero | Self::Mate | Self::Lost | Self::Thought => {
                // В сказках звёзд этих кукол нет.
                let Show::Own(tale) = cue.show else {
                    return;
                };
                match self {
                    Self::Hero => own::hero(canvas, tale.hero(), cue),
                    Self::Mate => own::mate(canvas, tale.friend(), cue),
                    Self::Lost => own::lost(canvas, tale.quest()),
                    _ => own::thought(canvas, tale.quest()),
                }
            }
        }
    }
}

/// Круг строка за строкой.
fn rows(radius: f64) -> impl Iterator<Item = Rect> {
    let half = radius as i32;
    (-half..half).map(move |row| {
        let y = f64::from(row) + 0.5;
        let wide = round(sqrt(radius * radius - y * y)) as f32;
        Rect::new(-wide, row as f32, wide * 2.0, 1.0)
    })
}

fn ball(canvas: &mut Canvas, spin: f64) {
    let rows: alloc::vec::Vec<Rect> = rows(BALL).collect();
    part(canvas, &rows, YARN[1]);
    // Блик сверху слева, тень снизу.
    canvas.rect(Rect::new(-4.0, -6.0, 4.0, 1.0), YARN[0]);
    canvas.rect(Rect::new(-5.0, -5.0, 2.0, 2.0), YARN[0]);
    canvas.rect(Rect::new(-4.0, 5.0, 8.0, 1.0), YARN[2]);
    // Нитки: две дуги крутятся вместе с клубком.
    for (turn, tint) in [(0.0, YARN[2]), (0.5, YARN[0])] {
        for i in -4..=4 {
            let along = f64::from(i) * 0.24;
            let angle = spin + turn * TAU * 0.5 + along;
            let radius = 4.6 - 1.6 * cos(along * 2.2);
            let (x, y) = (round(radius * cos(angle)), round(radius * sin(angle)));
            dot(canvas, x as f32, y as f32, tint);
        }
    }
}

/// Лапа приходит из-за правой кулисы: подушечки — к сцене.
fn paw(canvas: &mut Canvas, room: f32) {
    let long = room + 4.0;
    let arm = [
        Rect::new(-4.0, -5.0, long, 9.0),
        Rect::new(-7.0, -4.0, 4.0, 7.0),
    ];
    part(canvas, &arm, PAW[0]);
    canvas.rect(Rect::new(-4.0, 2.0, long, 2.0), PAW[1]);
    for x in [6.0, 12.0].into_iter().filter(|x| x + 2.0 < room) {
        canvas.rect(Rect::new(x, -5.0, 2.0, 4.0), PAW[1]);
    }
    for (x, y) in [(-6.0, -3.0), (-7.0, -1.0), (-6.0, 1.0)] {
        canvas.rect(Rect::new(x, y, 2.0, 1.0), TOES);
    }
    canvas.rect(Rect::new(-3.0, -2.0, 3.0, 3.0), TOES);
}

/// Два закрытых глаза: дужки с ресничками.
fn asleep(canvas: &mut Canvas) {
    for x in [-6.0, 1.0] {
        canvas.rect(Rect::new(x + 1.0, 1.0, 3.0, 1.0), CREAM);
        dot(canvas, x, 0.0, CREAM);
        dot(canvas, x + 4.0, 0.0, CREAM);
        for lash in [1.0, 3.0] {
            dot(canvas, x + lash, 2.0, CREAM.alpha(0.7));
        }
    }
}

fn star(canvas: &mut Canvas, color: Rgba) {
    canvas.rect(Rect::new(-1.0, -2.0, 1.0, 5.0), color);
    canvas.rect(Rect::new(-3.0, 0.0, 5.0, 1.0), color);
    dot(canvas, -1.0, 0.0, Rgba::WHITE);
}

/// Нитка идёт от узелка к узелку. Прошла по всем — картинка замкнулась.
fn thread(canvas: &mut Canvas, round: usize, knots: usize) {
    let points = tale(round)
        .picture
        .map(|(x, y)| Vec2::new(f64::from(x) + 0.5, f64::from(y) + 0.5));
    let knots = knots.min(points.len());
    let known = &points[..knots];
    for pair in known.windows(2) {
        canvas.stroke(pair[0], pair[1], 1.0, YARN[1]);
    }
    let is_whole = knots == points.len();
    if is_whole {
        canvas.stroke(known[knots - 1], known[0], 1.0, YARN[1]);
    }
    for (i, at) in points.into_iter().enumerate() {
        let color = if i < knots { GOLD } else { GOLD.alpha(0.35) };
        let at = Vec2::new(f64::from(floor(at.x())) + 1.0, floor(at.y()).into());
        canvas.aside(at, |canvas| {
            canvas.rect(Rect::new(-2.0, 0.0, 3.0, 1.0), color);
            canvas.rect(Rect::new(-1.0, -1.0, 1.0, 3.0), color);
        });
    }
}

/// Планки: где на хребте и на сколько торчат. Те же, что у антенны: потому её и приняли за рыбу.
const BONES: [(f32, f32); 6] = [
    (-9.0, 5.0),
    (-6.0, 5.0),
    (-3.0, 4.0),
    (0.0, 4.0),
    (3.0, 3.0),
    (6.0, 2.0),
];

fn bones(canvas: &mut Canvas) {
    let spine = Rect::new(-12.0, 0.0, 21.0, 1.0);
    let ribs = BONES.map(|(x, half)| Rect::new(x, -half, 1.0, half * 2.0 + 1.0));
    for rect in ribs.iter().chain([&spine]) {
        canvas.rect(rect.grow(1.0), OUTLINE);
    }
    for rect in ribs.iter().chain([&spine]) {
        canvas.rect(*rect, STEEL[1]);
    }
    canvas.rect(Rect { h: 1.0, ..spine }, STEEL[0]);
}

fn fish(canvas: &mut Canvas) {
    let tail = [
        Rect::new(9.0, -1.0, 2.0, 3.0),
        Rect::new(11.0, -4.0, 2.0, 3.0),
        Rect::new(11.0, 2.0, 2.0, 3.0),
    ];
    part(canvas, &tail, STEEL[1]);
    bones(canvas);
    let head = [
        Rect::new(-18.0, -3.0, 6.0, 7.0),
        Rect::new(-16.0, -4.0, 4.0, 9.0),
    ];
    part(canvas, &head, STEEL[1]);
    canvas.rect(Rect::new(-16.0, -4.0, 4.0, 1.0), STEEL[0]);
    canvas.rect(Rect::new(-16.0, -2.0, 2.0, 2.0), OUTLINE);
    dot(canvas, -16.0, -2.0, STEEL[0]);
    canvas.rect(Rect::new(-18.0, 2.0, 4.0, 1.0), OUTLINE);
}

/// Та же рыба без головы и хвоста, зато на мачте: и сразу понятно, что это антенна.
fn antenna(canvas: &mut Canvas, time: f64) {
    part(canvas, &[Rect::new(0.0, -18.0, 1.0, 18.0)], STEEL[2]);
    canvas.aside(Vec2::new(0.0, -18.0), bones);
    canvas.aside(Vec2::new(14.0, -18.0), |canvas| waves(canvas, time));
}

fn glint(canvas: &mut Canvas, time: f64) {
    let level = 0.5 + 0.5 * sin(time * 6.0);
    star(canvas, Rgba::WHITE.alpha(level));
}

/// Голова на палочке: ушки, мордочка, шарфик. `facing` — куда смотрит.
fn cat(canvas: &mut Canvas, [coat, scarf]: [Rgba; 2], facing: f32) {
    let head = [
        Rect::new(-5.0, -5.0, 10.0, 7.0),
        Rect::new(-5.0, -7.0, 3.0, 2.0),
        Rect::new(2.0, -7.0, 3.0, 2.0),
    ];
    part(canvas, &head, coat);
    canvas.rect(Rect::new(-4.0, 2.0, 8.0, 2.0), scarf);
    for x in [-3.0, 1.0] {
        let x = x + facing.max(0.0);
        canvas.rect(Rect::new(x, -3.0, 1.0, 2.0), CREAM);
        dot(canvas, x, -2.0, OUTLINE);
    }
    canvas.rect(Rect::new(-1.0 + facing.max(0.0), -1.0, 1.0, 1.0), PINK);
}

fn kitten(canvas: &mut Canvas, color: Rgba) {
    let coat = CREAM.lerp(color, 0.35);
    let head = [
        Rect::new(-5.0, -3.0, 9.0, 7.0),
        Rect::new(-5.0, -5.0, 3.0, 2.0),
        Rect::new(-5.0, -6.0, 1.0, 1.0),
        Rect::new(1.0, -5.0, 3.0, 2.0),
        Rect::new(3.0, -6.0, 1.0, 1.0),
    ];
    part(canvas, &head, coat);
    canvas.rect(Rect::new(-5.0, -3.0, 3.0, 2.0), color.lerp(CREAM, 0.2));
    for x in [-3.0, 1.0] {
        canvas.rect(Rect::new(x, -1.0, 1.0, 2.0), OUTLINE);
    }
    canvas.rect(Rect::new(-2.0, 1.0, 3.0, 2.0), CREAM);
    dot(canvas, -1.0, 1.0, PINK);
}

fn radio(canvas: &mut Canvas, time: f64) {
    let case = Rect::new(-5.0, -4.0, 10.0, 7.0);
    part(canvas, &[case], WOOD[0]);
    canvas.rect(Rect::new(-5.0, 2.0, 10.0, 1.0), WOOD[1]);
    canvas.rect(Rect::new(0.0, -3.0, 4.0, 3.0), c(0x243B4A));
    let mark = Vec2::from_angle(time * 1.8) * 1.4;
    canvas.rect(Rect::new(-4.0, -3.0, 3.0, 3.0), STEEL[2]);
    dot(
        canvas,
        -3.0 + round(mark.x()) as f32,
        -2.0 + round(mark.y()) as f32,
        STEEL[0],
    );
}

/// Три дужки из точек бегут вправо.
fn waves(canvas: &mut Canvas, time: f64) {
    for i in 0..3 {
        let share = (time * 0.9 + f64::from(i) / 3.0) % 1.0;
        let radius = 1.5 + 6.0 * share;
        let color = WAVE.alpha(1.0 - share);
        for step in -2..=2 {
            let at = Vec2::from_angle(f64::from(step) * 0.38) * radius;
            dot(
                canvas,
                round(at.x()) as f32 - 3.0,
                round(at.y()) as f32,
                color,
            );
        }
    }
}

/// Голенище, пятка и нос. Левый носок смотрит влево.
fn sock(canvas: &mut Canvas, side: Side) {
    let flip = |rect: Rect| match side {
        Side::Left => rect,
        Side::Right => Rect {
            x: -rect.right(),
            ..rect
        },
    };
    let leg = Rect::new(-1.0, -5.0, 4.0, 7.0);
    let foot = Rect::new(-4.0, 1.0, 7.0, 3.0);
    part(canvas, &[flip(leg), flip(foot)], SOCK[0]);
    for y in [-3.0, -1.0] {
        canvas.rect(flip(Rect::new(-1.0, y, 4.0, 1.0)), SOCK[1]);
    }
    canvas.rect(flip(Rect::new(-1.0, 1.0, 1.0, 3.0)), SOCK[1]);
    canvas.rect(flip(Rect::new(-4.0, 1.0, 2.0, 3.0)), SOCK[2]);
}

/// Горка: высокая слева, ступеньками в точку.
fn hill(canvas: &mut Canvas) {
    for x in -22..22 {
        let high = (11.0 - f64::from(x + 22) * 0.27).max(1.0);
        let top = -round(high) as f32;
        canvas.rect(Rect::new(x as f32, top, 1.0, -top), GRASS[1]);
        canvas.rect(Rect::new(x as f32, top, 1.0, 2.0), GRASS[0]);
    }
}

/// Мурра спит: бок поднимается и опускается, ушко вздрагивает.
fn murra(canvas: &mut Canvas, time: f64) {
    let twitch = if time % 3.7 < 0.18 { 1.0 } else { 0.0 };
    let ears = [
        Rect::new(-15.0, -15.0 + twitch, 4.0, 6.0),
        Rect::new(-6.0, -17.0, 4.0, 5.0),
    ];
    let rows: alloc::vec::Vec<Rect> = (0..15)
        .map(|row| {
            let y = f64::from(row) + 0.5;
            let wide = round(19.0 * sqrt(1.0 - (y / 15.0) * (y / 15.0))) as f32;
            Rect::new(-wide, -(row as f32) - 1.0, wide * 2.0, 1.0)
        })
        .collect();
    for rect in ears.iter().chain(&rows) {
        canvas.rect(rect.grow(1.0), OUTLINE);
    }
    for rect in ears {
        canvas.rect(rect, FUR[2]);
        canvas.rect(Rect::new(rect.x + 1.0, rect.y + 2.0, 2.0, 3.0), TOES);
    }
    for (row, rect) in rows.iter().enumerate() {
        canvas.rect(*rect, FUR[if row > 10 { 3 } else { 2 }]);
        // Полоски на боку.
        if row % 4 == 1 {
            canvas.rect(Rect::new(rect.right() - 9.0, rect.y, 8.0, 1.0), FUR[0]);
        }
    }
    for x in [-13.0, -5.0] {
        canvas.rect(Rect::new(x, -8.0, 3.0, 1.0), OUTLINE);
        dot(canvas, x - 1.0, -9.0, OUTLINE);
        dot(canvas, x + 3.0, -9.0, OUTLINE);
    }
    canvas.rect(Rect::new(-9.0, -6.0, 2.0, 1.0), PINK);
}

/// Сердечко и нотка: так мурлычут без слов.
fn purr(canvas: &mut Canvas, time: f64) {
    let fades = 1.0 - time % 1.8 / 1.8;
    let color = PINK.alpha(fades);
    for (x, y, w) in [(-3.0, -2.0, 2.0), (0.0, -2.0, 2.0), (-3.0, -1.0, 5.0)] {
        canvas.rect(Rect::new(x, y, w, 1.0), color);
    }
    canvas.rect(Rect::new(-2.0, 0.0, 3.0, 1.0), color);
    dot(canvas, -1.0, 1.0, color);
}

/// «z» из шести точек.
fn snore(canvas: &mut Canvas, time: f64) {
    let color = CREAM.alpha(1.0 - time % 1.8 / 1.8);
    canvas.rect(Rect::new(-2.0, -2.0, 4.0, 1.0), color);
    dot(canvas, 0.0, -1.0, color);
    dot(canvas, -1.0, 0.0, color);
    canvas.rect(Rect::new(-2.0, 1.0, 4.0, 1.0), color);
}
