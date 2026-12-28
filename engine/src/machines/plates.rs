//! Таблички над постройками: образец тележки и верстака, счёт ящика заказа — и над гондолой с
//! грузом. Издали видно, что тут возят, мастерят и копят. Над помятой налётом — облачко с камнем и
//! молотком. Соседние таблички не ложатся друг на друга, а встают лесенкой
//! (scripts/machines/machine_plates.gd).

use super::logic::DIGITS;
use crate::{
    art::SIZE,
    body::{cell_of, center},
    canvas::{Canvas, Rect},
    catalog::{balance::FISH_MIN, Item, Rgba},
    math::{round, Vec2},
    pixels::Image,
    world::{work::Job, GameWorld},
};
use alloc::{collections::BTreeMap, format, rc::Rc, string::String, vec, vec::Vec};

/// Ступенек столько: выше табличка оторвалась бы от своей постройки.
const LEVELS: u8 = 4;
/// Соседей смотрим на столько клеток вбок и на столько этажей вверх.
const ASIDE: i32 = 8;
const ABOVE: i32 = 4;
const GAP: f32 = 1.;
/// Постройка этажом выше.
const BODY: Rect = Rect::new(-8., -8., 16., 16.);
/// Чужая табличка мешает сильнее, чем постройка: ляжешь на неё — не прочесть ни ту, ни другую.
const PLATE_WEIGHT: u32 = 16;

pub(super) const PLATE: Rgba = Rgba {
    r: 0.13,
    g: 0.10,
    b: 0.13,
    a: 0.88,
};
const CLOUD_EDGE: Rgba = Rgba::opaque(0x2A1E24);
const CLOUD: Rgba = Rgba::opaque(0xF4EAD8);
/// Из чего сложено облачко, по порядку: места — от левого верхнего угла его рамки
/// (`MachineBase.MEND_ART`).
const MEND: [(Rgba, [f32; 4]); 14] = [
    (CLOUD_EDGE, [2., 0., 18., 18.]),
    (CLOUD_EDGE, [0., 2., 22., 14.]),
    (CLOUD_EDGE, [1., 1., 20., 16.]),
    (CLOUD, [2., 1., 18., 16.]),
    (CLOUD, [1., 2., 20., 14.]),
    // Хвостик.
    (CLOUD_EDGE, [9., 18., 4., 1.]),
    (CLOUD, [9., 17., 4., 1.]),
    (CLOUD, [10., 18., 2., 1.]),
    // Обводка камня и молотка, потом сам молоток.
    (CLOUD_EDGE, [2., 5., 11., 11.]),
    (CLOUD_EDGE, [12., 3., 8., 5.]),
    (CLOUD_EDGE, [14., 7., 4., 8.]),
    (Rgba::opaque(0x787C8C), [13., 4., 6., 3.]),
    (Rgba::opaque(0xB0B6C6), [13., 4., 6., 1.]),
    (Rgba::opaque(0x966038), [15., 7., 2., 7.]),
];
const QUEUED: Rgba = Rgba::opaque(0xD8A66C);
const COUNT: Rgba = Rgba::opaque(0xFFD24A);
const FILLED: Rgba = Rgba::opaque(0x7BE08A);

/// Знаки в точках: цифра `3 × 5` и просвет, каждая точка — две точки мира.
const GLYPH: f32 = 4.;
const DOT: f32 = 2.;
/// Знаки, кроме цифр.
const SIGNS: [(char, [u8; 5]); 5] = [
    ('/', [1, 1, 2, 4, 4]),
    ('!', [2, 2, 2, 0, 2]),
    ('+', [0, 2, 7, 2, 0]),
    ('×', [0, 5, 2, 5, 0]),
    (',', [0, 0, 0, 2, 4]),
];

/// Что на табличке, кроме значка вещи.
#[derive(Clone, Debug, PartialEq)]
enum Face {
    /// Образец тележки.
    Cargo,
    /// Образец мастера: сколько вещей ждёт в очереди за ним.
    Craft(usize),
    /// Заказ, «лежит/просили»: всё ли набрано.
    Order(String, bool),
    /// Сколько вещей везёт гондола.
    Load(String),
    /// Помята налётом: почини камнем.
    Mend,
}

/// Табличка над постройкой. Начало координат — середина клетки.
#[derive(Clone, Debug, PartialEq)]
pub struct Plate {
    pub item: Item,
    face: Face,
}

impl Plate {
    /// Облачко над помятой постройкой. Оно вместо её таблички: сейчас важнее починить.
    pub const MEND: Self = Self {
        item: Item::STONE,
        face: Face::Mend,
    };

    /// Табличка постройки. `None` — сказать ей нечего.
    fn over(world: &GameWorld, i: usize) -> Option<Self> {
        if world.buildings[i].broken {
            return Some(Self::MEND);
        }
        let (item, face) = match &world.workplace(i)?.job {
            Job::Cart(cart) => (cart.only, Face::Cargo),
            Job::Bench(bench) => {
                let rest = bench.queue.len().saturating_sub(1);
                (bench.sample, Face::Craft(rest))
            }
            Job::Box(orders) => {
                let building = &world.buildings[i];
                let order = orders.rows[building.shown_row()?]?;
                let count = format!("{}/{}", building.count_of(order.item), order.count);
                (order.item, Face::Order(count, building.is_filled()))
            }
            _ => return None,
        };
        (item != Item::NONE).then_some(Self { item, face })
    }

    /// Табличка гондолы: первая вещь её груза и сколько их всего. Начало координат — середина пола.
    pub fn cargo(item: Item, count: u32) -> Option<Self> {
        let face = Face::Load(format!("{count}"));
        (count > 0).then_some(Self { item, face })
    }

    /// Рамка, пока её никто не поднял.
    pub fn area(&self) -> Rect {
        match &self.face {
            Face::Cargo => Rect::new(-6., -20., 12., 12.),
            Face::Craft(_) => Rect::new(0., -21., 12., 12.),
            // Точек в ширину нечётно, и округление ставит эти таблички на точку врозь.
            Face::Order(count, _) => {
                let half = counted(count);
                Rect::new(-half - 1., -22., 2. * half + 1., 14.)
            }
            Face::Load(count) => {
                let half = counted(count);
                Rect::new(-half, -63., 2. * half + 1., 14.)
            }
            Face::Mend => Rect::new(-11., -30., 22., 18.),
        }
    }

    /// `icon` — значок её вещи, `lift` — на сколько точек она поднята. Поднятая стоит без ножки.
    pub fn draw(&self, canvas: &mut Canvas, icon: &Rc<Image>, lift: f32) {
        let area = self.area().moved(Vec2::new(0., f64::from(-lift)));
        if self.face == Face::Mend {
            return draw_mend(canvas, icon, area);
        }
        canvas.rect(area, PLATE);
        if lift <= 0. {
            let (left, tall) = match self.face {
                Face::Craft(_) => (5., 4.),
                _ => (-1., 2.),
            };
            canvas.rect(Rect::new(left, area.bottom(), 2., tall), PLATE);
        }
        let (x, y) = (area.x, area.y);
        let place = match self.face {
            Face::Order(..) | Face::Load(_) => Rect::new(x + 1., y + 2., 10., 10.),
            _ => Rect::new(x + 2., y + 2., 8., 8.),
        };
        let whole = Rect::new(0., 0., icon.width as f32, icon.height as f32);
        canvas.region(icon, place, whole, Rgba::WHITE);
        match &self.face {
            Face::Cargo | Face::Mend => {}
            Face::Craft(rest) => {
                // По точке на каждую вещь, которая ждёт очереди.
                for k in 0..*rest {
                    canvas.rect(Rect::new(x + 3. + 2. * k as f32, y + 10., 1., 1.), QUEUED);
                }
            }
            Face::Order(count, true) => write(canvas, (x + 12., y + 2.), count, FILLED),
            Face::Order(count, false) | Face::Load(count) => {
                write(canvas, (x + 12., y + 2.), count, COUNT);
            }
        }
    }
}

/// Облачко с камнем и молотком. Ножка тянется до самой постройки: поднятое, оно не станет чужим.
fn draw_mend(canvas: &mut Canvas, stone: &Rc<Image>, area: Rect) {
    let (left, top) = (area.x, area.y);
    for (color, [x, y, w, h]) in MEND {
        canvas.rect(Rect::new(left + x, top + y, w, h), color);
    }
    let leg = top + 19.;
    canvas.rect(Rect::new(-1., leg, 2., BODY.y - leg), CLOUD_EDGE);
    // Камень — серединка его значка.
    let whole = Rect::new(3., 3., 9., 9.);
    let place = whole.moved(Vec2::new(f64::from(left), f64::from(top + 3.)));
    canvas.region(stone, place, whole, Rgba::WHITE);
}

/// Половина ширины таблички со значком и счётом, без средней точки.
fn counted(count: &str) -> f32 {
    6. + count.len() as f32 * GLYPH * DOT * 0.5
}

/// Табличка запаса над водой: рыбка и «8/12». Цифры золотые, пока клюёт. `at` — середина верхнего края
/// (`WorkRod.stock_plate`).
pub fn stock(canvas: &mut Canvas, at: Vec2, fish: i32, cap: i32) {
    const FISH: Rgba = Rgba::opaque(0x6FB8E8);
    const TAIL: Rgba = Rgba::opaque(0x4E8FC0);
    const SCARCE: Rgba = Rgba::rgb(1.0, 0.97, 0.86);
    let count = format!("{fish}/{cap}");
    let wide = width(&count);
    let left = round(at.x() - f64::from(wide + 11.) * 0.5) as f32;
    let top = round(at.y()) as f32;
    let mut part = |x, y, w, h, color| canvas.rect(Rect::new(left + x, top + y, w, h), color);
    part(-2., 0., wide + 15., 14., PLATE);
    part(0., 5., 5., 4., FISH);
    part(5., 3., 2., 8., TAIL);
    let bites = f64::from(fish) >= FISH_MIN;
    let color = if bites { COUNT } else { SCARCE.darkened(0.3) };
    write(canvas, (left + 10., top + 2.), &count, color);
}

/// «!» на тёмной плашке, `at` — её левый верхний угол.
pub(super) fn alarm(canvas: &mut Canvas, (left, top): (f32, f32)) {
    canvas.rect(Rect::new(left, top, 10., 14.), PLATE);
    write(canvas, (left + 2., top + 2.), "!", COUNT);
}

/// Ширина строки пиксельных цифр (`PixelCanvas.glyphs_width`).
pub(super) fn width(words: &str) -> f32 {
    (words.chars().count() as f32 * GLYPH - 1.) * DOT
}

/// Строка пиксельными цифрами (`PixelCanvas.draw_glyphs`).
pub(super) fn write(canvas: &mut Canvas, (left, top): (f32, f32), words: &str, color: Rgba) {
    for (n, sign) in words.chars().enumerate() {
        let known = SIGNS.iter().find(|(known, _)| *known == sign);
        let rows = match (sign.to_digit(10), known) {
            (Some(digit), _) => &DIGITS[digit as usize],
            (None, Some((_, rows))) => rows,
            _ => continue,
        };
        let left = left + n as f32 * GLYPH * DOT;
        for (y, row) in rows.iter().enumerate() {
            for x in (0..3).filter(|x| row & 4 >> x != 0) {
                let (x, y) = (left + x as f32 * DOT, top + y as f32 * DOT);
                canvas.rect(Rect::new(x, y, DOT, DOT), color);
            }
        }
    }
}

/// Лесенка табличек. Решают соседи слева и сверху, поэтому таблички не зависят от того, кого
/// рисовали первым.
pub struct Ladder<'a> {
    world: &'a GameWorld,
    plates: Vec<Option<Plate>>,
    /// Какая постройка в какой клетке: по этажам, а на этаже слева направо.
    places: BTreeMap<(i32, i32), usize>,
    /// На сколько точек поднята табличка, если это уже посчитано.
    lifts: Vec<Option<f32>>,
}

impl<'a> Ladder<'a> {
    pub fn new(world: &'a GameWorld) -> Self {
        let count = world.buildings.len();
        let plates: Vec<_> = (0..count).map(|i| Plate::over(world, i)).collect();
        // Без табличек и мешать некому.
        let cells = world.buildings.iter().enumerate();
        let cells = cells.filter(|_| plates.iter().any(Option::is_some));
        let places = cells.map(|(i, building)| ((building.cell.y, building.cell.x), i));
        Self {
            world,
            places: places.collect(),
            plates,
            lifts: vec![None; count],
        }
    }

    /// Табличка постройки и на сколько точек она поднята.
    pub fn plate(&mut self, i: usize) -> Option<(&Plate, f32)> {
        let lift = self.lift(i)?;
        Some((self.plates[i].as_ref()?, lift))
    }

    /// Помятая постройка, чьё облачко стоит в этой точке мира: показать на него — показать на неё
    /// (`MachinePlates.dented_at`).
    pub fn dented_at(&mut self, at: Vec2) -> Option<usize> {
        let (x, y) = cell_of(at);
        // Лесенка облачко поднимает, поэтому ищем под точкой на столько же этажей.
        let below = (1..=ABOVE + 1).flat_map(|down| [-1, 0, 1].map(|aside| (y + down, x + aside)));
        let near: Vec<_> = below
            .filter_map(|cell| Some((cell, *self.places.get(&cell)?)))
            .filter(|&(_, i)| self.world.buildings[i].broken)
            .collect();
        let shown = near.into_iter().find(|&((y, x), i)| {
            let from = at - center((x, y));
            self.lift(i)
                .is_some_and(|lift| Plate::MEND.area().contains(from.x, from.y + lift))
        });
        shown.map(|(_, i)| i)
    }

    fn lift(&mut self, i: usize) -> Option<f32> {
        let area = self.plates[i].as_ref()?.area();
        if self.lifts[i].is_none() {
            let others = self.others(i);
            let step = area.h + GAP;
            let hits = |level: u8| {
                let up = f64::from(step * f32::from(level));
                let raised = area.moved(Vec2::new(0., -up));
                let hit = others.iter().filter(|(other, _)| other.intersects(raised));
                hit.map(|(_, weight)| weight).sum::<u32>()
            };
            // Места нет нигде — туда, где задевает меньше всего.
            let level = (0..LEVELS).min_by_key(|&level| hits(level));
            self.lifts[i] = level.map(|level| step * f32::from(level));
        }
        self.lifts[i]
    }

    /// Что мешает табличке: таблички соседей слева на том же этаже, а этажами выше — и постройки,
    /// и их таблички. Точки — от середины этой постройки.
    fn others(&mut self, i: usize) -> Vec<(Rect, u32)> {
        let cell = self.world.buildings[i].cell;
        let mut others = Vec::new();
        for up in 0..=ABOVE {
            let right = if up == 0 { -1 } else { ASIDE };
            let y = cell.y - up;
            let row = self.places.range((y, cell.x - ASIDE)..=(y, cell.x + right));
            let near: Vec<_> = row.map(|(&(_, x), &n)| (x, n)).collect();
            for (x, n) in near {
                let away = [x - cell.x, -up].map(|cells| f64::from(cells * SIZE));
                let away = Vec2::new(away[0], away[1]);
                if up > 0 {
                    others.push((BODY.moved(away).grow(GAP), 1));
                }
                if let Some(lift) = self.lift(n) {
                    let area = self.plates[n].as_ref().map(Plate::area).unwrap_or(BODY);
                    let raised = area.moved(away.offset(0., f64::from(-lift)));
                    others.push((raised.grow(GAP), PLATE_WEIGHT));
                }
            }
        }
        others
    }
}
