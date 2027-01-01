//! Площадки, где сосед строит то, что придумал сам (scripts/world/keeper_head.gd). Файл мира называет их столбцы, а место
//! ищется по клеткам мира: из сохранения он давно перекопан. На лыжном курорте файл столбцов не знает, и сосед сам
//! выбирает ровную поляну у таблички.

use super::{
    rules::{cells_of, is_made, within},
    Own, Post,
};
use crate::{
    catalog::Tile,
    keeper::SITE_GAP,
    terrain::{HEIGHT, WIDTH},
    world::{index, GameWorld, Plant},
    worldgen::{Area, Cell, PlantKind},
};
use alloc::{format, string::String, vec::Vec};

const WIDE: i32 = WIDTH as i32;
const HIGH: i32 = HEIGHT as i32;
/// К порту площадка не встаёт ближе стольких столбцов.
const PORT_GAP: i32 = 5;
/// Яму под площадкой он засыпает не глубже стольких клеток.
const PIT: i32 = 4;
/// Пол ищется вниз с этой высоты над рельефом генератора: остров в небе полом не считается.
const FLOOR_FROM: i32 = 18;
/// Пол дальше стольких клеток от рельефа — чья-то насыпь, крыша или карьер.
const DRIFT: i32 = 6;
/// Занято названное место — смотрит рядом, до стольких столбцов в обе стороны.
const SLIDE: i32 = 8;
/// Поляну он ищет не дальше стольких столбцов от таблички.
const WALK: i32 = 96;
/// Канат висит над полом опоры на столько клеток: кабинке нужна вся полоса до него.
const ROPE: i32 = 3;

/// Что мешает занять площадку. Слова — для автора файла мира (`site_problem`).
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Trouble<'a> {
    Camp,
    Build(&'a str),
    Post,
    Port,
    Yard,
    Rebuilt,
    Tree,
    Water,
    Foreign,
}

impl Trouble<'_> {
    pub fn words(self) -> String {
        match self {
            Self::Camp => "тут лагерь или деревня".into(),
            Self::Build(name) => format!("тут постройка «{name}»"),
            Self::Post => "тут его пост".into(),
            Self::Port => "тут порт".into(),
            Self::Yard => "тут другая его площадка".into(),
            Self::Rebuilt => "тут всё перестроено".into(),
            Self::Tree => "тут растёт дерево".into(),
            Self::Water => "тут вода".into(),
            Self::Foreign => "тут чья-то постройка".into(),
        }
    }
}

/// Достаёт ли дерево до этих столбцов: его крона смешалась бы с постройкой (`KeeperHead.tree_in`).
fn reaches(plant: &Plant, area: Area) -> bool {
    let half = match plant.kind {
        PlantKind::Sakura | PlantKind::Palm | PlantKind::Mushroom => 3,
        _ => 2,
    };
    let (x, _) = plant.stands();
    plant.alive && plant.kind.is_tree() && x + half >= area.x && x - half < area.x + area.w
}

/// Задевают ли столбцы одного отрезок другого, если между ними должно быть ещё столько.
fn is_beside(one: Area, other: Area, gap: i32) -> bool {
    one.x < other.x + other.w + gap && one.x + one.w > other.x - gap
}

fn grown(Area { x, y, w, h }: Area, by: i32) -> Area {
    Area {
        x: x - by,
        y: y - by,
        w: w + 2 * by,
        h: h + 2 * by,
    }
}

fn overlaps(one: Area, other: Area) -> bool {
    is_beside(one, other, 0) && one.y < other.y + other.h && one.y + one.h > other.y
}

impl GameWorld {
    /// Клетка, на которой стоят в этом столбце. Рельеф — только подсказка, откуда смотреть: застроено выше — пол на
    /// крыше (`floor_at`).
    fn yard_floor(&self, x: i32) -> Option<i32> {
        let solid = |&y: &i32| self.cells.solid(self.cells.tile(x, y));
        let relief = self.land.surface.get(usize::try_from(x).ok()?);
        let from = relief.map_or(3, |&top| (i32::from(top) - FLOOR_FROM).max(3));
        let from = if solid(&from) { 3 } else { from };
        (from..HIGH - 3).find(solid).map(|y| y - 1)
    }

    /// Где встала бы площадка с этим столбцом посередине: пол — середина из высот её столбцов, и чужая башенка его не
    /// поднимет (`site_rect`).
    pub(super) fn site_at(&self, middle: i32, (w, h): (i32, i32)) -> Option<Area> {
        let x = middle - w / 2;
        if x < 3 || x + w > WIDE - 3 {
            return None;
        }
        let floors = (x..x + w).map(|x| self.yard_floor(x));
        let mut floors: Vec<i32> = floors.collect::<Option<_>>()?;
        floors.sort_unstable();
        let y = floors[floors.len() / 2] - h + 1;
        (y >= 2 && y + h <= HIGH - 4).then_some(Area { x, y, w, h })
    }

    /// Место для площадки с этим номером: названное в файле, а занято — ближнее рядом. Сначала ищет место без деревьев
    /// (`site_place`). `None` — негде.
    pub(super) fn yard_for(&self, post: &Post, site: i64, taken: &[Area]) -> Option<Area> {
        let yards = &post.charter.yards;
        if yards.columns.is_empty() {
            return self.glade_for(post, taken);
        }
        let middle = WIDE / 2 + yards.columns.get(site as usize)?;
        let shifts = (0..=SLIDE).flat_map(|far| [far, -far]);
        let areas = shifts.filter_map(|shift| self.site_at(middle + shift, yards.size));
        let areas: Vec<Area> = areas.collect();
        [false, true].into_iter().find_map(|trees| {
            let mut areas = areas.iter().copied();
            areas.find(|&area| self.yard_trouble(area, post, taken, trees).is_none())
        })
    }

    /// Поляна у таблички: ровная, пустая и не дальше шести клеток по высоте. Разбирать там нечего и подсыпать тоже
    /// (`_auto_site`).
    pub(super) fn glade_for(&self, post: &Post, taken: &[Area]) -> Option<Area> {
        let (w, h) = post.charter.yards.size;
        let middles = (1..=WALK).flat_map(|far| [post.cell.x - far, post.cell.x + far]);
        let mut areas = middles.filter_map(|middle| {
            let x = middle - w / 2;
            let is_inside = x >= 3 && x + w <= WIDE - 3;
            let floor = self.yard_floor(middle).filter(|_| is_inside)?;
            let is_near = floor > h && (floor - post.cell.y).abs() <= DRIFT;
            is_near.then_some(Area {
                x,
                y: floor - h + 1,
                w,
                h,
            })
        });
        areas.find(|&area| self.is_glade_free(area, post, taken))
    }

    /// Свободна ли поляна сейчас: пока он ждал рисунка, на ней мог появиться дом или канатка (`auto_free`).
    pub(super) fn is_glade_free(&self, area: Area, post: &Post, taken: &[Area]) -> bool {
        let Area { x, y, w, h } = area;
        let is_near = (x + w / 2 - post.cell.x).abs() <= WALK
            && (y + h - 1 - post.cell.y).abs() <= DRIFT
            && y >= 2
            && y + h <= HIGH - 4;
        let is_ground = |x| {
            let tile = Tile(self.cells.tile(x, y + h));
            matches!(tile, Tile::SNOW | Tile::GRASS | Tile::DIRT | Tile::STONE)
        };
        let is_empty = |cell: Cell| {
            self.cells.tile(cell.x, cell.y) == Tile::AIR.0 && self.backs[index(cell)] == 0
        };
        let near = grown(area, SITE_GAP);
        let mut kept = post.charter.areas.iter();
        let mut ropes = self.cable.ropes();
        let has_rope = |(from, to): (Cell, Cell)| {
            let (left, top) = (from.x.min(to.x), from.y.min(to.y) - ROPE);
            let span = Area {
                x: left,
                y: top,
                w: from.x.max(to.x) + 1 - left,
                h: from.y.max(to.y) + 1 - top,
            };
            overlaps(near, span)
        };
        is_near
            && (x..x + w).all(is_ground)
            && cells_of(area).all(is_empty)
            && self.yard_trouble(area, post, taken, false).is_none()
            && !kept.any(|&area| overlaps(near, area))
            && !ropes.any(has_rope)
    }

    /// Почему площадку сейчас не занять. `None` — можно: это не лагерь, не деревня, не постройка файла, не его пост, не
    /// порт, не другая его площадка, и пол там, где его оставил генератор. Вода, чужая машина или блок, которого в природе
    /// нет, — это чьё-то (`site_problem`).
    pub(super) fn yard_trouble<'a>(
        &self,
        area: Area,
        post: &Post<'a>,
        taken: &[Area],
        trees: bool,
    ) -> Option<Trouble<'a>> {
        let Area { x, y, w, h } = area;
        let closed = self.land.closed();
        if closed.iter().any(|&(from, to)| x < to && x + w > from) {
            return Some(Trouble::Camp);
        }
        let builds = post.town.builds.list.iter().zip(&post.town.stood);
        let mut stood = builds.filter_map(|(build, stood)| Some((&*build.name, (*stood)?)));
        if let Some((name, _)) = stood.find(|&(_, stood)| is_beside(area, stood, SITE_GAP)) {
            return Some(Trouble::Build(name));
        }
        let near = grown(area, SITE_GAP);
        if near.contains(post.cell.x, post.cell.y) || near.contains(post.cell.x + 1, post.cell.y) {
            return Some(Trouble::Post);
        }
        let port = self.port_area().map(within);
        if port.is_some_and(|port| is_beside(area, port, PORT_GAP)) {
            return Some(Trouble::Port);
        } else if taken.iter().any(|&other| is_beside(area, other, SITE_GAP)) {
            return Some(Trouble::Yard);
        }
        let relief = self.land.surface.iter().skip(x as usize).take(w as usize);
        let mut relief: Vec<i32> = relief.map(|&top| top.into()).collect();
        relief.sort_unstable();
        let middle = relief.get(relief.len() / 2);
        if middle.is_some_and(|middle| (y + h - middle).abs() > DRIFT) {
            return Some(Trouble::Rebuilt);
        } else if !trees && self.plants.iter().any(|plant| reaches(plant, area)) {
            return Some(Trouble::Tree);
        }
        // Вместе с рядом пола под ней.
        cells_of(Area { h: h + 1, ..area }).find_map(|cell| {
            let tile = Tile(self.cells.tile(cell.x, cell.y));
            if tile.is_liquid() {
                return Some(Trouble::Water);
            }
            let is_foreign = is_made(tile) || self.building_at(cell).is_some();
            is_foreign.then_some(Trouble::Foreign)
        })
    }

    /// Столбцы площадки, под которыми яма, и насколько её засыпать (`site_fill`).
    pub(super) fn yard_pits(&self, area: Area) -> Vec<(i32, i32)> {
        let floor = area.y + area.h;
        let pits = (area.x..area.x + area.w).map(|x| {
            let rows = (floor..(floor + PIT).min(HIGH - 3)).take_while(|&y| {
                let tile = self.cells.tile(x, y);
                !self.cells.solid(tile)
            });
            (x, rows.count() as i32)
        });
        pits.filter(|&(_, depth)| depth > 0).collect()
    }
}

impl Own {
    /// Сколько блоков в рисунке.
    pub(super) fn size(&self) -> i64 {
        let signs = self.rows.iter().flat_map(|row| row.chars());
        signs.filter(|&sign| sign != '.').count() as i64
    }
}
