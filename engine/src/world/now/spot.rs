//! Где встанет вещь, о которой просит карточка. Рамка стоит на свободной клетке, а не на том, у чего просят поставить:
//! у пенька, у доски склада, у котолёта. В Godot она показывала на саму постройку, и касание по рамке ничего не ставило.

use super::{apart, cell_at, light::NEAR, middle};
use crate::{
    beams::STEPS,
    catalog::{balance::WORK_CHEST_CELLS, Item, Place},
    hero::Ground,
    math::Vec2,
    world::{
        voyage::{siege::CORE, TALL},
        GameWorld, Work,
    },
    worldgen::Cell,
    yard, yard_sign,
};
use alloc::vec::Vec;

/// Дальше стольких клеток вбок и вверх или вниз от названного места рамку не уводят: дальше сундук уже не служит
/// работнику.
const WIDE: i32 = WORK_CHEST_CELLS;
const HIGH: i32 = 4;
/// А берег озера ищут до стольких: зовут к его воде, она бывает и посередине.
const SHORE: i32 = 32;
/// Ядро ставят не ближе стольких клеток к дверце котолёта.
const ASIDE: i32 = 4;

/// Ближайшая к этой подходящая клетка. Свой ряд ближе соседних, а из равных — клетка справа.
pub(super) fn nearest(at: Cell, fits: impl Fn(Cell) -> bool) -> Option<Cell> {
    nearest_within(at, WIDE, fits)
}

fn nearest_within(at: Cell, wide: i32, fits: impl Fn(Cell) -> bool) -> Option<Cell> {
    let around = (-HIGH..=HIGH).flat_map(|down| (-wide..=wide).map(move |right| (right, down)));
    let cells = around.map(|(right, down)| Cell {
        x: at.x + right,
        y: at.y + down,
    });
    let far = |cell: &Cell| {
        (
            (cell.x - at.x).abs() + 2 * (cell.y - at.y).abs(),
            cell.x < at.x,
        )
    };
    cells.filter(|&cell| fits(cell)).min_by_key(far)
}

impl GameWorld {
    /// Куда показать рамкой, если вещь просят поставить у этой точки.
    pub(super) fn spot_for(&self, at: Vec2, item: Item) -> Vec2 {
        self.spot_by(cell_at(at), item).map_or(at, middle)
    }

    /// Клетка для вещи: названная, а занята она — ближайшая свободная с полом под ней. Удочке — берег, с которого она
    /// достаёт до воды.
    pub(super) fn spot_by(&self, at: Cell, item: Item) -> Option<Cell> {
        if item == Item::WORK_ROD {
            return nearest_within(at, SHORE, |cell| {
                self.is_spot(cell, item) && self.find_water(cell) != (0, 0)
            });
        }
        let fits = |cell| self.is_spot(cell, item);
        let site = match item {
            // Горелку ставят у ядра так, чтобы её луч до него дошёл. Новая смотрит вправо: слева её и поворачивать не надо.
            Item::BURNER if self.rainbow.cell == Some(at) => {
                let lights = |cell| fits(cell) && self.shines_from(cell, at);
                let left = nearest(at, |cell| cell.y == at.y && cell.x < at.x && lights(cell));
                left.or_else(|| nearest(at, lights))
            }
            // А ядру — место с двумя горелками по бокам и не у самой дверцы котолёта: там E зовёт на борт.
            Item::RAINBOW_CORE => {
                let has_room = |cell: Cell| {
                    let mut row = (cell.x - 1..=cell.x + 1).map(|x| Cell { x, ..cell });
                    row.all(fits)
                };
                let aside = |cell: Cell| (cell.x - at.x).abs() >= ASIDE && has_room(cell);
                let near = nearest_within(at, 2 * ASIDE, aside);
                let near = near.or_else(|| nearest(at, has_room));
                near.or_else(|| nearest_within(at, CORE - 1, aside))
            }
            _ => None,
        };
        site.or_else(|| nearest(at, fits))
    }

    /// Встанет ли сюда вещь: клетка пуста, под ней пол, и место ничьё.
    pub(super) fn is_spot(&self, cell: Cell, item: Item) -> bool {
        let fits = match self.catalog.item(item).place {
            Place::Machine(_) => self.fits(item, cell),
            Place::Tile(_) => self.is_free(cell, (0, 0)),
            _ => false,
        };
        // На батуте двора прыгают, а не строят.
        let space = self.space();
        let floor = space.def(cell.x, cell.y + 1);
        fits && floor.solid && !floor.rubber && !floor.bouncy && self.is_nobodys(cell)
    }

    /// Здесь ничего не заденешь: ни флажка базы, ни указателя с колокольчиком, ни таблички, ни вентиляции, ни лианы, ни
    /// растения, ни котолёта, ни двора соседа.
    pub(super) fn is_nobodys(&self, cell: Cell) -> bool {
        let Cell { x, y } = cell;
        let land = &self.land;
        // Столбики двора стоят на верхней грани пола, клетка над ней — их.
        let posts = [yard_sign::position(land.camp), yard::bell_pos(land.camp)];
        let mut posts = posts.into_iter().filter(|_| yard::visible(self));
        let is_marked = cell == land.camp
            || land.vents.contains(&cell)
            || land.signs.iter().any(|sign| sign.cell == cell)
            || posts.any(|post| cell_at(post.offset(0.0, -1.0)) == cell);
        let rocket = self.voyage.rocket.as_ref().map(|rocket| rocket.cell);
        let is_under = rocket.is_some_and(|rocket| {
            (x - rocket.x).abs() <= 1 && (rocket.y - TALL..=rocket.y).contains(&y)
        });
        let is_kept = is_marked || is_under || self.has_liana(x, y);
        let mut plants = self.plants.iter().filter(|plant| plant.alive);
        !is_kept
            && self.yard_at(cell).is_none()
            && !plants.any(|plant| plant.stands() == (x, y + 1))
    }

    /// Дойдёт ли луч отсюда до постройки.
    fn shines_from(&self, from: Cell, to: Cell) -> bool {
        self.way_of_light(from, to).is_some()
    }

    /// Куда для этого повернуть горелку: прямо или наискосок, и ничего на пути.
    fn way_of_light(&self, from: Cell, to: Cell) -> Option<u8> {
        let (right, down) = (to.x - from.x, to.y - from.y);
        let is_straight = right == 0 || down == 0 || right.abs() == down.abs();
        let way = (right.signum(), down.signum());
        let dir = STEPS.iter().position(|&step| step == way)? as u8;
        (is_straight && self.beam_path(from, dir).1 == Some(to)).then_some(dir)
    }

    /// Горелка, которую поставили у ядра или у ростка, сразу смотрит туда, где ждут её луч. В Godot она всегда смотрела
    /// вправо, и крутили её четырьмя нажатиями, а пальцем — ещё и включив «строить».
    pub(in crate::world) fn face_new_burner(&mut self, cell: Cell) {
        if self.bell_only || self.is_workshop() || self.is_story() {
            return;
        }
        let core = self.rainbow.cell;
        let core = core.filter(|_| self.rainbow.next_arc().is_some());
        let is_dark =
            |work: &Work| matches!(work, Work::Bud(bud) if bud.lit == 0 && bud.bloom == 0);
        let buds = self
            .buildings
            .iter()
            .filter(|building| is_dark(&building.work));
        let waits = core.into_iter().chain(buds.map(|building| building.cell));
        let near = waits.filter(|&to| apart(cell, to) <= NEAR);
        let ways: Vec<u8> = near.filter_map(|to| self.way_of_light(cell, to)).collect();
        // Вправо уже светит куда нужно — пусть так и стоит.
        let way = ways.first().filter(|_| !ways.contains(&0)).copied();
        if let Some((i, way)) = self.building_at(cell).zip(way) {
            self.face(i, way);
        }
    }
}
