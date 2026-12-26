//! Кабина котолёта изнутри: эмаль с заклёпками, кресла, иллюминаторы, карта Мурры, бак и красная
//! кнопка (scripts/entities/rocket_cabin.gd). Стены, дверь и места вещей знает [`Room`].
//!
//! Место на рисунке считаем от левого края комнаты и от её пола, вверх — минус.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    machines::DIGITS,
    math::{cos, floor, round, sin, Vec2},
    pixels::{Grid, Image, Sheet},
    rocket::{BODY, BODY_D, BODY_HI, DOOR, NOSE, RIVET, STRIPE},
    room::{Fixture, Room},
    terrain::Biome,
    world::STEP,
};
use alloc::{rc::Rc, string::ToString};
use core::f64::consts::TAU;

const METAL: Rgba = Rgba::opaque(0xE9E2D0);
const METAL_D: Rgba = Rgba::opaque(0xB8B0A0);
const METAL_DD: Rgba = Rgba::opaque(0x7E7668);
const SEAT: Rgba = Rgba::opaque(0xE8483A);
const SCREEN: Rgba = Rgba::opaque(0x1E2A3A);
const HAZARD: Rgba = Rgba::opaque(0xF2C230);
const OUT: Rgba = Rgba::opaque(0x2A1E24);
const DAY: Rgba = Rgba::opaque(0x9ED8F0);
const NIGHT: Rgba = Rgba::opaque(0x14183A);
const STAR: Rgba = Rgba::opaque(0xFFE7A0);
const SPARK: Rgba = Rgba::opaque(0xFFF200);
/// Шерсть Мурры: тень и свет.
const FUR: [Rgba; 2] = [Rgba::opaque(0x2F6E66), Rgba::opaque(0x3F8A7C)];
/// Чёрточка над краем, где котолёт сейчас.
const HERE: Rgba = Rgba::opaque(0xFFD84A);
/// Края на карте кольцом вокруг серединки, цвет — по порядку [`Biome::ALL`].
const LANDS: [((i32, i32), Rgba); 8] = [
    ((-6, -2), Rgba::opaque(0x7ED957)),
    ((-2, -6), Rgba::opaque(0xE8F4FF)),
    ((2, -6), Rgba::opaque(0xC78CF0)),
    ((6, -2), Rgba::opaque(0xF2B866)),
    ((6, 2), Rgba::opaque(0x9AA4B4)),
    ((2, 6), Rgba::opaque(0xF0603A)),
    ((-2, 6), Rgba::opaque(0x3E8A5A)),
    ((-6, 2), Rgba::opaque(0xE2B878)),
];
/// Сторона клетки.
const SIDE: i32 = 16;
/// Иллюминаторы: столбцы, у которых они висят.
const WINDOWS: [i32; 2] = [4, 6];

/// Что сейчас на приборах и за стеклом.
#[derive(Clone, Copy, Debug)]
pub struct Dials {
    /// Часы рисунка.
    pub time: f64,
    pub is_night: bool,
    /// Сколько секунд до старта.
    pub countdown: Option<f64>,
    pub flies: bool,
    /// Доля бака и льётся ли в него сейчас.
    pub fuel: f64,
    pub fuels: bool,
    pub here: Biome,
    pub target: Option<Biome>,
    /// Куда уже летают, по порядку [`Biome::ALL`].
    pub open: [bool; 8],
}

/// Вещь отозвалась: звёздочки у кресла, огонёк над картой и кнопкой.
#[derive(Clone, Copy, Debug)]
pub struct Flash {
    thing: Fixture,
    at: Vec2,
    left: f64,
}

impl Flash {
    /// `place` — где стоит вещь, от угла комнаты. Бак молчит.
    pub fn new(thing: Fixture, place: Vec2) -> Option<Self> {
        let (up, left) = match thing {
            Fixture::Seat => (12.0, 0.8),
            Fixture::Map => (30.0, 1.0),
            Fixture::Button => (20.0, 0.6),
            Fixture::Gauge => return None,
        };
        let at = place.offset(0.0, -up);
        Some(Self { thing, at, left })
    }

    /// Кадр. `false` — погасла.
    pub fn step(&mut self) -> bool {
        self.left -= STEP;
        self.left > 0.0
    }

    fn draw(&self, canvas: &mut Canvas) {
        let mut spot = |by: Vec2, size: i32, color: Rgba| {
            let at = self.at + by;
            canvas.bars((round(at.x()), round(at.y())), &[(0, 0, size, size, color)]);
        };
        if self.thing != Fixture::Seat {
            return spot(Vec2::new(0.0, (self.left - 1.0) * 16.0), 3, SPARK);
        }
        for i in 0..6 {
            let turn = f64::from(i) * TAU / 6.0;
            let away = (0.8 - self.left) * 18.0;
            spot(Vec2::new(cos(turn), sin(turn)) * away, 2, STAR);
        }
    }
}

/// Кабина, готовая к показу: стены и мебель запечены, приборы рисуются каждый кадр.
pub struct Interior {
    picture: Rc<Image>,
    corner: Vec2,
    room: Room,
}

impl Interior {
    pub fn new(room: &Room) -> Self {
        let Sheet { image, corner, .. } = bake(room);
        Self {
            picture: Rc::new(image),
            corner: Vec2::new(corner.0.into(), corner.1.into()),
            room: room.clone(),
        }
    }

    /// Начало координат холста — угол комнаты.
    pub fn draw(&self, canvas: &mut Canvas, dials: &Dials, flashes: &[Flash]) {
        canvas.picture(&self.picture, self.corner, Rgba::WHITE);
        for column in WINDOWS {
            window(canvas, (column + 1) * SIDE, dials);
        }
        for &(thing, column) in self.room.things {
            let at = (column * SIDE, 0);
            match thing {
                Fixture::Seat => {}
                Fixture::Map => map(canvas, (at.0 + 8, -38), dials),
                Fixture::Gauge => {
                    let full = round(30.0 * dials.fuel.clamp(0.0, 1.0));
                    let color = match dials.fuel {
                        1.0.. => Rgba::opaque(0x7ED957),
                        _ if dials.fuels => HAZARD,
                        _ => SEAT,
                    };
                    canvas.bars(at, &[(5, -18 - full, 6, full.max(1), color)]);
                }
                Fixture::Button => button(canvas, at, dials),
            }
        }
        for flash in flashes {
            flash.draw(canvas);
        }
    }
}

fn bake(room: &Room) -> Sheet {
    let area = Rect::new(
        -4.0,
        (((1 - room.rows) * SIDE) - 4) as f32,
        (room.columns * SIDE + 8) as f32,
        (room.rows * SIDE + 8) as f32,
    );
    let mut sheet = Sheet::new(area);
    let (wide, tall) = ((room.columns - 2) * SIDE, (room.rows - 2) * SIDE);
    // Светлая эмаль с полосой и двумя рядами заклёпок.
    let enamel = [(0, 0, wide, tall, METAL), (0, 35, wide, 3, BODY)];
    sheet.bars((SIDE, -tall), &enamel);
    for x in (22..SIDE + wide - 4).step_by(12) {
        let rivets = [(0, 4 - tall, 1, 1, METAL_DD), (0, -8, 1, 1, METAL_DD)];
        sheet.bars((x, 0), &rivets);
    }
    for row in 1 - room.rows..=0 {
        for column in 0..room.columns {
            let cell = (column * SIDE, row * SIDE);
            if row == 0 && (1..room.columns - 1).contains(&column) {
                let grate = [
                    (0, 0, SIDE, SIDE, METAL_DD),
                    (0, 0, SIDE, 2, METAL_D),
                    (4, 4, 8, 1, METAL_D),
                ];
                sheet.bars(cell, &grate);
            } else if room.is_wall(column, row) {
                let tank = [(0, 0, SIDE, SIDE, BODY_D), (7, 7, 2, 2, RIVET)];
                sheet.bars(cell, &tank);
            }
        }
    }
    let frame = [
        (0, 0, wide + 2, 2, OUT),
        (0, tall, wide + 2, 2, OUT),
        (0, 2, 2, tall - 2, OUT),
        (wide, 2, 2, tall - 2, OUT),
    ];
    sheet.bars((SIDE - 1, -tall - 1), &frame);
    let door = [
        (-2, -46, 26, 46, OUT),
        (0, -44, 22, 44, DOOR),
        (16, -24, 3, 3, STRIPE),
        (3, -40, 16, 2, BODY_HI),
    ];
    sheet.bars((room.door * SIDE - 3, 0), &door);
    for &(thing, column) in room.things {
        furnish(&mut sheet, thing, (column * SIDE, 0));
    }
    sheet
}

/// Мебель. То, что меняется, рисуют приборы.
fn furnish(sheet: &mut Sheet, thing: Fixture, at: (i32, i32)) {
    match thing {
        Fixture::Seat => sheet.bars(
            at,
            &[
                (2, -26, 5, 26, OUT),
                (3, -25, 3, 24, SEAT),
                (2, -12, 13, 5, OUT),
                (3, -11, 11, 3, SEAT),
                (3, -11, 11, 1, SEAT.lightened(0.3)),
                (7, -7, 2, 7, METAL_DD),
            ],
        ),
        Fixture::Map => sheet.bars(
            at,
            &[
                (-4, -50, 24, 24, OUT),
                (-3, -49, 22, 22, SCREEN),
                (5, -26, 6, 26, METAL_DD),
            ],
        ),
        Fixture::Gauge => {
            let tube = [(3, -50, 10, 34, OUT), (4, -49, 8, 32, SCREEN)];
            sheet.bars(at, &tube);
        }
        Fixture::Button => {
            let desk = [(-1, -14, 18, 14, OUT), (0, -13, 16, 13, METAL_D)];
            sheet.bars(at, &desk);
            let stripes = [0, 4, 8, 12].map(|x| (x, -13, 2, 2, HAZARD));
            sheet.bars(at, &stripes);
        }
    }
}

/// Иллюминатор: днём небо, ночью звёзды, а на старте и в полёте они летят мимо.
fn window(canvas: &mut Canvas, x: i32, dials: &Dials) {
    const SIZE: f64 = 20.0;
    let center = Vec2::new(x.into(), -42.0);
    let moves = dials.countdown.is_some() || dials.flies;
    let is_dark = moves || dials.is_night;
    canvas.circle(center, SIZE * 0.5 + 2.0, OUT);
    canvas.circle(center, SIZE * 0.5, if is_dark { NIGHT } else { DAY });
    if !is_dark {
        return;
    }
    let (speed, long) = if moves { (60.0, 3) } else { (2.0, 1) };
    for i in 0..4 {
        let fall = (f64::from(i) * 7.0 + dials.time * speed) % SIZE - SIZE * 0.5;
        let star = center + Vec2::new(f64::from(i * 5 - 8), fall);
        canvas.bars(
            (round(star.x()), round(star.y())),
            &[(0, 0, 1, long, STAR)],
        );
    }
}

/// Карта: Мурра одним мохнатым шаром, края точками вокруг серединки. Цель мигает.
fn map(canvas: &mut Canvas, (x, y): (i32, i32), dials: &Dials) {
    let middle = Vec2::new(x.into(), y.into());
    canvas.circle(middle, 10.0, FUR[0]);
    canvas.circle(middle.offset(-1.0, -1.0), 9.0, FUR[1]);
    let blinks = dials.time % 0.8 < 0.4;
    for ((land, open), ((dx, dy), color)) in Biome::ALL.into_iter().zip(dials.open).zip(LANDS) {
        let color = if blinks && dials.target == Some(land) {
            Rgba::WHITE
        } else if open || land == dials.here {
            color
        } else {
            Rgba::rgb(0.3, 0.32, 0.38)
        };
        let dot = [(-1, -2, 3, 3, color), (-1, -4, 3, 1, HERE)];
        let shown = if land == dials.here { 2 } else { 1 };
        canvas.bars((x + dx, y + dy), &dot[..shown]);
    }
}

/// Красная кнопка мигает, а над ней во время отсчёта горят секунды.
fn button(canvas: &mut Canvas, at: (i32, i32), dials: &Dials) {
    let color = if dials.time % 0.9 < 0.45 {
        NOSE.lightened(0.35)
    } else {
        NOSE
    };
    let knob = [
        (2, -20, 12, 7, OUT),
        (3, -19, 10, 6, color),
        (4, -19, 4, 1, Rgba::WHITE.alpha(0.6)),
    ];
    canvas.bars(at, &knob);
    let Some(left) = dials.countdown else {
        return;
    };
    canvas.bars(at, &[(-2, -40, 20, 14, SCREEN)]);
    let number = (-floor(-left)).to_string();
    let start = 8 - 2 * number.len() as i32;
    for (sign, digit) in (0..).zip(number.bytes()) {
        let rows = DIGITS[usize::from(digit - b'0')];
        for (row, bits) in (0..).zip(rows) {
            for column in (0..3).filter(|column| bits >> (2 - column) & 1 == 1) {
                let (x, y) = (start + sign * 8 + column * 2, -37 + row * 2);
                canvas.bars(at, &[(x, y, 2, 2, HAZARD)]);
            }
        }
    }
}
