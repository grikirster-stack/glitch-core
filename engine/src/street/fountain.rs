//! Фонтан Мурграда: крылатая кошка льёт воду из кувшина в чашу (рисунок детей,
//! scripts/entities/village_fountain.gd). По струе и по воде бегут блики, в чаше плавают
//! цветы загаданных желаний.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::Image,
};
use alloc::{rc::Rc, vec::Vec};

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
const FLOWERS: [Rgba; 6] = [
    c(0xFF8AC0),
    c(0xFFE27A),
    c(0xB48CFF),
    c(0xFFFFFF),
    c(0xFF6A6A),
    c(0x8EDAF4),
];

pub struct Fountain {
    picture: Rc<Image>,
    /// Точки струи и воды в чаше, по которым бегут блики.
    stream: Vec<(i32, i32)>,
    pool: Vec<(i32, i32)>,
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
        }
    }

    /// Начало координат — земля под серединой чаши.
    pub fn draw(&self, canvas: &mut Canvas, time: f64, flowers: usize) {
        let corner = Vec2::new(CORNER.0, CORNER.1);
        canvas.picture(&self.picture, corner, Rgba::WHITE);
        let phase = (time * 10.) as i32;
        let falling = self.stream.iter().filter(|(_, y)| (y - phase) % 5 == 0);
        let drifting = self.pool.iter().filter(|(x, _)| (x + phase) % 9 == 0);
        for &(x, y) in falling.chain(drifting) {
            let dot = Rect::new(corner.x + x as f32, corner.y + y as f32, 1., 1.);
            canvas.rect(dot, GLINT);
        }
        let water = CORNER.1 + POOL as f64 - 1.;
        for (k, color) in FLOWERS.into_iter().enumerate().take(flowers) {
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
    }

    /// Ночные огоньки цветов в чаше: темнота их не гасит.
    pub fn draw_lit(&self, canvas: &mut Canvas, time: f64, flowers: usize) {
        let water = CORNER.1 + POOL as f64 - 1.;
        for (k, color) in FLOWERS.into_iter().enumerate().take(flowers) {
            let k = k as f64;
            let x = CORNER.0 + 8. + k * 6. + sin(time * 1.3 + k);
            let corner = Vec2::new(x - 2., water - 2.).rounded();
            let halo = Rect::new(corner.x, corner.y, 5., 5.);
            canvas.rect(halo, color.alpha(0.35));
        }
    }
}
