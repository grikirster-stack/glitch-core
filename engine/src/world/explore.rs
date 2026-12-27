//! Что герой разведал: круг вокруг него, луч фонарика, вид с макушки Большого дерева
//! (`World._explore_tick` и соседи). Открытое остаётся на карте навсегда, прячет остальное
//! [`Fog`](crate::fog::Fog).

use super::{index, GameWorld};
use crate::{
    body::cell_of,
    catalog::{
        balance::{
            FLASHLIGHT_HALF_ANGLE, FLASHLIGHT_REACH, FOG_RADIUS, FOG_RADIUS_SURFACE,
            FOG_SURFACE_DEPTH,
        },
        Item,
    },
    math::{sin, sqrt},
    state::State,
    terrain::{HEIGHT, WIDTH},
    worldgen::{yard, Area, Cell},
};
use alloc::{boxed::Box, vec, vec::Vec};
use core::f64::consts::FRAC_PI_2;

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;

/// Столбцы двора от лагеря: открыты с самого начала, всегда на виду и видны с макушки.
const YARD_OPEN: i32 = 48;
const YARD_LIT: i32 = 24;
const VIEW: i32 = 110;
/// Рядов неба над кроной и над макушкой.
const SKY: i32 = 10;
/// Рядов под травой, которые открываются вместе с ней.
const GROUND: i32 = 2;
/// Небо над крышами города, рядов от самой высокой улицы.
const CITY_SKY: i32 = 46;

/// Где герой уже осмотрелся.
#[derive(Default, State)]
pub(super) struct Scout {
    cell: Option<(i32, i32)>,
    /// Откуда и куда светил фонарик.
    beam: Option<(i32, i32, i32)>,
    /// С макушки уже смотрели, второй раз за игру карта не открывается.
    viewed: bool,
}

fn underground(surface: &[u8; WIDTH], (x, y): (i32, i32)) -> bool {
    y > i32::from(surface[x.clamp(0, W - 1) as usize]) + FOG_SURFACE_DEPTH
}

/// «Ночные глаза» расширяют круг только под землёй.
pub fn radius_at(surface: &[u8; WIDTH], cell: (i32, i32), bonus: i32) -> i32 {
    if underground(surface, cell) {
        FOG_RADIUS + bonus
    } else {
        FOG_RADIUS_SURFACE
    }
}

fn direction(surface: &[u8; WIDTH], cell: (i32, i32), facing: i32) -> Option<i32> {
    underground(surface, cell).then_some(if facing < 0 { -1 } else { 1 })
}

fn reveal(mask: &mut [u8], x: i32, y: i32) -> Option<usize> {
    if !(0..W).contains(&x) || !(0..H).contains(&y) {
        return None;
    }
    let i = index(Cell { x, y });
    (core::mem::replace(&mut mask[i], 1) == 0).then_some(i)
}

fn circle((x, y): (i32, i32), radius: i32, mut open: impl FnMut(i32, i32)) {
    let (x, y, r) = (i64::from(x), i64::from(y), i64::from(radius));
    for row in (y - r).max(0)..=(y + r).min(i64::from(H - 1)) {
        // Целый квадрат расстояния <= (r + 0.5)² равносилен <= r * (r + 1).
        let dy = row - y;
        let half = (r * (r + 1) - dy * dy).isqrt();
        for col in (x - half).max(0)..=(x + half).min(i64::from(W - 1)) {
            open(col as i32, row as i32);
        }
    }
}

impl Scout {
    /// Луч идёт раньше круга. При повороте на месте круг не меняется.
    fn visit(
        &mut self,
        cell: (i32, i32),
        radius: i32,
        beam: Option<i32>,
        mut open: impl FnMut(i32, i32),
    ) -> bool {
        self.shine(cell, beam, &mut open);
        if self.cell.replace(cell) == Some(cell) {
            return false;
        }
        circle(cell, radius, open);
        true
    }

    fn shine(&mut self, (x, y): (i32, i32), beam: Option<i32>, mut open: impl FnMut(i32, i32)) {
        let key = beam.map(|side| (x, y, side));
        if self.beam == key {
            return;
        }
        self.beam = key;
        let Some(side) = beam else { return };
        const REACH: i32 = FLASHLIGHT_REACH;
        let edge = sin(FRAC_PI_2 - FLASHLIGHT_HALF_ANGLE.to_radians());
        for dy in -REACH..=REACH {
            for dx in -REACH..=REACH {
                let far = dx * dx + dy * dy;
                let along = f64::from(dx * side) / sqrt(f64::from(far.max(1)));
                if far <= REACH * REACH + REACH && (far == 0 || along >= edge) {
                    open(x.saturating_add(dx), y.saturating_add(dy));
                }
            }
        }
    }
}

/// Отдельная разведка в атласе. Список изменений нужен миникарте и сверке с Godot.
/// В самом мире те же круг и луч пишут прямо в карту без промежуточного списка.
pub struct Survey {
    scout: Scout,
    mask: Box<[u8]>,
    total: usize,
    opened: Vec<usize>,
}

impl Default for Survey {
    fn default() -> Self {
        Self {
            scout: Scout::default(),
            mask: vec![0; WIDTH * HEIGHT].into_boxed_slice(),
            total: 0,
            opened: Vec::new(),
        }
    }
}

impl Survey {
    pub fn mask(&self) -> &[u8] {
        &self.mask
    }
    pub fn total(&self) -> usize {
        self.total
    }
    pub fn beam_direction(&self) -> Option<i32> {
        self.scout.beam.map(|(_, _, side)| side)
    }

    /// Новые клетки последнего действия в порядке открытия, как в World.explore_new.
    pub fn opened(&self) -> &[usize] {
        &self.opened
    }

    /// Область изменений для перерисовки миникарты.
    pub fn bounds(&self) -> Option<Area> {
        let &first = self.opened.first()?;
        let (mut x, mut y) = (first % WIDTH, first / WIDTH);
        let (mut right, mut bottom) = (x, y);
        for &i in &self.opened {
            x = x.min(i % WIDTH);
            y = y.min(i / WIDTH);
            right = right.max(i % WIDTH);
            bottom = bottom.max(i / WIDTH);
        }
        Some(Area {
            x: x as i32,
            y: y as i32,
            w: (right - x + 1) as i32,
            h: (bottom - y + 1) as i32,
        })
    }

    fn record(&mut self) -> (&mut Scout, impl FnMut(i32, i32) + '_) {
        let Self {
            scout,
            mask,
            opened,
            total,
        } = self;
        opened.clear();
        (scout, move |x, y| {
            if let Some(i) = reveal(mask, x, y) {
                opened.push(i);
                *total += 1;
            }
        })
    }

    pub fn visit(&mut self, surface: &[u8; WIDTH], cell: (i32, i32), facing: i32) {
        let radius = radius_at(surface, cell, 0);
        let beam = direction(surface, cell, facing);
        let (scout, open) = self.record();
        scout.visit(cell, radius, beam, open);
    }

    pub fn beam_tick(&mut self, surface: &[u8; WIDTH], cell: (i32, i32), facing: i32) {
        let beam = direction(surface, cell, facing);
        let (scout, open) = self.record();
        scout.shine(cell, beam, open);
    }

    pub fn reveal_around(&mut self, cell: (i32, i32), radius: u16) {
        let (_, open) = self.record();
        circle(cell, i32::from(radius), open);
    }

    /// Белый маяк открывает только переданные клетки, а не круг вокруг себя.
    pub fn reveal_cells(&mut self, cells: &[(i32, i32)]) {
        let (_, mut open) = self.record();
        for &(x, y) in cells {
            open(x, y);
        }
    }
}

impl GameWorld {
    pub(super) fn explore(&mut self) {
        self.vista = false;
        let cell = cell_of(self.hero.position);
        let radius = self.sight();
        let beam = self.flashlight();
        let moved = self.scout.visit(cell, radius, beam, |x, y| {
            reveal(&mut self.explored, x, y);
        });
        if moved {
            self.look_from_the_top(cell.0, cell.1);
        }
    }

    /// Котик глубоко под землёй: дневной свет туда не доходит.
    pub fn is_underground(&self) -> bool {
        underground(&self.land.surface, cell_of(self.hero.position))
    }

    pub fn sight(&self) -> i32 {
        radius_at(
            &self.land.surface,
            cell_of(self.hero.position),
            self.traits.sight,
        )
    }

    pub fn flashlight(&self) -> Option<i32> {
        if self.hero.nap.is_some() || self.bag.selected_stack().item != Item::FLASHLIGHT {
            return None;
        }
        direction(
            &self.land.surface,
            cell_of(self.hero.position),
            self.hero.facing,
        )
    }

    /// Видна ли клетка в тумане.
    pub(super) fn is_uncovered(&self, Cell { x, y }: Cell) -> bool {
        let cell = super::inside(x.into(), y.into());
        cell.is_some_and(|cell| self.explored[super::index(cell)] != 0)
    }

    /// Открыть одну клетку. `false` — она уже видна.
    pub(super) fn uncover(&mut self, Cell { x, y }: Cell) -> bool {
        reveal(&mut self.explored, x, y).is_some()
    }

    pub(super) fn reveal_around(&mut self, x: i32, y: i32, radius: i32) {
        circle((x, y), radius, |x, y| {
            reveal(&mut self.explored, x, y);
        });
    }

    /// Макушка Большого дерева: с неё видно полосу земли в обе стороны (`World.yard_view`).
    fn look_from_the_top(&mut self, x: i32, y: i32) {
        let camp = self.land.camp;
        if self.scout.viewed || !yard::top(camp).contains(x, y) || !self.yard_stands() {
            return;
        }
        self.scout.viewed = true;
        let sky = (camp.y - yard::HEIGHT - SKY).max(1);
        for x in (camp.x - VIEW).max(1)..(camp.x + VIEW + 1).min(W - 1) {
            let ground = i32::from(self.land.surface[x as usize]) + GROUND + 2;
            for y in sky..ground.min(H - 1) {
                self.vista |= reveal(&mut self.explored, x, y).is_some();
            }
        }
    }

    /// Что видно в самом начале новой игры: круг у лагеря, двор или середина города.
    pub(super) fn reveal_start(&mut self) {
        let (x, y) = cell_of(self.spawn);
        let radius = radius_at(&self.land.surface, (x, y), 0);
        self.reveal_around(x, y, radius);
        let middle = self.city_middle().unwrap_or(W / 2);
        let city = (middle.min(W / 2) - YARD_OPEN, middle.max(W / 2) + YARD_OPEN);
        for area in [self.yard_area(YARD_OPEN), self.city_area(city)] {
            let Some(area) = area else { continue };
            for x in area.x..area.x + area.w {
                let ground = i32::from(self.land.surface[x as usize]) + GROUND + 1;
                for y in area.y..ground.min(area.y + area.h) {
                    reveal(&mut self.explored, x, y);
                }
            }
        }
    }

    /// Дом на виду всегда: двор с лагерем или улицы города. Здесь туман ничего не темнит.
    pub fn home(&self) -> Option<Area> {
        let city = self.land.city.as_ref().map(|city| city.span);
        let yard = self.yard_area(YARD_LIT);
        yard.or_else(|| self.city_area(city?))
    }

    /// Двор от неба над кроной до пары рядов под самой низкой травой.
    fn yard_area(&self, reach: i32) -> Option<Area> {
        let camp = self.land.camp;
        let span = ((camp.x - reach).max(0), (camp.x + reach).min(W - 1));
        let crown = camp.y - (yard::HEIGHT - 1);
        let (_, low) = self.streets(span);
        self.yard_stands()
            .then(|| area(span, crown - SKY, low.max(camp.y)))
    }

    /// Город в этих столбцах от неба над крышами до пары рядов под улицей.
    fn city_area(&self, (from, to): (i32, i32)) -> Option<Area> {
        let city = self.land.city.as_ref()?.span;
        let span = (from.max(city.0), to.min(city.1));
        let (high, low) = self.streets(span);
        (span.0 <= span.1).then(|| area(span, high - CITY_SKY, low))
    }

    /// Самый высокий и самый низкий ряд земли в столбцах.
    fn streets(&self, (from, to): (i32, i32)) -> (i32, i32) {
        let rows = (from..=to).map(|x| i32::from(self.land.surface[x as usize]));
        rows.fold((H, 0), |(high, low), row| (high.min(row), low.max(row)))
    }

    /// Столбец между ратушей и пекарней: туда смотрит камера после посадки.
    fn city_middle(&self) -> Option<i32> {
        let city = self.land.city.as_ref()?;
        let middle = |house: usize| {
            let lot = &self.land.houses[house];
            lot.cell.x * 16 + lot.house.cols * 8
        };
        Some((middle(city.hall?) + middle(city.bakery?) + 1) / 2 / 16)
    }
}

fn area((from, to): (i32, i32), top: i32, low: i32) -> Area {
    let (top, bottom) = (top.max(0), (low + GROUND).min(H - 1));
    Area {
        x: from,
        y: top,
        w: to - from + 1,
        h: bottom - top + 1,
    }
}
