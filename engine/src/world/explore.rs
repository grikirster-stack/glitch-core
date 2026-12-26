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
    terrain::{HEIGHT, WIDTH},
    worldgen::{yard, Area, Cell},
};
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
#[derive(Default)]
pub(super) struct Scout {
    cell: Option<(i32, i32)>,
    /// Откуда и куда светил фонарик.
    beam: Option<(i32, i32, i32)>,
    /// С макушки уже смотрели, второй раз за игру карта не открывается.
    viewed: bool,
}

impl GameWorld {
    /// Работа есть, только когда герой перешёл в другую клетку или повернул фонарик.
    pub(super) fn explore(&mut self) {
        self.vista = false;
        let (x, y) = cell_of(self.hero.position);
        let beam = self.flashlight().map(|side| (x, y, side));
        if beam != self.scout.beam {
            self.scout.beam = beam;
            if let Some((_, _, side)) = beam {
                self.reveal_beam(x, y, side);
            }
        }
        if self.scout.cell != Some((x, y)) {
            self.scout.cell = Some((x, y));
            self.reveal_around(x, y, self.sight());
            self.look_from_the_top(x, y);
        }
    }

    /// На сколько клеток вокруг себя герой видит. На поверхности дальше, чем под землёй.
    pub fn sight(&self) -> i32 {
        let (x, y) = cell_of(self.hero.position);
        if self.is_underground(x, y) {
            FOG_RADIUS + self.traits.sight
        } else {
            FOG_RADIUS_SURFACE
        }
    }

    /// Куда светит фонарик в лапе: 1 — вправо, −1 — влево. Наверху он ничего не добавляет.
    pub fn flashlight(&self) -> Option<i32> {
        let (x, y) = cell_of(self.hero.position);
        let held = self.bag.selected_stack().item == Item::FLASHLIGHT;
        (held && self.is_underground(x, y)).then_some(self.hero.facing)
    }

    fn is_underground(&self, x: i32, y: i32) -> bool {
        let surface = self.land.surface[x.clamp(0, W - 1) as usize];
        y > i32::from(surface) + FOG_SURFACE_DEPTH
    }

    /// Открывает клетку. `false` — за краем мира или её уже видели.
    fn reveal(&mut self, x: i32, y: i32) -> bool {
        let inside = (0..W).contains(&x) && (0..H).contains(&y);
        inside && core::mem::replace(&mut self.explored[index(Cell { x, y })], 1) == 0
    }

    pub(super) fn reveal_around(&mut self, x: i32, y: i32, radius: i32) {
        for dy in -radius..=radius {
            // Радиус с половиной клетки, чтобы круг не заострялся.
            let half = (radius * radius + radius - dy * dy).isqrt();
            for dx in -half..=half {
                self.reveal(x + dx, y + dy);
            }
        }
    }

    /// Конус фонарика светит и сквозь камень.
    fn reveal_beam(&mut self, x: i32, y: i32, side: i32) {
        const REACH: i32 = FLASHLIGHT_REACH;
        let edge = sin(FRAC_PI_2 - FLASHLIGHT_HALF_ANGLE.to_radians());
        for dy in -REACH..=REACH {
            for dx in -REACH..=REACH {
                let far = dx * dx + dy * dy;
                let along = f64::from(dx * side) / sqrt(f64::from(far.max(1)));
                if far <= REACH * REACH + REACH && (far == 0 || along >= edge) {
                    self.reveal(x + dx, y + dy);
                }
            }
        }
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
                self.vista |= self.reveal(x, y);
            }
        }
    }

    /// Что видно в самом начале новой игры: круг у лагеря, двор или середина города.
    pub(super) fn reveal_start(&mut self) {
        let (x, y) = cell_of(self.spawn);
        let radius = if self.is_underground(x, y) {
            FOG_RADIUS
        } else {
            FOG_RADIUS_SURFACE
        };
        self.reveal_around(x, y, radius);
        let middle = self.city_middle().unwrap_or(W / 2);
        let city = (middle.min(W / 2) - YARD_OPEN, middle.max(W / 2) + YARD_OPEN);
        for area in [self.yard_area(YARD_OPEN), self.city_area(city)] {
            let Some(area) = area else { continue };
            for x in area.x..area.x + area.w {
                let ground = i32::from(self.land.surface[x as usize]) + GROUND + 1;
                for y in area.y..ground.min(area.y + area.h) {
                    self.reveal(x, y);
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
