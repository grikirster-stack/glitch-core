//! Комната, в которую входит котик: у неё своя карта поверх мира, свои стены, дверь и вещи
//! (scripts/entities/house_interior.gd). Чем обставлен домик, решает [`plan`], а кабина котолёта
//! (scripts/entities/rocket_cabin.gd) у всех одна.

mod plan;

pub(crate) use plan::{home_shop, Trade};

use crate::{
    body::{Moved, TILE},
    canvas::Rect,
    math::{floor, Vec2},
    state::State,
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};
use core::ops::RangeInclusive;

/// Клеток от пола до пола. Комната ниже на одну: это перекрытие.
pub(crate) const STOREY: i32 = 5;
/// Ближе стольких пикселей до вещи и до двери достаёт E. Вещь шире клетки достают дальше.
const REACH: f64 = 20.0;
const WIDER: f64 = 8.0;
const DOOR_REACH: f64 = 18.0;
/// На столько середина котика выше пола.
const STANDS: f64 = 11.0;
/// Зазор между телом и стеной, в которую оно упёрлось.
const GAP: f64 = 0.01;
/// Ноги над люком не выше этого встают на него.
const HOLDS: f64 = 3.0;

/// Клетка карты.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Spot {
    Air,
    Wall,
    Ladder,
    /// Люк в перекрытии: пол для того, кто не лезет сквозь него.
    Hatch,
    /// Мимо дома: над крышей нижнего этажа. Твёрдая, как стена, но там ничего нет.
    Void,
}

/// Прилавок лавки.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Shop {
    Fish,
    Green,
    Toys,
    Pie,
    /// Лавка курорта у кузнеца в Снегу.
    Snow,
    /// Лавка разведчика в Мурграде.
    Home,
}

/// Вещь комнаты, у которой есть дело для E.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Fixture {
    // Кабина котолёта: кресло, карта Мурры, бак, красная кнопка и ящик с грузом для соседнего мира.
    Seat,
    Map,
    Gauge,
    Button,
    Hold,
    // Есть почти в каждом домике.
    Bed,
    Bowl,
    /// Подушка, под которой спрятаны рыбки.
    Secret,
    Shelf,
    // У каждого хозяина своё.
    Chair,
    Yarn,
    Anvil,
    Forge,
    Chest,
    Easel,
    Pots,
    Console,
    Chart,
    Backpack,
    Telescope,
    Globe,
    // У каждого края своё.
    Stove,
    Picks,
    Fan,
    LavaLamp,
    Glowcaps,
    Clock,
    Picture,
    // Город котиков: лавки, банк, пекарня и ратуша.
    Counter(Shop),
    Aquarium,
    Barrel,
    Crates,
    Teller,
    Safe,
    Coins,
    ToyShelf,
    Oven,
    Flour,
    Desk,
    Board,
    Flagpole,
    Gears,
}

impl Fixture {
    /// На сколько точек выше лапок котика видно то, что в кабине трогают: сама красная кнопка — не тумба под ней.
    pub fn up(self) -> f64 {
        match self {
            Self::Seat => 12.0,
            Self::Map => 30.0,
            Self::Button => 20.0,
            Self::Hold => 14.0,
            _ => 0.0,
        }
    }
}

/// Что и где стоит: левый столбец, ширина в клетках и этаж, считая с нуля.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Thing {
    pub kind: Fixture,
    pub column: i32,
    pub width: i32,
    pub floor: i32,
}

/// Вещи кабины и столбцы, в которых они стоят.
const CABIN: [(Fixture, i32); 7] = [
    (Fixture::Seat, 4),
    (Fixture::Seat, 5),
    (Fixture::Seat, 6),
    (Fixture::Seat, 7),
    (Fixture::Map, 8),
    (Fixture::Gauge, 9),
    (Fixture::Button, 10),
];
/// Трюм — слева от дверцы: в углу он не мешает ни креслам, ни выходу.
const HOLD: (Fixture, i32) = (Fixture::Hold, 1);

#[derive(Clone, Debug, State)]
pub struct Room {
    /// Левый край карты и пол первого этажа, пиксели мира. Под полом — ещё один ряд, это нижняя стена.
    pub corner: Vec2,
    /// Клеток в карте вместе со стенами.
    pub columns: i32,
    pub rows: i32,
    /// Столбец двери.
    pub door: i32,
    /// Столбец лесенки, одной на все этажи.
    pub ladder: Option<i32>,
    /// Свободные столбцы каждого этажа, снизу вверх. Правый край не входит.
    pub spans: Vec<(i32, i32)>,
    /// Кладовка за аркой, такие же столбцы первого этажа.
    pub store: Option<(i32, i32)>,
    pub things: Vec<Thing>,
    /// Окна на задней стене, от угла комнаты.
    pub windows: Vec<Rect>,
    /// Столбец, где стоит хозяин.
    pub host: i32,
    cells: Vec<Spot>,
}

/// Клетки, которые задевает отрезок. Касание не в счёт.
fn covered(from: f32, size: f32) -> RangeInclusive<i32> {
    floor(f64::from(from) / TILE)..=floor((f64::from(from + size) - 0.001) / TILE)
}

/// Клетка под этой точкой.
fn cell(at: f64) -> i32 {
    floor(at / TILE)
}

impl Room {
    /// Пустая карта с внешними стенами.
    fn new(corner: Vec2, columns: i32, storeys: i32, door: i32) -> Self {
        let rows = 1 + storeys * STOREY;
        let mut room = Self {
            corner,
            columns,
            rows,
            door,
            ladder: None,
            spans: vec![(1, columns - 1); storeys as usize],
            store: None,
            things: Vec::new(),
            windows: Vec::new(),
            host: 0,
            cells: vec![Spot::Air; (columns * rows) as usize],
        };
        for row in 1 - rows..=0 {
            for column in 0..columns {
                let edge = column == 0 || column == columns - 1;
                if edge || row == 1 - rows || row == 0 {
                    room.put(column, row, Spot::Wall);
                }
            }
        }
        room
    }

    /// Кабина котолёта, который стоит в этой клетке. Дверь в ней там же, где дверца снаружи. Трюм есть, только где
    /// летают в соседние миры.
    pub fn cabin(Cell { x, y }: Cell, has_hold: bool) -> Self {
        const DOOR: i32 = 2;
        let edge = |cell: i32| f64::from(cell) * TILE;
        let hold = has_hold.then_some(HOLD);
        let things = CABIN.into_iter().chain(hold).map(|(kind, column)| Thing {
            kind,
            column,
            width: 1,
            floor: 0,
        });
        Self {
            things: things.collect(),
            ..Self::new(Vec2::new(edge(x - DOOR), edge(y + 1)), 12, 1, DOOR)
        }
    }

    fn index(&self, column: i32, row: i32) -> Option<usize> {
        let inside = (0..self.columns).contains(&column) && (1 - self.rows..=0).contains(&row);
        inside.then(|| ((row + self.rows - 1) * self.columns + column) as usize)
    }

    fn put(&mut self, column: i32, row: i32, spot: Spot) {
        if let Some(i) = self.index(column, row) {
            self.cells[i] = spot;
        }
    }

    /// Клетка карты. Ряд 0 — под полом, выше него ряды отрицательные. За краем карты стена.
    pub fn spot(&self, column: i32, row: i32) -> Spot {
        self.index(column, row)
            .map_or(Spot::Wall, |i| self.cells[i])
    }

    /// Ряд перекрытия под этажом.
    pub(crate) fn slab(floor: i32) -> i32 {
        -floor * STOREY
    }

    /// Упёрлось бы в стену тело, у которого здесь левый верхний угол. Отсчёт — от угла комнаты.
    fn blocks(&self, corner: Vec2, size: Vec2) -> bool {
        let solid = |spot: Spot| matches!(spot, Spot::Wall | Spot::Void);
        let mut rows = covered(corner.y, size.y);
        rows.any(|row| covered(corner.x, size.x).any(|column| solid(self.spot(column, row))))
    }

    /// Встали бы ноги на люк: до хода они были не ниже его верха.
    fn lands(&self, p: Vec2, half: Vec2, before: f64) -> bool {
        let row = cell(p.y() + half.y() - 0.001);
        if before > f64::from(row) * TILE + 0.5 {
            return false;
        }
        let mut under = cell(p.x() - half.x())..=cell(p.x() + half.x() - 0.001);
        under.any(|column| self.spot(column, row) == Spot::Hatch)
    }

    /// Ход тела: сначала вбок, потом по высоте (`move_body`). `through` — сквозь люк.
    pub fn move_body(&self, from: Vec2, motion: Vec2, size: Vec2, through: bool) -> Moved {
        let half = size * 0.5;
        let edge = |at: f64| f64::from(floor(at / TILE)) * TILE;
        let mut moved = Moved::default();
        let mut p = from - self.corner;
        if motion.x != 0.0 {
            p.x += motion.x;
            if self.blocks(p - half, size) {
                moved.hit_x = true;
                p.x = if motion.x > 0.0 {
                    edge(p.x() + half.x()) - half.x() - GAP
                } else {
                    edge(p.x() - half.x()) + TILE + half.x() + GAP
                } as f32;
            }
        }
        if motion.y != 0.0 {
            let before = p.y() + half.y();
            p.y += motion.y;
            let lands = motion.y > 0.0 && !through && self.lands(p, half, before);
            if self.blocks(p - half, size) || lands {
                moved.hit_y = true;
                moved.on_ground = motion.y > 0.0;
                p.y = if motion.y > 0.0 {
                    edge(p.y() + half.y()) - half.y() - GAP
                } else {
                    edge(p.y() - half.y()) + TILE + half.y() + GAP
                } as f32;
            }
        }
        moved.position = p + self.corner;
        moved
    }

    // ------------------------------------------------------------------ ЛЕСЕНКА

    /// Середина лесенки, которой касается тело такой высоты.
    pub(crate) fn ladder_at(&self, at: Vec2, tall: f64) -> Option<f64> {
        let p = at - self.corner;
        let mut rows = cell(p.y() - tall * 0.5)..=cell(p.y() + tall * 0.5 + 1.0);
        let rung = |row| matches!(self.spot(cell(p.x()), row), Spot::Ladder | Spot::Hatch);
        let ladder = self.ladder.filter(|_| rows.any(rung))?;
        Some(self.corner.x() + (f64::from(ladder) + 0.5) * TILE)
    }

    /// Ноги тела над самым полом, люком или землёй: отпустишь лесенку — встанешь на него.
    pub(crate) fn over_floor(&self, at: Vec2, tall: f64) -> bool {
        let p = at - self.corner;
        let feet = p.y() + tall * 0.5;
        let row = cell(feet + HOLDS);
        let floor = matches!(self.spot(cell(p.x()), row), Spot::Hatch | Spot::Wall);
        floor && feet <= f64::from(row) * TILE + 0.5
    }

    /// Ноги тела в верхней половине люка: котик долезает до пола сам.
    pub(crate) fn in_hatch(&self, at: Vec2, tall: f64) -> bool {
        let p = at - self.corner;
        let feet = p.y() + tall * 0.5;
        let row = cell(feet);
        let depth = feet - f64::from(row) * TILE;
        depth > 0.5 && depth <= TILE * 0.5 && self.spot(cell(p.x()), row) == Spot::Hatch
    }

    // ------------------------------------------------------------------ ТОЧКИ И E

    fn place(&self, column: i32) -> Vec2 {
        self.corner
            .offset((f64::from(column) + 0.5) * TILE, -STANDS)
    }

    /// Где стоит тот, кто только что вошёл.
    pub fn threshold(&self) -> Vec2 {
        self.place(self.door)
    }

    /// Где стоит хозяин домика.
    pub fn host_place(&self) -> Vec2 {
        self.place(self.host)
    }

    /// Где вещь, от угла комнаты.
    pub fn middle(&self, thing: &Thing) -> Vec2 {
        let across = (f64::from(thing.column) + f64::from(thing.width) * 0.5) * TILE;
        let floor = f64::from(Self::slab(thing.floor)) * TILE;
        Vec2::new(across, floor - STANDS)
    }

    /// Этаж, на котором эта точка.
    fn floor_of(&self, at: Vec2) -> i32 {
        let up = -(at.y() - self.corner.y()) / (f64::from(STOREY) * TILE);
        floor(up).clamp(0, self.spans.len() as i32 - 1)
    }

    /// Далеко ли до вещи, если лапа отсюда до неё достаёт. С другого этажа не достать.
    fn away(&self, at: Vec2, thing: &Thing) -> Option<f64> {
        let away = (self.corner + self.middle(thing)).distance_to(at);
        let reach = REACH + f64::from(thing.width - 1) * WIDER;
        let is_near = away < reach && away < REACH + WIDER;
        (is_near && thing.floor == self.floor_of(at)).then_some(away)
    }

    pub(crate) fn reaches(&self, at: Vec2, thing: &Thing) -> bool {
        self.away(at, thing).is_some()
    }

    /// Вещь, до которой отсюда достаёт E, и где она: ближайшая из всех.
    pub fn thing_near(&self, at: Vec2) -> Option<(Thing, Vec2)> {
        let things = self.things.iter();
        let near = things.filter_map(|thing| Some((self.away(at, thing)?, *thing)));
        let (_, thing) = near.min_by(|(a, _), (b, _)| a.total_cmp(b))?;
        Some((thing, self.corner + self.middle(&thing)))
    }

    /// Первая вещь такого рода и где она.
    pub(crate) fn find(&self, is_wanted: impl Fn(Fixture) -> bool) -> Option<(Thing, Vec2)> {
        let thing = *self.things.iter().find(|thing| is_wanted(thing.kind))?;
        Some((thing, self.corner + self.middle(&thing)))
    }

    /// Вещь комнаты, которая стоит в этой точке.
    pub fn thing_at(&self, at: Vec2) -> Option<&Thing> {
        let is_here = |thing: &&Thing| (self.corner + self.middle(thing)).distance_to(at) < 1.0;
        self.things.iter().find(is_here)
    }

    /// Котик у самой двери.
    pub(crate) fn at_door(&self, at: Vec2) -> bool {
        at.distance_to(self.threshold()) < DOOR_REACH
    }

    /// Отсюда E выпускает наружу: котик у двери, и вещи ближе неё нет.
    pub fn leads_out(&self, at: Vec2) -> bool {
        let away = at.distance_to(self.threshold());
        let thing = self.thing_near(at);
        self.at_door(at) && thing.is_none_or(|(_, place)| away <= place.distance_to(at))
    }
}
