//! Фонтан Мурграда: крылатая кошка льёт воду из кувшина в чашу (рисунок детей,
//! scripts/entities/village_fountain.gd). По струе и по воде бегут блики, в чаше плавают
//! цветы загаданных желаний. Попили — струя бьёт выше, плеснули — летят брызги, загадали
//! желание — над кошкой встаёт радуга.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{cos, round, sin, Vec2},
    pixels::Image,
    rng::Rng,
    world::FountainReply,
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::{PI, TAU};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// O — контур, S, s и t — камень, p — ушки, W, B, b и n — вода.
const ART: [&str; 51] = [
    "...............O.........O......................",
    "...............OO.......OO......................",
    "...............OSO.....OSO......................",
    "...............OpO.....OpO......................",
    "...............OSSOOOOOSSO......................",
    ".....O.........OSSSOSOSSSO......................",
    "....OSO........OSOOSSSOOSO......................",
    "....OsSSO......OOSSSSSSSOO......................",
    "...OssssSS....OSSSSSSSSSSSO.....................",
    "...OssttssSS..OSSSSSSSSSSSO.....................",
    "...OssssttsOS.OSSOOSSSOOSSO.....................",
    "...OsssssstttOOSSSSSSSSSSSO.....................",
    "...OsssssssssttOSSSStSSSSO......................",
    "....OssttssssssOSSSSSSSSSO......................",
    "....OssssttssssOOtttttttO..........OO...........",
    "....OssssssttssOOOOOOOOOO.......OOOnBB..........",
    "....OssssssssttOOSSSSSSSO.....OOsO..nBB.........",
    "....OssstssssssOOSsSSSsSO...OOsSSsO.nBB.........",
    ".....OsssttssssOSSsSSSsSSO..OSSsssO..nBB........",
    ".....OsssssttssOSSsSSSsSSt..OssssssO.nBB........",
    "......OssssssttOSsSSSSsSOOOOsssssssO.nBB........",
    "......OsstsssssOSsSSSSsSsssOssssssO...nBB.......",
    ".......OssttsssOSsSSSSsSSt.OOssssO....nBB.......",
    ".......OssssttOSSsSSSSsSStO..OOsO.....nBB.......",
    "........OsssssOSSsSSSSsSSSt....O......nBB.......",
    ".........OOsssOSSsSSSSsSSSt............nBB......",
    "...........OsOOSsSSSSSsSSSt............nBB......",
    "............O.OSsSSSSSsSSSt............nBB......",
    ".............OSSsSSSSSsSSStO...........nBB......",
    ".............OSSsSSSSSsSSStO............nBB.....",
    ".............OOOOOOOOOOOOOOO............nBB.....",
    "............OOOOOOOOOOOOOOOO....................",
    "............OSSSSSSSSSSSSSSO............nBB.....",
    "............OssssssssssssssO............nWB.....",
    "............OssssssssssssssO.............nBW....",
    "............OssssssssssssssO............W.......",
    "............OttttttttttttttO..........B..nBBB...",
    "....bBBBBBBBOttttttttttttttOBBBBBBBBBBBBBnBB....",
    "....bbbbbbbbOOOOOOOOOOOOOOOObbbbbbbbbbbbbbbb....",
    "..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
    "..OSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSO..",
    "..OssssssssssssssssssssssssssssssssssssssssssO..",
    "..OssssssssssssssssssssssssssssssssssssssssssO..",
    "..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
    "........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
    "........OttttttttttttttttttttttttttttttO........",
    "........OttttttttttttttttttttttttttttttO........",
    "........OttttttttttttttttttttttttttttttO........",
    "........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
    "......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
    "......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
];
const WIDTH: i32 = 48;
/// Ряд воды в чаше, выше него струя.
const POOL: usize = 37;
const GLINT: Rgba = c(0xE6FAFF);
const WATER: Rgba = c(0x8EDAF4);
const FLOWERS: [Rgba; 6] = [
    c(0xFF8AC0),
    c(0xFFE27A),
    c(0xB48CFF),
    c(0xFFFFFF),
    c(0xFF6A6A),
    c(0x8EDAF4),
];
/// Радуга над кошкой, внешняя дуга первая.
const RAINBOW: [Rgba; 6] = [
    c(0xFF5A5A),
    c(0xFFA13D),
    c(0xFFE27A),
    c(0x7CFF7A),
    c(0x5AD8FF),
    c(0xB48CFF),
];
/// Глаза кошки: они блестят, пока стоит радуга.
const EYES: [(f32, f32); 2] = [(18., 6.), (22., 6.)];
const SPARK: Rgba = c(0xFFF27A);
/// Капля живёт столько секунд и падает с таким ускорением.
const DROP: f64 = 0.9;
const PULL: f64 = 220.;
/// Дальше этого от чаши брызги и радуга не вылетают.
const SHOW: Rect = Rect::new(-160., -100., 320., 200.);

/// Капля, которая вылетела из чаши.
struct Drop {
    at: Vec2,
    speed: Vec2,
    age: f64,
}

pub struct Fountain {
    picture: Rc<Image>,
    /// Точки струи и воды в чаше, по которым бегут блики.
    stream: Vec<(i32, i32)>,
    pool: Vec<(i32, i32)>,
    /// Сколько цветов плавает в чаше.
    pub flowers: usize,
    /// Сколько секунд ещё бьёт высокая струя и стоит радуга.
    jet: f64,
    rainbow: f64,
    drops: Vec<Drop>,
}

impl Default for Fountain {
    fn default() -> Self {
        Self::new()
    }
}

/// Угол рисунка от земли под серединой чаши.
const CORNER: (f64, f64) = (-24., -(ART.len() as f64));

impl Fountain {
    pub fn new() -> Self {
        let mut picture = Image::new(WIDTH, ART.len() as i32);
        let (mut stream, mut pool) = (Vec::new(), Vec::new());
        for (row, line) in ART.iter().enumerate() {
            let y = row as i32;
            for (x, symbol) in (0..).zip(line.bytes()) {
                let color = match symbol {
                    b'O' => 0x7E6C46,
                    b'S' => 0xF6EED0,
                    b's' => 0xE4D6A6,
                    b't' => 0xC9B67E,
                    b'W' => 0xE6FAFF,
                    b'B' => 0x8EDAF4,
                    b'b' => 0x55B4E4,
                    b'n' => 0x2F86C6,
                    b'p' => 0xF2B8C8,
                    _ => continue,
                };
                picture.set(x, y, c(color));
                if matches!(symbol, b'B' | b'W') {
                    match row.cmp(&POOL) {
                        core::cmp::Ordering::Less => stream.push((x, y)),
                        core::cmp::Ordering::Equal => pool.push((x, y)),
                        core::cmp::Ordering::Greater => (),
                    }
                }
            }
        }
        Self {
            picture: Rc::new(picture),
            stream,
            pool,
            flowers: 0,
            jet: 0.,
            rainbow: 0.,
            drops: Vec::new(),
        }
    }

    /// Показать, чем фонтан ответил котику. `time` — те же часы, что у рисунка.
    pub fn play(&mut self, wish: FountainReply, time: f64) {
        let (drops, speed) = match wish {
            FountainReply::Drank => {
                self.jet = 1.2;
                (10, 90.)
            }
            FountainReply::Splashed | FountainReply::Waits => (18, 150.),
            FountainReply::Granted(present) if present.is_big() => {
                self.rainbow = 6.;
                (24, 160.)
            }
            FountainReply::Granted(_) => {
                self.rainbow = 3.;
                (8, 70.)
            }
        };
        let mut rng = Rng::new((time * 1000.) as i64);
        for _ in 0..drops {
            let angle = rng.between((-PI * 0.9) as f32, (-PI * 0.1) as f32);
            let at = Vec2::new(rng.between(-14., 14.), -6.);
            let speed = Vec2::new(cos(angle), sin(angle)) * speed * rng.between(0.6, 1.);
            let age = 0.;
            self.drops.push(Drop { at, speed, age });
        }
    }

    pub fn step(&mut self, dt: f64) {
        self.jet = (self.jet - dt).max(0.);
        self.rainbow = (self.rainbow - dt).max(0.);
        for drop in &mut self.drops {
            drop.age += dt;
            drop.speed = drop.speed.offset(0., PULL * dt);
            drop.at = drop.at + drop.speed * dt;
        }
        self.drops.retain(|drop| drop.age <= DROP);
    }

    /// Рамка, за которую рисунок не выходит.
    pub fn bounds(&self) -> Rect {
        if self.rainbow > 0. || !self.drops.is_empty() {
            return SHOW;
        }
        let (left, top) = (CORNER.0 as f32, CORNER.1 as f32);
        Rect::new(left, top, -2. * left, -top)
    }

    /// Начало координат — земля под серединой чаши.
    pub fn draw(&self, canvas: &mut Canvas, time: f64) {
        let corner = Vec2::new(CORNER.0, CORNER.1);
        canvas.picture(&self.picture, corner, Rgba::WHITE);
        let phase = (time * 10.) as i32;
        let falling = self.stream.iter().filter(|(_, y)| (y - phase) % 5 == 0);
        let drifting = self.pool.iter().filter(|(x, _)| (x + phase) % 9 == 0);
        for &(x, y) in falling.chain(drifting) {
            let dot = Rect::new(corner.x + x as f32, corner.y + y as f32, 1., 1.);
            canvas.rect(dot, GLINT);
        }
        if self.jet > 0. {
            self.draw_jet(canvas, corner, phase);
        }
        let water = CORNER.1 + POOL as f64 - 1.;
        for (k, color) in FLOWERS.into_iter().enumerate().take(self.flowers) {
            let k = k as f64;
            let x = CORNER.0 + 7. + k * 6.5 + sin(time * 1.3 + k);
            let dip = if (time * 2. + k) as i64 % 2 == 0 {
                1.
            } else {
                0.
            };
            let (x, y) = (round(x) as f32, round(water + dip - 1.) as f32);
            let heart = if color == FLOWERS[1] {
                0xFF8A3A
            } else {
                0xFFE27A
            };
            let petals = [
                (-2., -1., 2., 2., color),
                (1., -1., 2., 2., color),
                (-1., -2., 3., 1., color),
                (-1., 1., 3., 1., color),
                (0., 0., 1., 1., c(heart)),
                (2., 1., 2., 1., c(0x5CB88A)),
            ];
            for (dx, dy, w, h, color) in petals {
                canvas.rect(Rect::new(x + dx, y + dy, w, h), color);
            }
        }
        for drop in &self.drops {
            let Vec2 { x, y } = drop.at.rounded();
            let clear = 1. - drop.age / DROP;
            canvas.rect(Rect::new(x, y, 1., 2.), GLINT.alpha(clear));
        }
        if self.rainbow > 0. && (time * 6.) as i64 % 2 == 0 {
            for (x, y) in EYES {
                canvas.rect(Rect::new(corner.x + x, corner.y + y, 1., 1.), SPARK);
            }
        }
    }

    /// Котик попил: над струёй из кувшина бьёт ещё одна, выше и толще.
    fn draw_jet(&self, canvas: &mut Canvas, corner: Vec2, phase: i32) {
        let Some(&(x, y)) = self.stream.first() else {
            return;
        };
        let spout = corner.offset(x.into(), y.into());
        for k in 0..8 {
            let share = f64::from(k) / 7.;
            let rise = -6. * sin(share * PI) * self.jet.min(1.);
            let at = spout + Vec2::new(2. + share * 6., rise).rounded();
            let color = if (k + phase) % 2 == 0 { GLINT } else { WATER };
            canvas.rect(Rect::new(at.x, at.y, 2., 2.), color);
        }
    }

    /// Радуга над кошкой и ночные огоньки цветов в чаше: темнота их не гасит.
    pub fn draw_lit(&self, canvas: &mut Canvas, time: f64, is_night: bool) {
        if self.rainbow > 0. {
            self.draw_rainbow(canvas, time);
        }
        if !is_night {
            return;
        }
        let water = CORNER.1 + POOL as f64 - 1.;
        for (k, color) in FLOWERS.into_iter().enumerate().take(self.flowers) {
            let k = k as f64;
            let x = CORNER.0 + 8. + k * 6. + sin(time * 1.3 + k);
            let corner = Vec2::new(x - 2., water - 2.).rounded();
            let halo = Rect::new(corner.x, corner.y, 5., 5.);
            canvas.rect(halo, color.alpha(0.35));
        }
    }

    fn draw_rainbow(&self, canvas: &mut Canvas, time: f64) {
        let shine = self.rainbow.min(1.);
        let middle = Vec2::new(CORNER.0 + 24., CORNER.1 + 4.);
        for (i, color) in (0..).zip(RAINBOW) {
            let radius = 30. - f64::from(i) * 2.;
            canvas.arc(middle, radius, (PI, TAU), 40, 2., color.alpha(0.85 * shine));
        }
        for i in 0..6 {
            let turn = time * 2. + f64::from(i);
            let way = Vec2::new(cos(turn) * 26., -sin(turn).abs() * 22.);
            let Vec2 { x, y } = (middle + way).rounded();
            let color = Rgba::rgb(1., 1., 0.9).alpha(shine);
            canvas.rect(Rect::new(x, y, 1., 1.), color);
        }
    }
}
