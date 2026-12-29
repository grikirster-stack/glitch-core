//! Карта пути: где котик ходил, что поставил и где погиб. У каждого края и у каждой звезды она своя, и кто
//! туда вернулся, продолжает прежнюю.

use super::{
    super::{GameWorld, Port},
    Record,
};
use crate::{
    body::cell_of,
    catalog::{Rgba, Tile},
    dna::hsv,
    math::Vec2,
    pixels::{Grid, Image, Sheet},
    png::png,
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};
use core::{mem::take, ops::Range};

/// Больше клеток на одной карте не помним: это пять часов ходьбы без остановки.
const MOST: usize = 20_000;
/// Вокруг пройденного столько клеток запаса, а вся карта — не меньше стольких.
const PAD: i32 = 10;
const LEAST: (i32, i32) = (80, 45);
/// Картинка не шире стольких точек, если клетка на ней не мельче двух.
const WIDE: i32 = 1600;
/// На столько оттенков поделён путь: от синего в начале до красного в конце.
const SHADES: usize = 64;

const UNSEEN: Rgba = Rgba::rgb(0.07, 0.07, 0.09);
const SKY: Rgba = Rgba::rgb(0.62, 0.78, 0.95);
const CAVE: Rgba = Rgba::rgb(0.20, 0.16, 0.15);
const BEGIN: Rgba = Rgba::rgb(0.20, 0.95, 0.30);
const BUILT: Rgba = Rgba::rgb(1.00, 0.85, 0.20);
const DIED: Rgba = Rgba::rgb(1.00, 0.15, 0.15);

/// Карта пути по одному краю.
#[derive(Clone, Debug)]
pub struct Chart {
    /// Как зовётся край или звезда.
    pub place: String,
    /// Картинка целиком, готовый PNG.
    pub file: Vec<u8>,
}

/// Чем запомнилось место.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Mark {
    Built,
    Died,
}

/// Путь по одному краю.
#[derive(Clone, Debug)]
pub(super) struct Trail {
    port: Port,
    place: String,
    /// Клетка за клеткой. `true` — сюда он дошёл, а не очнулся и не прилетел.
    steps: Vec<(Cell, bool)>,
    marks: Vec<(Cell, Mark)>,
    /// До следующей клетки он не дойдёт, а окажется там сразу.
    is_torn: bool,
    /// Каким этот край был, когда котик улетал. `None` — он ещё здесь.
    land: Option<Image>,
}

/// От первой клетки до последней с запасом: не меньше `least` клеток, но и не дальше края мира.
fn span(cells: impl Iterator<Item = i32> + Clone, least: i32, end: usize) -> Range<i32> {
    let end = end as i32;
    let low = cells.clone().min().unwrap_or(0) - PAD;
    let high = cells.max().unwrap_or(0) + PAD + 1;
    let size = (high - low).max(least).min(end);
    let from = ((low + high - size) / 2).clamp(0, end - size);
    from..from + size
}

impl Trail {
    /// Путь поверх края. `None` — рисовать ещё нечего.
    fn draw(&self, land: &Image) -> Option<Vec<u8>> {
        let (first, _) = *self.steps.first()?;
        let steps = self.steps.iter().map(|&(cell, _)| cell);
        let cells = steps.chain(self.marks.iter().map(|&(cell, _)| cell));
        let columns = span(cells.clone().map(|cell| cell.x), LEAST.0, WIDTH);
        let rows = span(cells.map(|cell| cell.y), LEAST.1, HEIGHT);
        let side = (WIDE / columns.len() as i32).clamp(2, 6);
        let [wide, tall] = [&columns, &rows].map(|cells| cells.len() as i32 * side);
        let mut sheet = Sheet {
            image: Image::new(wide, tall),
            corner: (columns.start * side, rows.start * side),
            fabric: None,
        };
        for (dot, i) in sheet.image.pixels.iter_mut().zip(0..) {
            let (x, y) = (i % wide / side, i / wide / side);
            let from = (rows.start + y) * land.width + columns.start + x;
            *dot = land.pixels[from as usize];
        }

        let middle = |cell: Cell| {
            let [x, y] = [cell.x, cell.y].map(|n| f64::from(n * side + side / 2));
            Vec2::new(x, y)
        };
        let last = (self.steps.len() - 1).max(1);
        for (pair, i) in self.steps.windows(2).zip(1..) {
            let [(from, _), (to, true)] = *pair else {
                continue;
            };
            let left = 1.0 - (i * SHADES / last) as f64 / SHADES as f64;
            let ink = hsv(0.62 * left, 0.85, 1.0);
            sheet.line(middle(from), middle(to), ink, side / 2);
        }
        // Метка из одного или двух штрихов с тёмной каймой: такую видно и на небе, и под землёй.
        let mut stamp = |strokes: &[(Vec2, Vec2)], ink: Rgba, width: i32| {
            for (ink, width) in [(UNSEEN, width + 2), (ink, width)] {
                for &(from, to) in strokes {
                    sheet.line(from, to, ink, width);
                }
            }
        };
        let begin = middle(first);
        stamp(&[(begin, begin)], BEGIN, side * 5 / 2);
        for &(cell, mark) in &self.marks {
            let at = middle(cell);
            let arm = f64::from(2 * side);
            let [down, up] = [Vec2::new(arm, arm), Vec2::new(arm, -arm)];
            match mark {
                Mark::Built => stamp(&[(at, at)], BUILT, side * 3 / 2),
                Mark::Died => stamp(&[(at - down, at + down), (at - up, at + up)], DIED, 2),
            }
        }
        png(&sheet.image)
    }
}

/// В какой клетке котик, а если он за краем мира — в ближайшей.
fn spot(world: &GameWorld) -> Cell {
    let (x, y) = cell_of(world.hero.position);
    Cell {
        x: x.clamp(0, WIDTH as i32 - 1),
        y: y.clamp(0, HEIGHT as i32 - 1),
    }
}

impl GameWorld {
    /// Весь край с высоты, клетка в точку. Где котик ещё не был, там темно.
    fn landscape(&self) -> Image {
        let mut image = Image::new(WIDTH as i32, HEIGHT as i32);
        for (i, dot) in image.pixels.iter_mut().enumerate() {
            let (x, y) = (i % WIDTH, i / WIDTH);
            let is_seen = self.explored[i] != 0 || self.is_workshop();
            let ink = match Tile(self.cells.tile(x as i32, y as i32)) {
                _ if !is_seen => UNSEEN,
                Tile::AIR if y < usize::from(self.land.surface[x]) => SKY,
                Tile::AIR => CAVE,
                tile => self.catalog.tile(tile).color,
            };
            *dot = ink.bytes();
        }
        image
    }
}

impl Record {
    /// Путь по краю, где котик сейчас.
    fn trail(&mut self, world: &GameWorld) -> &mut Trail {
        let port = world.harbour();
        let known = self.trails.iter().position(|trail| trail.port == port);
        let i = known.unwrap_or(self.trails.len());
        if known.is_none() {
            self.trails.push(Trail {
                port,
                place: world.harbour_words(),
                steps: Vec::new(),
                marks: Vec::new(),
                is_torn: false,
                land: None,
            });
        }
        &mut self.trails[i]
    }

    /// Котик улетает: пока край ещё вокруг него, запоминаем, какой он.
    pub(super) fn watch_flight(&mut self, world: &GameWorld) {
        if self.is_brief {
            return;
        }
        let flies = world.voyage.flight.is_some();
        let trail = self.trail(world);
        if flies && trail.land.is_none() {
            trail.land = Some(world.landscape());
        } else if !flies && trail.land.take().is_some() {
            trail.is_torn = true;
        }
    }

    /// Прошла секунда. `is_walked` — за неё он шёл, а не перенёсся. В комнате и в полёте на карте его нет.
    pub(super) fn watch_path(&mut self, world: &GameWorld, is_walked: bool) {
        if self.is_brief {
            return;
        }
        let trail = self.trail(world);
        trail.is_torn |= !is_walked;
        let hero = &world.hero;
        let is_off = hero.indoors || hero.is_dead() || world.is_in_flight();
        if is_off || trail.steps.len() >= MOST {
            return;
        }
        let cell = spot(world);
        if trail.is_torn || trail.steps.last().is_none_or(|step| step.0 != cell) {
            trail.steps.push((cell, !take(&mut trail.is_torn)));
        }
    }

    /// Здесь что-то случилось. Погибший очнётся в другом месте.
    pub(super) fn mark(&mut self, world: &GameWorld, mark: Mark) {
        if self.is_brief {
            return;
        }
        let trail = self.trail(world);
        trail.is_torn |= mark == Mark::Died;
        trail.marks.push((spot(world), mark));
    }

    /// Карты всех краёв, где котик побывал, первая — откуда начал.
    pub fn charts(&self, world: &GameWorld) -> Vec<Chart> {
        let (here, now) = (world.harbour(), world.landscape());
        let charts = self.trails.iter().filter_map(|trail| {
            let now = (trail.port == here).then_some(&now);
            let file = trail.draw(trail.land.as_ref().or(now)?)?;
            let place = trail.place.clone();
            Some(Chart { place, file })
        });
        charts.collect()
    }
}
