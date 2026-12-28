//! Схемы на лучах из тетради (scripts/ui/scheme_book.gd, docs/logic.md): блоки на клетках, лучи между ними и
//! шаги словами. Готовые страницы — в `pages.rs`.
//!
//! Строят по призраку: схема встаёт рядом с котиком и ведёт его лапу (world/ghost.rs).

mod code;
pub mod kit;
pub mod mine;
mod pages;
mod store;
mod tame;

pub use code::PREFIX;
pub use pages::PAGES;
pub use store::TITLE;
pub use tame::{blocks, plain_title};
pub(crate) use {
    code::is_logic,
    store::{CELLS, RAYS},
    tame::{auto_line, NOTES, SENSES, STEPS as AUTO_STEPS},
};

use crate::{
    catalog::{Catalog, Item, Machine, Place},
    state::State,
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

/// Готовая страница тетради.
pub struct Page {
    pub title: &'static str,
    /// Что схема делает.
    pub line: &'static str,
    /// Столбец, ряд, блок, подпись, положение и режим, как в [`Part`].
    pub parts: &'static [(i32, i32, Item, &'static str, i64, i64)],
    /// Откуда и докуда идёт луч и какого он цвета.
    pub beams: &'static [(i32, i32, i32, i32, i64)],
    pub steps: &'static [&'static str],
    /// Её просит собрать Звездочёт.
    pub is_quest: bool,
}

impl Page {
    pub fn scheme(&self) -> Scheme {
        let part = |&(x, y, item, tag, dir, mode): &(_, _, _, &str, _, _)| Part {
            x,
            y,
            item,
            tag: tag.into(),
            dir,
            mode,
        };
        let ray = |&(x, y, to_x, to_y, color): &(_, _, _, _, i64)| Ray {
            from: (x, y),
            to: (to_x, to_y),
            color: color as u8,
        };
        Scheme {
            title: self.title.into(),
            line: self.line.into(),
            parts: self.parts.iter().map(part).collect(),
            beams: self.beams.iter().map(ray).collect(),
            steps: self.steps.iter().map(|&step| step.into()).collect(),
            by: String::new(),
        }
    }
}

/// Схема. Нижний ряд — пол, на котором стоит котик.
#[derive(Clone, Debug, Default, Eq, PartialEq, State)]
pub struct Scheme {
    pub title: String,
    pub line: String,
    pub parts: Vec<Part>,
    pub beams: Vec<Ray>,
    pub steps: Vec<String>,
    /// Кто её построил. У готовых страниц пусто.
    pub by: String,
}

/// Какую схему строить: страницу тетради или свою — её у друзей ещё нет.
#[derive(Clone, Debug, PartialEq, State)]
pub enum Draft {
    Page(usize),
    Own(Scheme),
}

/// Блок схемы.
#[derive(Clone, Debug, Eq, PartialEq, State)]
pub struct Part {
    /// Столбец и ряд от левого верхнего угла, ряды идут вниз.
    pub x: i32,
    pub y: i32,
    pub item: Item,
    /// Подпись клетки в тетради: режим, нота, секунды.
    pub tag: String,
    /// Положение постройки и её режим: цвет огонька, «ДА» у заслонки, веса нейрона ([`pack_neuron`]). `-1` —
    /// как встанет.
    pub dir: i64,
    pub mode: i64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Ray {
    pub from: (i32, i32),
    pub to: (i32, i32),
    pub color: u8,
}

/// Чем блок схемы станет в мире.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Block {
    Machine(Machine),
    /// Дверь на луче — не постройка, а клетка мира.
    Door,
}

impl Block {
    /// `None` — такое не ставят: это яблоко из «Автомата с угощением».
    pub fn of(catalog: &Catalog, item: Item) -> Option<Self> {
        match catalog.item(item).place {
            Place::Machine(kind) => Some(Self::Machine(kind)),
            _ => (item == Item::LIGHT_DOOR).then_some(Self::Door),
        }
    }
}

/// Как схему повернуть, чтобы пристроить к своей постройке (`GhostPlan.Turn`).
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Pose {
    AsDrawn,
    /// Зеркально, влево-вправо.
    Mirrored,
    /// Вверх ногами.
    Upended,
    /// Набок, лучом сверху вниз.
    Sideways,
}

impl Pose {
    pub const ALL: [Self; 4] = [Self::AsDrawn, Self::Mirrored, Self::Upended, Self::Sideways];

    /// Куда теперь смотрит сторона: 0 вправо, 1 вниз, 2 влево, 3 вверх, дальше диагонали.
    fn side(self, side: usize) -> usize {
        match self {
            Self::AsDrawn => side,
            Self::Mirrored => [2, 1, 0, 3, 5, 4, 7, 6][side],
            Self::Upended => [0, 3, 2, 1, 7, 6, 5, 4][side],
            Self::Sideways => [1, 2, 3, 0, 5, 6, 7, 4][side],
        }
    }

    /// Можно ли так повернуть постройку: экран стал бы нечитаемым, а лента заводного котика вверх ногами
    /// не ходит.
    fn suits(self, kind: Machine) -> bool {
        match self {
            Self::AsDrawn => true,
            Self::Mirrored => kind != Machine::Screen,
            Self::Upended => !matches!(kind, Machine::Screen | Machine::Clockwork),
            Self::Sideways => {
                !matches!(kind, Machine::Screen | Machine::Clockwork | Machine::Mirror)
            }
        }
    }

    /// Положение постройки после поворота.
    fn turn(self, kind: Machine, dir: i64) -> i64 {
        match kind {
            // Это настройка, а не сторона: нота, секунды, режим датчика.
            Machine::Sensor
            | Machine::Piano
            | Machine::Counter
            | Machine::Delay
            | Machine::Blinker
            | Machine::RequestBox
            | Machine::SkiRental => dir,
            // Положения идут парами: соседнее — зеркальное.
            Machine::Mirror | Machine::Goal | Machine::Hoop | Machine::Clockwork => dir ^ 1,
            _ => self.side(dir as usize & 7) as i64,
        }
    }
}

impl Scheme {
    /// Сколько в схеме столбцов и рядов.
    pub fn size(&self) -> (i32, i32) {
        let size = self
            .parts
            .iter()
            .fold((0, 0), |(x, y), part| (part.x.max(x), part.y.max(y)));
        (size.0 + 1, size.1 + 1)
    }

    /// Какие блоки ей нужны и сколько, в том порядке, в каком они стоят на чертеже.
    pub fn needs(&self, catalog: &Catalog) -> Vec<(Item, u32)> {
        let mut needs: Vec<(Item, u32)> = Vec::new();
        for part in &self.parts {
            if Block::of(catalog, part.item).is_none() {
                continue;
            }
            match needs.iter_mut().find(|(item, _)| *item == part.item) {
                Some((_, count)) => *count += 1,
                None => needs.push((part.item, 1)),
            }
        }
        needs
    }

    /// Клетка чертежа в мире, если левый нижний угол схемы — в клетке `corner`.
    pub fn cell(&self, corner: Cell, (x, y): (i32, i32)) -> Cell {
        let (_, rows) = self.size();
        Cell {
            x: corner.x + x,
            y: corner.y + y + 1 - rows,
        }
    }

    /// Все её блоки на своих местах в мире.
    pub fn laid(&self, corner: Cell) -> impl Iterator<Item = (Cell, &Part)> {
        let top = self.cell(corner, (0, 0));
        self.parts.iter().map(move |part| {
            let (x, y) = (top.x + part.x, top.y + part.y);
            (Cell { x, y }, part)
        })
    }

    /// Схема, повёрнутая так. `None` — нельзя.
    pub fn posed(&self, catalog: &Catalog, pose: Pose) -> Option<Self> {
        if pose == Pose::AsDrawn {
            return Some(self.clone());
        }
        let (cols, rows) = self.size();
        let (right, bottom) = (cols - 1, rows - 1);
        // Пустые ряды сверху остаются сверху: переворачивается сама схема, а не место над ней.
        let top = self.parts.iter().map(|part| part.y).min().unwrap_or(bottom);
        let is_flat = match pose {
            Pose::Upended => bottom == top,
            // Набок ложится только схема в один ряд.
            Pose::Sideways => bottom > 0,
            _ => false,
        };
        if is_flat {
            return None;
        }
        let turn = |(x, y): (i32, i32)| match pose {
            Pose::AsDrawn => (x, y),
            Pose::Mirrored => (right - x, y),
            Pose::Upended => (x, bottom + top - y),
            Pose::Sideways => (0, x),
        };
        let mut parts = Vec::with_capacity(self.parts.len());
        for part in &self.parts {
            let mut part = part.clone();
            (part.x, part.y) = turn((part.x, part.y));
            let kind = match Block::of(catalog, part.item) {
                Some(Block::Machine(kind)) => Some(kind),
                _ => None,
            };
            if !kind.is_none_or(|kind| pose.suits(kind)) {
                return None;
            }
            if let (Some(Machine::Neuron), Some((old, threshold))) =
                (kind, unpack_neuron(part.mode))
            {
                let mut weights = old;
                for (side, weight) in old.into_iter().enumerate() {
                    weights[pose.side(side)] = weight;
                }
                part.mode = pack_neuron(weights, threshold);
            }
            if let (Some(kind), 0..) = (kind, part.dir) {
                part.dir = pose.turn(kind, part.dir);
            }
            parts.push(part);
        }
        let beams = self.beams.iter().map(|ray| Ray {
            from: turn(ray.from),
            to: turn(ray.to),
            ..*ray
        });
        Some(Self {
            parts,
            beams: beams.collect(),
            ..self.clone()
        })
    }
}

/// Веса и порог нейрона одним числом (`Neuron.pack`): так схема уносит то, чему его выучили.
const NEURON: i64 = 1 << 20;
const LEAST: i64 = -5;

pub const fn pack_neuron([right, down, left, up]: [i8; 4], threshold: i8) -> i64 {
    const fn bits(value: i8) -> i64 {
        value as i64 - LEAST
    }
    let weights = bits(right) | bits(down) << 4 | bits(left) << 8 | bits(up) << 12;
    NEURON | bits(threshold) << 16 | weights
}

/// `None` — это не нейрон.
pub fn unpack_neuron(mode: i64) -> Option<([i8; 4], i8)> {
    let bits = |place: i64| (mode >> place & 15) + LEAST;
    let weights = [0, 4, 8, 12].map(|place| bits(place).clamp(LEAST, 5) as i8);
    let threshold = bits(16).clamp(LEAST, 9) as i8;
    (NEURON..NEURON << 1)
        .contains(&mode)
        .then_some((weights, threshold))
}

/// Что на световом экране: в `dir` — верхние четыре строки точек, в `mode` — остальные, цвет и алфавит
/// (`LightScreen.pack_top`, `pack_rest`).
const SCREEN: i64 = 1 << 40;

pub fn pack_screen(dots: [u8; 8], color: u8, abc: u8) -> (i64, i64) {
    let rows = u64::from_be_bytes(dots) as i64;
    let look = i64::from(abc & 1) << 35 | i64::from(color & 7) << 32;
    (rows >> 32 & ROWS, SCREEN | look | rows & ROWS)
}

/// Точки, цвет и алфавит. `None` — это не экран.
pub fn unpack_screen(dir: i64, mode: i64) -> Option<([u8; 8], u8, u8)> {
    if !(0..=ROWS).contains(&dir) || !(SCREEN..SCREEN << 1).contains(&mode) {
        return None;
    }
    let dots = (dir << 32 | mode & ROWS).to_be_bytes();
    let color = (mode >> 32 & 7).max(1) as u8;
    Some((dots, color, (mode >> 35 & 1) as u8))
}

/// Четыре строки точек.
const ROWS: i64 = 0xFFFF_FFFF;
