//! Волна перебрасывает коровок-котиков подальше от воронки (`Plant.plan_blast_landing`).

use super::{
    site::{Guard, Oval},
    toss_reach,
};
use crate::{
    body::{cell_of, center},
    math::{sin, Vec2},
    world::{inside, plant::foot, GameWorld},
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;
use core::f64::consts::PI;

/// Насколько высоко летит коровка.
const HIGH: f64 = 22.;
/// Прыжок проверяем в стольких точках.
const POINTS: i32 = 12;

/// Где коровка на этой доле прыжка.
pub(in crate::world) fn hop_point(from: Vec2, to: Vec2, share: f64) -> Vec2 {
    from.lerp(to, share) - Vec2::new(0., sin(PI * share) * HIGH)
}

/// Клетки, которые коровка занимает, когда её лапы в этой точке.
fn body(feet: Vec2) -> impl Iterator<Item = Cell> {
    let (left, top) = cell_of(feet.offset(-17., -23.));
    let (right, bottom) = cell_of(feet.offset(17., -0.1));
    (top..=bottom).flat_map(move |y| (left..=right).map(move |x| Cell { x, y }))
}

impl GameWorld {
    /// Куда приземлятся коровки, которых задела волна: номер растения и клетка. Их путь и место взрыв
    /// обходит.
    pub(super) fn plan_hops(&self, oval: &Oval, guard: &mut Guard) -> Vec<(usize, Cell)> {
        let at = center((oval.middle.x, oval.middle.y));
        let reach = toss_reach(oval.across);
        let aspect = f64::from(oval.across) / f64::from(oval.down);
        let mut hops = Vec::new();
        for (i, cow) in self.plants.iter().enumerate() {
            let way = cow.root - at;
            let way = Vec2::new(way.x(), way.y() * aspect);
            let is_far = way.distance_squared_to(Vec2::default()) > reach * reach;
            if cow.kind != PlantKind::Cow || is_far || !cow.can_hop() {
                continue;
            }
            body(cow.root).for_each(|cell| guard.reserve(cell));
            if let Some(cell) = self.landing(cow.root, at) {
                guard.reserve(cell);
                let points = (0..=POINTS).map(|i| f64::from(i) / f64::from(POINTS));
                for share in points {
                    let point = hop_point(cow.root, foot(cell), share);
                    body(point).for_each(|cell| guard.reserve(cell));
                }
                hops.push((i, cell));
            }
        }
        hops
    }

    /// Земля прочь от взрыва, до которой коровка долетит, никого не задев.
    fn landing(&self, from: Vec2, blast: Vec2) -> Option<Cell> {
        let (x, y) = cell_of(from);
        let side = if from.x < blast.x { -1 } else { 1 };
        let ways = [5, 4, 3, 2].map(|far| [0, -1, 1, -2, 2].map(|down| (side * far, down)));
        let mut cells = ways.as_flattened().iter().map(|&(right, down)| Cell {
            x: x + right,
            y: y + down,
        });
        cells.find(|&cell| {
            let is_ground = inside(cell.x.into(), cell.y.into()).is_some()
                && self.cells.solid(self.cells.tile(cell.x, cell.y))
                && !self.land.is_protected(cell.x, cell.y);
            let mut points = (0..=POINTS).map(|i| f64::from(i) / f64::from(POINTS));
            is_ground
                && points.all(|share| {
                    body(hop_point(from, foot(cell), share)).all(|cell| self.lets_fly(cell))
                })
        })
    }

    /// Не заденет ли летящая коровка эту клетку.
    fn lets_fly(&self, cell @ Cell { x, y }: Cell) -> bool {
        !self.cells.solid(self.cells.tile(x, y))
            && self.cells.water_at(x, y) == 0
            && self.cells.lava_at(x, y) == 0
            && self.building_at(cell).is_none()
            && !self.land.is_protected(x, y)
    }
}
