//! Штемпель паспорта на карточке мира (`WorldCard._draw_stamp`): кольцо, лапка и день первого прилёта — чуть набок, как
//! ставят от руки. Слов на нём нет: дата и лапка понятны на любом языке. В Godot чернила лежали прямо на тёмной
//! карточке, и даты в мелкой точке было не разобрать, поэтому здесь под ними бумага.
use super::Rect;
use crate::render::{blend, Canvas};
use mur_glitch_core::{daily::Date, passport::Passport, terrain::Biome};

/// Столько точек у правого края карточки занимает штемпель.
pub(super) const WIDE: i32 = 54;
/// Радиус кольца и наклон.
const RING: f64 = 23.;
const TILT: f64 = -0.22;
/// Подушечка лапки и пальчики: где они на штемпеле, их ширина и высота от середины.
const PAW: [[f64; 4]; 5] = [
    [0., -2.6, 5.4, 4.2],
    [-7.2, -6.6, 2., 2.3],
    [-2.8, -10.9, 2., 2.5],
    [2.8, -10.9, 2., 2.5],
    [7.2, -6.6, 2., 2.3],
];
const PAPER: u32 = 0xf5f0db;
/// Звёздочка за помощь соседу и её кайма.
const STAR: [&str; 9] = [
    "....#....",
    "....#....",
    "...###...",
    "#########",
    ".#######.",
    "..#####..",
    "..#####..",
    ".###.###.",
    ".#.....#.",
];
const GOLD: u32 = 0xf2d03b;
const EDGE: u32 = 0x3a2a10;
/// Нотка: этот мир поёт имя котика.
const NOTE: [&str; 9] = [
    "..#######",
    "..#######",
    "..#.....#",
    "..#.....#",
    "..#.....#",
    ".##....##",
    "###...###",
    "###...###",
    ".#.....#.",
];
const PINK: u32 = 0xff8fa8;
/// Сердечко: сосед этого мира получил привет.
const HEART: [&str; 9] = [
    ".##...##.",
    "####.####",
    "#########",
    "#########",
    "#########",
    ".#######.",
    "..#####..",
    "...###...",
    "....#....",
];
const RED: u32 = 0xff5a5a;

/// Отметка на штемпеле.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Mark {
    Star,
    Note,
    Heart,
}

impl Mark {
    fn art(self) -> ([&'static str; 9], u32) {
        match self {
            Self::Star => (STAR, GOLD),
            Self::Note => (NOTE, PINK),
            Self::Heart => (HEART, RED),
        }
    }

    /// Отметка с каймой. `(x, y)` — её середина.
    pub fn draw(self, c: &mut Canvas<'_>, (x, y): (i32, i32)) {
        let (mark, ink) = self.art();
        for (grown, color) in [(1, EDGE), (0, ink)] {
            for (row, dots) in (y - 4..).zip(mark) {
                for (column, _) in dots.match_indices('#') {
                    let left = x - 4 + column as i32;
                    let side = 1 + 2 * grown;
                    c.rect(left - grown, row - grown, side, side, color);
                }
            }
        }
    }
}

/// Паспорт котика и часы этого устройства: день на штемпеле местный.
#[derive(Default)]
pub(crate) struct Pass {
    pub passport: Passport,
    /// На сколько секунд местные часы впереди гринвичских.
    pub zone: i64,
}

/// Чернила цвета края.
fn ink(land: Biome) -> u32 {
    match land {
        Biome::Meadow => 0x3e9e55,
        Biome::Snow => 0x3e6fd8,
        Biome::Mushroom => 0x7b4bc8,
        Biome::City => 0x5a6b8c,
        Biome::Mountains => 0x8e623e,
        Biome::Hell => 0xe0483e,
        Biome::Forest => 0x2fb5a8,
        Biome::Bones => 0xc88a50,
    }
}

impl Pass {
    /// Нарисовать штемпель этого мира. `false` — котик там ещё не был.
    pub(super) fn draw(&self, c: &mut Canvas<'_>, card: Rect, world: &str, land: Biome) -> bool {
        let Some(at) = self.passport.stamp_of(world) else {
            return false;
        };
        let (x, y, wide, tall) = card;
        let (x, y) = (x + wide - WIDE / 2, y + tall / 2);
        let ink = ink(land);
        let (sin, cos) = TILT.sin_cos();
        let side = RING as i32 + 1;
        for dy in -side..=side {
            for dx in -side..=side {
                let (right, down) = (f64::from(dx), f64::from(dy));
                let away = right.hypot(down);
                if away > RING + 0.5 {
                    continue;
                }
                let (u, v) = (right * cos + down * sin, down * cos - right * sin);
                let is_paw = PAW.iter().any(|&[at, over, wide, tall]| {
                    ((u - at) / wide).hypot((v - over) / tall) <= 1.
                });
                let dot = &mut c.row(y + dy)[(x + dx) as usize];
                // И бумага, и чернила чуть просвечивают.
                let paper = blend(*dot, PAPER, 225);
                *dot = if is_paw || away >= RING - 1.5 {
                    blend(paper, ink, 235)
                } else {
                    paper
                } | 0xff00_0000;
            }
        }
        let date = Date::of_clock(at + self.zone).number();
        let day = format!("{:02}.{:02}", date % 100, date / 100 % 100);
        for (i, letter) in (-2..).zip(day.chars()) {
            let rise = (f64::from(i * 6) * TILT).round() as i32;
            c.label(x + i * 6 - 2, y + 6 + rise, 1, &letter.to_string(), ink);
        }
        // На кольце, по углам: с лапкой и датой их не спутать.
        let marks = [
            (self.passport.has_star(world), Mark::Star, (16, -17)),
            (self.passport.has_note(world), Mark::Note, (-16, -17)),
            (self.passport.has_heart(world), Mark::Heart, (17, 17)),
        ];
        for (_, mark, (right, down)) in marks.into_iter().filter(|(is_there, ..)| *is_there) {
            mark.draw(c, (x + right, y + down));
        }
        true
    }
}
