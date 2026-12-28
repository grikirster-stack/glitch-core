//! Где руда (scripts/world/ore_goal.gd). Жилу котик уже видел — стрелка к ближайшей. Не видел —
//! с какой глубины она встречается и на какой он сейчас.

use super::middle;
use crate::{
    catalog::{Item, Tile},
    math::Vec2,
    terrain::{HEIGHT, WIDTH},
    world::{dawn, index, GameWorld},
    worldgen::{walled, Area, Cell},
};
use alloc::{format, string::String, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Дальше стольких клеток виденную жилу не вспоминают: проще найти новую.
const SEE: i32 = 32;
/// Секунд на клетку: бегом по траве, вверх шахтой, вниз с киркой.
const RUN: f64 = 0.125;
const UP: f64 = 1.0;
const DIG: f64 = 4.0;
/// Ближе стольких столбцов к дальней жиле стрелка — на неё саму, дальше — на траву над ней.
const OVER: i32 = 8;
/// Дальше стольких столбцов край фундамента не ищут.
const EDGE: i32 = 64;
/// Песок лежит карманами под травой у лагеря, на такой глубине.
const SAND: (i32, i32) = (4, 14);

/// Жила, в которой лежит вещь. `None` — это не руда.
pub(super) fn vein(item: Item) -> Option<Tile> {
    Some(match item {
        Item::COAL => Tile::COAL_ORE,
        Item::COPPER_ORE => Tile::COPPER_ORE,
        Item::IRON_ORE => Tile::IRON_ORE,
        Item::CRYSTAL => Tile::CRYSTAL_ORE,
        Item::SULFUR => Tile::SULFUR_ORE,
        Item::SAND => Tile::SAND,
        _ => return None,
    })
}

/// Почему искать надо там, куда ведёт стрелка.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Lead {
    /// С острова — вниз по лиане.
    Down(Cell),
    Seen(Cell),
    /// Знакомая жила далеко, но до новой копать дольше.
    Known(Cell),
    /// Под лапами фундамент: сначала сойти с него.
    Off(Cell),
    /// Стрелки нет: копать здесь.
    Here,
}

impl GameWorld {
    fn depth(&self, Cell { x, y }: Cell) -> i32 {
        (y - self.land.grass(x)).max(0)
    }

    /// С какой глубины под травой руда встречается в этом столбце.
    pub(super) fn ore_depth(&self, item: Item, x: i32) -> i32 {
        if item == Item::SAND {
            return SAND.0;
        }
        let share = vein(item).map_or(0.0, |vein| dawn::vein_depth(vein.0));
        let deep = share * f64::from(H - self.land.grass(x));
        let whole = deep as i32;
        whole + i32::from(f64::from(whole) < deep)
    }

    /// Открытая туманом жила, до которой можно докопаться.
    fn is_vein(&self, cell: Cell) -> bool {
        self.explored[index(cell)] != 0 && !self.is_protected(cell.x, cell.y)
    }

    /// Ближайшая виденная жила рядом. Та, к которой мешает фундамент Мурграда, не в счёт.
    fn seen_vein(&self, at: Cell, tile: Tile) -> Option<Cell> {
        let around = Area {
            x: at.x - SEE,
            y: at.y - SEE,
            w: 2 * SEE + 1,
            h: 2 * SEE + 1,
        };
        let walls = self.land.protected.iter();
        let walls: Vec<Area> = walls
            .filter(|area| area.intersects(&around))
            .copied()
            .collect();
        let tiles = self.cells.tiles();
        let (left, right) = ((at.x - SEE).max(0), (at.x + SEE + 1).min(W));
        let mut best = None;
        let mut least = SEE * SEE + 1;
        for y in (at.y - SEE).max(0)..(at.y + SEE + 1).min(H) {
            let row = &tiles[(y * W + left) as usize..(y * W + right) as usize];
            for (k, _) in row.iter().enumerate().filter(|(_, &id)| id == tile.0) {
                let cell = Cell {
                    x: left + k as i32,
                    y,
                };
                let away = (cell.x - at.x).pow(2) + (y - at.y).pow(2);
                if away < least && self.is_vein(cell) && !walled(&walls, at, cell) {
                    (best, least) = (Some(cell), away);
                }
            }
        }
        best
    }

    /// Видна ли отсюда жила, в которой лежит вещь.
    pub(super) fn sees_vein(&self, item: Item) -> bool {
        let seen = vein(item).and_then(|tile| self.seen_vein(self.here(), tile));
        seen.is_some()
    }

    /// Виденная жила вдалеке, до которой быстрее дойти, чем докопаться до новой. Мелкую руду
    /// не вспоминают: до неё и так рукой подать.
    fn known_vein(&self, at: Cell, item: Item, tile: Tile) -> Option<Cell> {
        let now = self.depth(at);
        let left = self.ore_depth(item, at.x) - now;
        if item == Item::SAND || left < SEE {
            return None;
        }
        let mut best = None;
        let mut least = f64::from(left) * DIG;
        for (y, row) in (0..).zip(self.cells.tiles().as_chunks::<WIDTH>().0) {
            for (x, _) in (0..).zip(row).filter(|(_, &id)| id == tile.0) {
                let cell = Cell { x, y };
                let time = f64::from((x - at.x).abs()) * RUN
                    + f64::from(now) * UP
                    + f64::from(self.depth(cell)) * DIG;
                if time < least && self.is_vein(cell) && self.is_open_above(cell) {
                    (best, least) = (Some(cell), time);
                }
            }
        }
        best
    }

    /// От травы до клетки нет фундамента: к жиле прокопают прямо сверху.
    fn is_open_above(&self, Cell { x, y }: Cell) -> bool {
        let top = self.land.grass(x);
        self.is_unwalled(x, top.min(y), (y - top).abs() + 1)
    }

    /// Нет ли фундамента в столбце, если смотреть с ряда `y` вниз на столько клеток.
    fn is_unwalled(&self, x: i32, y: i32, h: i32) -> bool {
        let line = Area { x, y, w: 1, h };
        !self
            .land
            .protected
            .iter()
            .any(|area| area.intersects(&line))
    }

    /// Отсюда вниз до глубины руды нет ни фундамента, ни двора ярмарки.
    fn is_free_down(&self, Cell { x, y }: Cell, item: Item) -> bool {
        let top = self.land.grass(x);
        let deep = top + self.ore_depth(item, x);
        self.is_unwalled(x, y, (deep - y).max(1)) && self.yard_at(Cell { x, y: top }).is_none()
    }

    /// В столбце можно копать от травы, а из-под земли — от этой высоты, и он сухой.
    fn is_dry_shaft(&self, x: i32, y: i32, item: Item) -> bool {
        if !(1..W - 1).contains(&x) {
            return false;
        }
        let top = self.land.grass(x);
        let wet = |y: i32| {
            let inside = (0..H).contains(&y);
            let water = inside && self.cells.water()[index(Cell { x, y })] > 0;
            water || self.cells.tile(x, y) == Tile::LAVA.0
        };
        let y = y.max(top);
        !wet(top - 1) && !wet(top) && self.is_free_down(Cell { x, y }, item)
    }

    /// Котик на мостовой Мурграда: ближайшее место за её краем, откуда вниз уже можно.
    fn way_off(&self, at: Cell, item: Item) -> Option<Cell> {
        let shallow = at.y - self.land.grass(at.x) < self.ore_depth(item, at.x);
        if !shallow || self.is_free_down(at, item) {
            return None;
        }
        let mut steps = (1..=EDGE).flat_map(|step| [(-1, at.x - step), (1, at.x + step)]);
        // Два столбца подряд: шахта у самого края упёрлась бы лапами в фундамент.
        let open = |x: i32| self.is_dry_shaft(x, at.y, item);
        let (_, x) = steps.find(|&(side, x)| open(x) && open(x + side))?;
        let y = at.y.max(self.land.grass(x) - 1);
        Some(Cell { x, y })
    }

    fn lead_to(&self, item: Item) -> Option<Lead> {
        let tile = vein(item)?;
        let at = self.here();
        let down = || self.land.way_down(at).map(Lead::Down);
        let seen = self.seen_vein(at, tile).map(Lead::Seen);
        let known = || self.known_vein(at, item, tile).map(Lead::Known);
        let off = || self.way_off(at, item).map(Lead::Off);
        let lead = seen.or_else(down).or_else(known).or_else(off);
        Some(lead.unwrap_or(Lead::Here))
    }

    /// Куда стрелка за рудой.
    pub(super) fn ore_at(&self, item: Item) -> Option<Vec2> {
        let cell = match self.lead_to(item)? {
            Lead::Here => return None,
            Lead::Known(Cell { x, .. }) if (x - self.here().x).abs() > OVER => Cell {
                x,
                y: self.land.grass(x) - 1,
            },
            Lead::Down(cell) | Lead::Seen(cell) | Lead::Known(cell) | Lead::Off(cell) => cell,
        };
        Some(middle(cell))
    }

    /// Где искать руду, для строки под целью.
    pub(super) fn ore_words(&self, item: Item) -> String {
        let at = self.here();
        let sand = item == Item::SAND;
        // О спуске с острова говорят, даже если жилу с него видно.
        if self.land.way_down(at).is_some() {
            return "вниз по лиане — жилы под землёй".into();
        }
        let lead = match self.lead_to(item) {
            None => return String::new(),
            Some(lead) => lead,
        };
        let (from, now) = (self.ore_depth(item, at.x), self.depth(at));
        match lead {
            Lead::Seen(_) if sand => "песок уже виден — иди по стрелке".into(),
            Lead::Seen(_) => "жила уже видна — иди по стрелке".into(),
            Lead::Known(_) => "знакомая жила — иди по стрелке".into(),
            _ if now >= from && (!sand || now <= SAND.1) => "глубина подходит — копай вбок".into(),
            Lead::Off(_) => "здесь копать нельзя — иди по стрелке".into(),
            _ if sand => {
                let (from, to) = SAND;
                format!("карманы — у лагеря, на глубине {from}–{to}, ты на {now}")
            }
            _ => format!("жилы — с глубины {from}, ты на {now}"),
        }
    }
}
