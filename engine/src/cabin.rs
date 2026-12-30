//! Кабина котолёта изнутри: эмаль с заклёпками, кресла, иллюминаторы, карта Мурры, бак и красная
//! кнопка (scripts/entities/rocket_cabin.gd). Стены, дверь и места вещей знает [`Room`].
//!
//! Место на рисунке считаем от левого края комнаты и от её пола, вверх — минус.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    globe::emblem,
    machines::DIGITS,
    math::{ceil, cos, floor, round, sin, Vec2},
    pixels::{Grid, Image},
    rocket::Palette,
    room::{Fixture, Room, Thing},
    terrain::Biome,
    world::STEP,
};
use alloc::{rc::Rc, string::ToString, vec::Vec};
use core::f64::consts::TAU;

const RED: Rgba = Rgba::opaque(0xE8483A);
const HAZARD: Rgba = Rgba::opaque(0xF2C230);
const DAY: Rgba = Rgba::opaque(0x529ED4);
const CLOUD: Rgba = Rgba::opaque(0xE9FCFF);
const STAR: Rgba = Rgba::opaque(0xFFE7A0);
const SPARK: Rgba = Rgba::opaque(0xFFF200);
const OUT: Rgba = Rgba::opaque(0x2A1E24);
const WOOD: Rgba = Rgba::opaque(0xB08258);
const METAL: Rgba = Rgba::opaque(0x7E7668);
const SCREEN: Rgba = Rgba::opaque(0x1E2A3A);
/// Шерсть Мурры: тень и свет.
const FUR: [Rgba; 2] = [Rgba::opaque(0x2F6E66), Rgba::opaque(0x3F8A7C)];
/// Чёрточка над краем, где котолёт сейчас.
const HERE: Rgba = Rgba::opaque(0xFFD84A);
/// Края на карте кольцом вокруг серединки, по порядку [`Biome::ALL`].
const LANDS: [(i32, i32); 8] = [
    (-6, -2),
    (-2, -6),
    (2, -6),
    (6, -2),
    (6, 2),
    (2, 6),
    (-2, 6),
    (-6, 2),
];
/// Сторона клетки.
const SIDE: i32 = 16;
/// Столько соседних миров помещается на карте.
const DOTS: usize = 6;

/// Что сейчас на приборах и за стеклом.
#[derive(Clone, Debug)]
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
    /// Соседние миры вместо краёв: на что похож, пускают ли туда сейчас и туда ли летим.
    pub worlds: Vec<(Biome, bool, bool)>,
    /// Картинки того, что лежит в отсеке трюма.
    pub hold: Vec<Rc<Image>>,
}

/// Вещь отозвалась: звёздочки у кресла и ящика, огонёк над картой и кнопкой.
#[derive(Clone, Copy, Debug)]
pub struct Flash {
    thing: Fixture,
    at: Vec2,
    left: f64,
}

impl Flash {
    /// Бак молчит.
    pub fn new(room: &Room, thing: &Thing) -> Option<Self> {
        let (up, left) = match thing.kind {
            Fixture::Seat => (12.0, 0.8),
            Fixture::Map => (30.0, 1.0),
            Fixture::Button => (20.0, 0.6),
            Fixture::Hold => (14.0, 0.8),
            _ => return None,
        };
        let at = room.middle(thing).offset(0.0, -up);
        let thing = thing.kind;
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
        if !matches!(self.thing, Fixture::Seat | Fixture::Hold) {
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
    room: Room,
}

impl Interior {
    pub fn new(room: &Room) -> Self {
        let mut image = Image::new(192, 96);
        Palette::new().paint(&mut image, "[CABIN]", 0, 0);
        Self {
            picture: Rc::new(image),
            room: room.clone(),
        }
    }

    /// Начало координат холста — угол комнаты.
    pub fn draw(&self, canvas: &mut Canvas, dials: &Dials, flashes: &[Flash]) {
        let moving = dials.countdown.is_some() || dials.flies;
        for x in [78, 110] {
            window(canvas, x, moving, dials);
        }
        // Рамки и блики лежат поверх неба, приборы — поверх панели.
        canvas.picture(&self.picture, Vec2::new(0., -80.), Rgba::WHITE);
        lights(canvas, moving, dials.countdown);
        for thing in &self.room.things {
            let at = (thing.column * SIDE, 0);
            match thing.kind {
                Fixture::Map => map(canvas, (at.0 + 8, -38), dials),
                Fixture::Gauge => {
                    let full = round(30.0 * dials.fuel.clamp(0.0, 1.0));
                    let color = match dials.fuel {
                        1.0.. => Rgba::opaque(0x7ED957),
                        _ if dials.fuels => HAZARD,
                        _ => RED,
                    };
                    canvas.bars(at, &[(5, -18 - full, 6, full.max(1), color)]);
                }
                Fixture::Button => button(canvas, at, dials),
                Fixture::Hold => hold(canvas, at, &dials.hold),
                _ => {}
            }
        }
        for flash in flashes {
            flash.draw(canvas);
        }
    }
}

/// Небо рисуем квадратом, круглое окошко в обшивке обрезает его края.
fn window(canvas: &mut Canvas, x: i32, moving: bool, dials: &Dials) {
    let center = (x, -43);
    if moving || dials.is_night {
        let sky = [
            (-11, -11, 22, 22, Rgba::opaque(0x16204A)),
            (-11, 3, 22, 8, Rgba::opaque(0x32477C)),
        ];
        canvas.bars(center, &sky);
        let (speed, long) = if moving { (38., 3) } else { (1., 1) };
        for i in 0..5 {
            let y = floor((f64::from(i * 7 + x) + dials.time * speed) % 19.) - 10;
            canvas.bars(center, &[(i * 4 - 8, y, 1, long, STAR)]);
        }
        return;
    }
    let cloud = floor(sin(dials.time * 0.45 + f64::from(x)) * 5.);
    let sky = [
        (-11, -11, 22, 22, DAY),
        (-11, -5, 22, 16, Rgba::opaque(0x86D7F3)),
        (cloud - 5, 0, 10, 2, CLOUD),
        (cloud - 2, -2, 4, 2, CLOUD),
        (-11, 5, 22, 6, DAY),
        (-3, 7, 14, 4, Rgba::opaque(0x3973A7)),
    ];
    canvas.bars(center, &sky);
}

/// Над люком меняется цвет, на потолке загорается по лампочке в секунду.
fn lights(canvas: &mut Canvas, moving: bool, left: Option<f64>) {
    let door = if moving {
        HAZARD
    } else {
        Rgba::opaque(0x86ED99)
    };
    canvas.bars((36, -52), &[(0, 0, 8, 2, door)]);
    if moving {
        let lit = (11 - ceil(left.unwrap_or(-1.))).clamp(0, 10);
        for i in 0..lit {
            canvas.bars((67, -71), &[(6 * i, 0, 4, 2, Rgba::opaque(0xFFE794))]);
        }
    }
}

/// Карта: Мурра одним мохнатым шаром, края точками вокруг серединки. Цель мигает. А где летают к соседям — точка на
/// каждый их мир, спящий серый.
fn map(canvas: &mut Canvas, (x, y): (i32, i32), dials: &Dials) {
    if !dials.worlds.is_empty() {
        for (i, &(land, open, target)) in dials.worlds.iter().take(DOTS).enumerate() {
            let color = if target && dials.time % 0.8 < 0.4 {
                Rgba::WHITE
            } else if open {
                Rgba::opaque(emblem(land).0)
            } else {
                Rgba::rgb(0.3, 0.32, 0.38)
            };
            let (column, row) = (i as i32 % 3, i as i32 / 3);
            canvas.bars(
                (x + 7 * column - 9, y + 10 * row - 7),
                &[(0, 0, 4, 4, color)],
            );
        }
        return;
    }
    let middle = Vec2::new(x.into(), y.into());
    canvas.circle(middle, 10.0, FUR[0]);
    canvas.circle(middle.offset(-1.0, -1.0), 9.0, FUR[1]);
    let blinks = dials.time % 0.8 < 0.4;
    for ((land, open), (dx, dy)) in Biome::ALL.into_iter().zip(dials.open).zip(LANDS) {
        let color = if blinks && dials.target == Some(land) {
            Rgba::WHITE
        } else if open || land == dials.here {
            Rgba::opaque(emblem(land).0)
        } else {
            Rgba::rgb(0.3, 0.32, 0.38)
        };
        let dot = [(-1, -2, 3, 3, color), (-1, -4, 3, 1, HERE)];
        let shown = if land == dials.here { 2 } else { 1 };
        canvas.bars((x + dx, y + dy), &dot[..shown]);
    }
}

/// Ящик «Трюм» у дверцы и табло над ним: что в отсеке, видно и когда котик заслонил ящик.
fn hold(canvas: &mut Canvas, at: (i32, i32), stacks: &[Rc<Image>]) {
    let chest = [
        (1, -14, 14, 14, OUT),
        (2, -13, 12, 12, WOOD),
        (2, -9, 12, 2, HAZARD),
        (2, -13, 12, 1, WOOD.lightened(0.25)),
        (-1, -53, 18, 20, OUT),
        (0, -52, 16, 18, SCREEN),
    ];
    canvas.bars(at, &chest);
    if stacks.is_empty() {
        // Пустая рамка: сюда что-то положат.
        let frame = [
            (5, -46, 6, 1),
            (5, -41, 6, 1),
            (5, -45, 1, 4),
            (10, -45, 1, 4),
        ];
        canvas.bars(at, &frame.map(|(x, y, w, h)| (x, y, w, h, METAL)));
    }
    for (i, image) in (0..4).zip(stacks) {
        let (x, y) = (at.0 + i % 2 * 8, at.1 - 51 + i / 2 * 8);
        let to = Rect::new(x as f32, y as f32, 8., 8.);
        let whole = Rect::new(0., 0., image.width as f32, image.height as f32);
        canvas.region(image, to, whole, Rgba::WHITE);
    }
}

/// Над красной кнопкой моргает котик, а во время отсчёта горят секунды.
fn button(canvas: &mut Canvas, at: (i32, i32), dials: &Dials) {
    let color = if dials.time % 1.8 < 0.9 {
        RED.lightened(0.25)
    } else {
        RED
    };
    let knob = [
        (2, -28, 12, 4, color),
        (4, -28, 5, 1, Rgba::opaque(0xFFF2D6)),
    ];
    canvas.bars(at, &knob);
    let Some(left) = dials.countdown else {
        let (y, h) = if dials.time % 4.0 > 3.8 {
            (-46, 1)
        } else {
            (-49, 4)
        };
        for x in [3, 11] {
            canvas.bars(at, &[(x, y, 2, h, Rgba::opaque(0x8CFFDA))]);
        }
        canvas.bars(at, &[(7, -45, 2, 2, Rgba::opaque(0xFFAEC9))]);
        return;
    };
    let number = ceil(left).to_string();
    // Знак шириной 6 точек, между знаками 2. За последним промежутка нет.
    let start = 8 - (4 * number.len() as i32 - 1);
    for (sign, digit) in (0..).zip(number.bytes()) {
        let rows = DIGITS[usize::from(digit - b'0')];
        for (row, bits) in (0..).zip(rows) {
            for column in (0..3).filter(|column| bits >> (2 - column) & 1 == 1) {
                let (x, y) = (start + sign * 8 + column * 2, -51 + row * 2);
                canvas.bars(at, &[(x, y, 2, 2, HAZARD)]);
            }
        }
    }
}
