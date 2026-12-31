//! Где встанет вещь, о которой просит карточка. Рамка стоит на свободной клетке, а не на том, у чего просят поставить:
//! у пенька, у доски склада, у котолёта. В Godot она показывала на саму постройку, и касание по рамке ничего не ставило.

use super::{apart, cell_at, light::NEAR, middle};
use crate::{
    beams::STEPS,
    catalog::{
        balance::{BEAM_LEN, WORK_CHEST_CELLS},
        Item, Place, Tile,
    },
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
/// На столько клеток вокруг ядра ничего, кроме горелок, не зовут ставить.
const FLANK: i32 = 2;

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
    let mut cells: Vec<Cell> = cells.collect();
    cells.sort_by_key(|cell| {
        let far = (cell.x - at.x).abs() + 2 * (cell.y - at.y).abs();
        (far, cell.x < at.x)
    });
    cells.into_iter().find(|&cell| fits(cell))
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
            Item::BURNER if self.rainbow.cell == Some(at) => self.light_spot(at),
            // А ядру — место с двумя горелками по бокам и не у самой дверцы котолёта: там E зовёт на борт. На площади Города
            // трёх свободных клеток подряд нет — хватит и такого, куда обе досветят, хотя бы наискосок.
            Item::RAINBOW_CORE => {
                let has_sides = |cell: Cell| {
                    let mut row = (cell.x - 1..=cell.x + 1).map(|x| Cell { x, ..cell });
                    row.all(fits)
                };
                let has_lights = |cell: Cell| fits(cell) && self.has_two_lights(cell);
                let find = |suits: &dyn Fn(Cell) -> bool| {
                    let aside = |cell: Cell| (cell.x - at.x).abs() >= ASIDE && suits(cell);
                    let near = nearest_within(at, 2 * ASIDE, aside);
                    let near = near.or_else(|| nearest(at, suits));
                    near.or_else(|| nearest_within(at, CORE - 1, aside))
                };
                find(&has_sides).or_else(|| find(&has_lights))
            }
            _ => None,
        };
        // Прилавок вплотную к ядру закрыл бы свет второй горелке.
        let core = self.rainbow.cell.filter(|_| item != Item::BURNER);
        let is_clear = |cell| fits(cell) && core.is_none_or(|core| apart(cell, core) > FLANK);
        let site = site.or_else(|| nearest(at, is_clear));
        site.or_else(|| nearest(at, fits))
    }

    /// Место горелки у ядра: такое, откуда её луч до него дойдёт. Новая смотрит вправо: слева её и поворачивать не надо.
    pub(super) fn light_spot(&self, core: Cell) -> Option<Cell> {
        let lights = |cell| self.is_spot(cell, Item::BURNER) && self.shines_from(cell, core);
        let is_left = |cell: Cell| cell.y == core.y && cell.x < core.x;
        let left = nearest(core, |cell| is_left(cell) && lights(cell));
        left.or_else(|| nearest(core, lights))
    }

    /// Встанут ли у ядра в этой клетке две горелки так, чтобы досветили обе: смеси зажигают двумя огнями сразу.
    pub(super) fn has_two_lights(&self, core: Cell) -> bool {
        let ways = STEPS.iter().filter(|(right, down)| {
            let mut cells = (1..=NEAR).map(|far| Cell {
                x: core.x - right * far,
                y: core.y - down * far,
            });
            cells.any(|from| self.is_spot(from, Item::BURNER) && self.shines_from(from, core))
        });
        ways.take(2).count() == 2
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

    /// Дойдёт ли луч отсюда до этой клетки.
    fn shines_from(&self, from: Cell, to: Cell) -> bool {
        self.way_of_light(from, to).is_some()
    }

    /// Куда для этого повернуть горелку: прямо или наискосок, и ничего на пути. Стоит ли уже в клетке ядро, не важно.
    fn way_of_light(&self, from: Cell, to: Cell) -> Option<u8> {
        let (right, down) = (to.x - from.x, to.y - from.y);
        let is_straight = right == 0 || down == 0 || right.abs() == down.abs();
        let far = right.abs().max(down.abs());
        if !is_straight || !(1..=BEAM_LEN).contains(&far) {
            return None;
        }
        let (right, down) = (right.signum(), down.signum());
        let dir = STEPS.iter().position(|&step| step == (right, down))?;
        let space = self.space();
        let solid = |x, y| space.def(x, y).solid;
        for step in 1..=far {
            let (x, y) = (from.x + right * step, from.y + down * step);
            // Наискосок между двумя блоками луч не пролезает.
            let is_pinched = right != 0 && down != 0 && solid(x, y - down) && solid(x - right, y);
            let is_empty = self.cells.tile(x, y) == Tile::AIR.0;
            let is_free = is_empty && self.building_at(Cell { x, y }).is_none();
            if is_pinched || step < far && !is_free {
                return None;
            }
        }
        Some(dir as u8)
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
