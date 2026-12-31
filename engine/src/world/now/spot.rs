//! Где встанет вещь, о которой просит карточка. Рамка стоит на свободной клетке, а не на том, у чего просят поставить:
//! у пенька, у доски склада, у котолёта. В Godot она показывала на саму постройку, и касание по рамке ничего не ставило.

use super::{cell_at, middle};
use crate::{
    beams::STEPS,
    catalog::{Item, Place},
    hero::Ground,
    math::Vec2,
    world::{voyage::TALL, GameWorld},
    worldgen::Cell,
    yard, yard_sign,
};

/// Дальше стольких клеток вбок и вверх или вниз от названного места рамку не уводят.
const WIDE: i32 = 8;
const HIGH: i32 = 4;

/// Ближайшая к этой подходящая клетка. Свой ряд ближе соседних, а из равных — клетка справа.
pub(super) fn nearest(at: Cell, fits: impl Fn(Cell) -> bool) -> Option<Cell> {
    let around = (-HIGH..=HIGH).flat_map(|down| (-WIDE..=WIDE).map(move |right| (right, down)));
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

    /// Клетка для вещи: названная, а занята она — ближайшая свободная с полом под ней.
    pub(super) fn spot_by(&self, at: Cell, item: Item) -> Option<Cell> {
        // Горелку ставят у ядра так, чтобы её луч до него дошёл.
        let lights = item == Item::BURNER && self.rainbow.cell == Some(at);
        nearest(at, |cell| {
            self.is_spot(cell, item) && (!lights || self.shines_from(cell, at))
        })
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

    /// Дойдёт ли луч отсюда до постройки: прямо или наискосок, и ничего на пути.
    fn shines_from(&self, from: Cell, to: Cell) -> bool {
        let (right, down) = (to.x - from.x, to.y - from.y);
        let is_straight = right == 0 || down == 0 || right.abs() == down.abs();
        let way = (right.signum(), down.signum());
        let dir = STEPS.iter().position(|&step| step == way);
        dir.filter(|_| is_straight)
            .is_some_and(|dir| self.beam_path(from, dir as u8).1 == Some(to))
    }
}
