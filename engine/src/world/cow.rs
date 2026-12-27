//! Коровка-котик: стоит на земле, проваливается в яму и плавает (`Plant._cow_tick`).

use super::Plant;
use crate::{
    body::nearly,
    cells::{Cells, WATER_FULL},
    math::{floor, move_toward, Vec2},
    state::State,
    terrain::HEIGHT,
};

/// Лапы плавающей коровки глубже воды на столько точек: спина и голова наверху.
const DEPTH: f64 = 7.0;
/// Точек в секунду вниз, на землю, и вверх, к поверхности.
const FALL: f64 = 260.0;
const RISE: f64 = 70.0;
/// Раз в столько секунд коровка смотрит, где ей быть.
const LOOK: f64 = 0.2;

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Cow {
    /// На какой высоте ей место. Пока не знает — встанет туда сразу.
    goal: Option<f64>,
    /// Место на воде.
    wet: bool,
    wait: f64,
    pub floats: bool,
}

impl Plant {
    /// Один шаг коровки. Идёт за землёй и водой только вверх и вниз.
    pub(super) fn graze(&mut self, cells: &Cells, dt: f64) {
        let Self { root, cow, .. } = self;
        cow.wait -= dt;
        let known = cow.goal.filter(|&goal| nearly(root.y(), goal));
        let goal = known.filter(|_| cow.wait > 0.0).unwrap_or_else(|| {
            cow.wait = LOOK;
            let (goal, wet) = rest(cells, *root, cow.floats);
            cow.wet = wet;
            goal
        });
        if cow.goal.replace(goal).is_none() {
            root.y = goal as f32;
        }
        cow.floats = cow.wet && (root.y() - goal).abs() < 16.0;
        if !nearly(root.y(), goal) {
            let speed = if goal < root.y() { RISE } else { FALL };
            root.y = move_toward(root.y(), goal, speed * dt) as f32;
        }
    }
}

/// Высота лап там, где коровке место, и плавает ли она там (`Plant.cow_rest_y`).
fn rest(cells: &Cells, root: Vec2, floats: bool) -> (f64, bool) {
    let x = floor(root.x() / 16.0);
    let row = floor(root.y() / 16.0);
    let wet = |row| cells.water_at(x, row) > 0;
    let ground = |row| (x - 1..=x + 1).any(|x| cells.solid(cells.tile(x, row)));
    let height = |row: i32| f64::from(row * 16);
    let last = HEIGHT as i32 - 1;

    let surface = if wet(row - 1) || floats && wet(row) {
        let from = if wet(row - 1) { row - 1 } else { row };
        let above = (0..from).rev().take_while(|&row| wet(row));
        from - above.count() as i32
    } else if ground(row) {
        return (height(row), false);
    } else {
        // Под лапами пусто: вниз до воды или до земли.
        match (row..last).find(|&row| wet(row) || ground(row)) {
            Some(below) if wet(below) => below,
            Some(below) => return (height(below), false),
            None => return (root.y(), false),
        }
    };
    let level = f64::from(cells.water_at(x, surface)) / f64::from(WATER_FULL);
    let feet = height(surface + 1) - level * 16.0 + DEPTH;
    let bottom = (surface..last).find(|&row| !wet(row)).unwrap_or(last);
    // На мелком месте лапы достают дна.
    if feet >= height(bottom) && ground(bottom) {
        (height(bottom), false)
    } else {
        (feet, true)
    }
}
