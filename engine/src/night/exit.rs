//! Откуда выходит тень: вентиляция рядом с героем, тёмное место возле неё или пещера подальше.

use super::Shadow;
use crate::catalog::{balance::*, Catalog, Tile};
use crate::cells::Cells;
use crate::light::Lights;
use crate::math::{floor, sqrt, Vec2};
use crate::path::{Paths, Reach};
use crate::rng::Rng;
use crate::sort::sort_custom;
use crate::terrain::{tile::AIR, HEIGHT, WIDTH};
use crate::worldgen::Cell;
use alloc::{collections::VecDeque, vec, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
const TILE: i32 = 16;
/// Пещеру берём не ближе стольких пикселей от героя.
const CAVE_GAP: f64 = 340.;

/// Мир, в котором директор ищет место.
pub struct Ground<'a> {
    pub catalog: &'a Catalog,
    pub cells: &'a Cells,
    pub surface: &'a [u8],
    pub vents: &'a [Cell],
    /// Вентиляции под решёткой, из них никто не выйдет.
    pub sealed: &'a [Cell],
    pub lights: &'a Lights,
    pub paths: &'a mut Paths,
}

/// Ближайшие из открытых вентиляций: не вплотную к герою и не за полмира.
pub fn vents_near(open: impl Iterator<Item = Cell>, hero: Vec2) -> Vec<Cell> {
    nearest_vents(open, hero, VENT_SPAWN_COUNT as usize)
}

fn nearest_vents(open: impl Iterator<Item = Cell>, hero: Vec2, count: usize) -> Vec<Cell> {
    let mut near: Vec<(f64, Cell)> = open
        .map(|vent| (distance(center(vent), hero), vent))
        .filter(|(gap, _)| (VENT_SPAWN_MIN_PX..=VENT_SPAWN_MAX_PX).contains(gap))
        .collect();
    sort_custom(&mut near, |a, b| a.0 < b.0);
    near.truncate(count);
    near.into_iter().map(|(_, vent)| vent).collect()
}

impl Ground<'_> {
    pub fn vents_near(&self, hero: Vec2) -> Vec<Cell> {
        vents_near(self.open(), hero)
    }

    fn open(&self) -> impl Iterator<Item = Cell> + '_ {
        let vents = self.vents.iter().copied();
        vents.filter(|vent| !self.sealed.contains(vent))
    }

    /// Одна из ближайших, чем ближе, тем вероятнее. Тому, кто боится света, нужна тёмная,
    /// тому, кто ищет героя, — такая, откуда есть дорога.
    pub(super) fn pick_vent(&mut self, rng: &mut Rng, hero: Vec2, kind: Shadow) -> Option<Cell> {
        let mut vents = self.vents_near(hero);
        if kind.seeks() {
            let flee = kind.spec().light_flee;
            vents.retain(|vent| self.lights.at(vent.x, vent.y) <= flee);
        }
        if vents.is_empty() {
            return None;
        }
        // Число тратится до проверки дороги: от неё остальные броски ночи не сдвигаются.
        let roll = f64::from(rng.randf());
        let goal = cell_at(hero);
        // Над верхним краем мира дорогу не ищем, берём любую тёмную.
        if kind.seeks() && inside(goal) {
            let reach = self.paths.flood(goal);
            vents.retain(|&vent| self.stands(vent, goal, reach));
        }
        let weights = vents
            .iter()
            .map(|&vent| 1. / distance(center(vent), hero).max(1.));
        let mut left = roll * weights.clone().fold(0., |sum, weight| sum + weight);
        let chosen = vents.iter().zip(weights).find(|(_, weight)| {
            left -= weight;
            left <= 0.
        });
        chosen.map(|(&vent, _)| vent).or(vents.last().copied())
    }

    /// Темнее порога flee возле ближайших вентиляций, если сами они на свету.
    pub(super) fn dark_mouth(&mut self, hero: Vec2, flee: f64) -> Option<Cell> {
        let goal = cell_at(hero);
        let reach = self.paths.flood(goal);
        let mut best = None;
        let mut nearest = 999;
        for vent in self.vents_near(hero) {
            if let Some(cell) = self.dark_step(vent, goal, flee, reach) {
                let steps = (cell.x - vent.x).abs() + (cell.y - vent.y).abs();
                if steps < nearest {
                    nearest = steps;
                    best = Some(cell);
                }
            }
        }
        best
    }

    /// Первая тёмная клетка вокруг вентиляции, от которой есть дорога к герою. Игра ищет
    /// дорогу заново из каждой клетки, до 160 раз на вентиляцию, и ночью замирает на секунды.
    fn dark_step(&self, vent: Cell, hero: Cell, flee: f64, reach: Reach) -> Option<Cell> {
        const REACH: i32 = 24;
        const SIDE: i32 = REACH * 2 + 1;
        let place =
            |cell: Cell| ((cell.y - vent.y + REACH) * SIDE + cell.x - vent.x + REACH) as usize;
        let mut seen = vec![false; (SIDE * SIDE) as usize];
        seen[place(vent)] = true;
        let mut queue = VecDeque::from([vent]);
        for _ in 0..160 {
            let cell = queue.pop_front()?;
            if cell != vent
                && cell != hero
                && self.paths.leads(reach, cell)
                && self.lights.at(cell.x, cell.y) <= flee
            {
                return Some(cell);
            }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = Cell {
                    x: cell.x + dx,
                    y: cell.y + dy,
                };
                if inside(next)
                    && (next.x - vent.x).abs() + (next.y - vent.y).abs() <= REACH
                    && !core::mem::replace(&mut seen[place(next)], true)
                    && !self.paths.is_solid(next)
                {
                    queue.push_back(next);
                }
            }
        }
        None
    }

    /// За две секунды телеграфа проход могли закрыть. Тогда место ищется заново,
    /// а если его нет, тень выходит где собиралась.
    pub(super) fn recheck(&mut self, start: Vec2, hero: Vec2) -> Vec2 {
        let goal = cell_at(hero);
        let reach = self.paths.flood(goal);
        if self.stands(cell_at(start), goal, reach) {
            return start;
        }
        let mouth = self.dark_mouth(hero, Shadow::Echo.spec().light_flee);
        let reach = self.paths.flood(goal);
        match mouth.filter(|&mouth| self.stands(mouth, goal, reach)) {
            Some(mouth) => center(mouth),
            None => start,
        }
    }

    /// Под ногами пол, и до героя есть дорога.
    fn stands(&self, cell: Cell, hero: Cell, reach: Reach) -> bool {
        cell != hero && self.paths.leads(reach, cell) && self.is_solid(cell.x, cell.y + 1)
    }

    /// Место второго захода: пустая клетка с полом и дорогой, ближняя к `at`. Ищем у восьми
    /// вентиляций и в шести случайных пещерах.
    pub(super) fn rebirth(
        &mut self,
        rng: &mut Rng,
        at: Vec2,
        anchor: Vec2,
        avoid: Option<Cell>,
    ) -> Option<Cell> {
        const VENTS: usize = 8;
        const CAVES: usize = 6;
        let goal = cell_at(anchor);
        let reach = self.paths.flood(goal);
        let fits =
            |cell: Cell| self.cells.tile(cell.x, cell.y) == AIR && self.stands(cell, goal, reach);
        let vents = nearest_vents(self.open(), anchor, VENTS).into_iter();
        let mut places: Vec<Cell> = vents
            .filter_map(|vent| {
                let mut near: Vec<_> = (0..4)
                    .flat_map(|dy| (-2..3).map(move |dx| (dx, dy)))
                    .collect();
                sort_custom(&mut near, |a: &(i32, i32), b| {
                    a.0.abs() + a.1 < b.0.abs() + b.1
                });
                let near = near.into_iter().map(|(dx, dy)| Cell {
                    x: vent.x + dx,
                    y: vent.y - dy,
                });
                near.into_iter().find(|&cell| fits(cell))
            })
            .collect();
        for _ in 0..CAVES {
            let Some(cave) = self.cave(rng, anchor) else {
                break;
            };
            if fits(cave) {
                places.push(cave);
            }
        }
        let nearest = |places: &mut dyn Iterator<Item = Cell>| {
            let mut best = (f64::INFINITY, None);
            for cell in places {
                let gap = distance(center(cell), at);
                if gap < best.0 {
                    best = (gap, Some(cell));
                }
            }
            best.1
        };
        let fresh = places.iter().copied().filter(|&cell| Some(cell) != avoid);
        nearest(&mut fresh.into_iter()).or_else(|| nearest(&mut places.iter().copied()))
    }

    /// Пол пещеры не слишком близко к герою.
    pub(super) fn cave(&self, rng: &mut Rng, hero: Vec2) -> Option<Cell> {
        for _ in 0..400 {
            let x = rng.int(8, W - 8);
            let top = i32::from(self.surface[x as usize]);
            let y = rng.int(top + 6, H - 12);
            let cell = Cell { x, y };
            if self.cells.tile(x, y) == AIR
                && self.cells.tile(x, y + 1) != AIR
                && distance(center(cell), hero) >= CAVE_GAP
            {
                return Some(cell);
            }
        }
        None
    }

    fn is_solid(&self, x: i32, y: i32) -> bool {
        self.catalog.tile(Tile(self.cells.tile(x, y))).solid
    }
}

/// Vector2.distance_to: считает в f32.
pub(super) fn distance(a: Vec2, b: Vec2) -> f64 {
    let (dx, dy) = (a.x - b.x, a.y - b.y);
    f64::from(sqrt(f64::from(dx * dx + dy * dy)) as f32)
}

pub(super) fn center(cell: Cell) -> Vec2 {
    let middle = |n: i32| (n * TILE + TILE / 2) as f32;
    Vec2 {
        x: middle(cell.x),
        y: middle(cell.y),
    }
}

fn cell_at(at: Vec2) -> Cell {
    Cell {
        x: floor(at.x() / f64::from(TILE)),
        y: floor(at.y() / f64::from(TILE)),
    }
}

fn inside(cell: Cell) -> bool {
    (0..W).contains(&cell.x) && (0..H).contains(&cell.y)
}
