//! Дорога тени по клеткам. Общий поиск срезает через воздух над ямами, а пеший шагает только туда,
//! где есть пол, поэтому сначала ищут пешую дорогу рядом.

use super::{middle, spot, Mood, Phantom, STEP};
use crate::{
    math::Vec2,
    night::Shadow,
    path::Paths,
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::{raid::ground::is_near, GameWorld},
    worldgen::Cell,
};
use alloc::{collections::VecDeque, vec, vec::Vec};

/// Ближе стольких пикселей к цели дорога пройдена.
pub(super) const GOAL_GAP: f64 = 16.0;
/// Клетка дороги пройдена на таком расстоянии от её середины. Центр пешего ниже середины клетки
/// над головой на 13 пикселей, поэтому не меньше.
const REACH: f64 = 14.0;
/// Дальше от героя дорогу ищут реже.
const FAR: f64 = 300.0;
const PERIOD: f64 = 0.45;
const FAR_PERIOD: f64 = 0.9;
/// Цель сдвинулась на столько — дорога нужна новая.
const SHIFT: f64 = 32.0;
/// Столько секунд без шага к следующей клетке — застряла. Шаг — не меньше стольких пикселей.
const STUCK: f64 = 0.8;
const PROGRESS: f64 = 6.0;
/// Больше клеток за один поиск тень не запоминает.
const LONGEST: usize = 70;
/// Пешую дорогу ищут не дальше стольких клеток и только рядом с прямой.
const WALK_SPAN: i32 = 48;
const WALK_PAD: i32 = 14;
const WALK_STEPS: usize = 2400;

#[derive(Clone, Debug, State)]
pub(super) struct Route {
    /// Клетка, где тень стояла, когда искала дорогу, и все остальные.
    start: Cell,
    cells: Vec<Cell>,
    next: usize,
    /// Через сколько секунд можно искать снова.
    pub wait: f64,
    /// Где была цель, когда дорогу искали.
    target: Vec2,
    /// Куда идти, когда клетки кончились: сама цель могла оказаться в стене.
    end: Vec2,
    /// Дороги нет.
    pub lost: bool,
    /// Сколько секунд не приближается к следующей клетке и как близко уже подходила.
    stuck: f64,
    best: f64,
}

impl Default for Route {
    fn default() -> Self {
        Self {
            start: Cell { x: 0, y: 0 },
            cells: Vec::new(),
            next: 0,
            wait: 0.0,
            target: Vec2::default(),
            end: Vec2::default(),
            lost: false,
            stuck: 0.0,
            best: f64::INFINITY,
        }
    }
}

impl Route {
    pub fn is_empty(&self) -> bool {
        self.cells.is_empty()
    }

    pub fn is_done(&self) -> bool {
        self.next >= self.cells.len()
    }

    /// Сколько клеток ещё идти.
    pub fn ahead(&self) -> usize {
        self.cells.len() - self.next
    }

    /// Следующий шаг: откуда и куда.
    pub fn step(&self) -> Option<(Cell, Cell)> {
        let to = *self.cells.get(self.next)?;
        let before = self.next.checked_sub(1);
        Some((before.map_or(self.start, |i| self.cells[i]), to))
    }

    /// Клетка после следующей.
    pub fn after(&self) -> Option<Cell> {
        self.cells.get(self.next + 1).copied()
    }

    pub fn clear(&mut self) {
        self.cells.clear();
        self.next = 0;
    }

    /// Тень сдвинулась: застрявшей она больше не считается.
    pub fn go_on(&mut self) {
        self.stuck = 0.0;
        self.best = f64::INFINITY;
    }

    pub fn reset(&mut self) {
        self.clear();
        self.go_on();
        self.lost = false;
    }

    pub fn is_stuck(&self) -> bool {
        self.lost || self.stuck >= STUCK
    }

    /// Долго ли топчется: копателю этого хватает, чтобы начать рыть.
    pub fn is_slow(&self) -> bool {
        self.stuck > STUCK * 0.5
    }
}

pub(super) fn inside(Cell { x, y }: Cell) -> bool {
    (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y)
}

/// Вбок и вниз тень шагает всегда, вверх — только если там есть на чём стоять.
fn can_step(paths: &Paths, from: Cell, to: Cell) -> bool {
    to.y >= from.y || has_floor(paths, to)
}

fn has_floor(paths: &Paths, Cell { x, y }: Cell) -> bool {
    paths.is_solid(Cell { x, y: y + 1 })
}

/// Клетки на расстоянии ровно `r`, по рядам.
fn ring(Cell { x, y }: Cell, r: i32) -> impl Iterator<Item = Cell> {
    (-r..=r).flat_map(move |dy| {
        let step = if dy.abs() == r { 1 } else { 2 * r };
        let row = (-r..=r).step_by(step as usize);
        row.map(move |dx| Cell {
            x: x + dx,
            y: y + dy,
        })
    })
}

fn free_near(paths: &Paths, cell: Cell) -> Option<Cell> {
    let mut around = (1..=6).flat_map(|r| ring(cell, r));
    around.find(|&cell| inside(cell) && !paths.is_solid(cell))
}

/// Пешая дорога: каждый шаг — на клетку с полом.
fn walk(paths: &Paths, from: Cell, to: Cell) -> Vec<Cell> {
    const STEPS: [(i32, i32); 8] = [
        (1, 0),
        (-1, 0),
        (0, 1),
        (1, 1),
        (-1, 1),
        (0, -1),
        (1, -1),
        (-1, -1),
    ];
    if (to.x - from.x).abs() + (to.y - from.y).abs() > WALK_SPAN {
        return Vec::new();
    }
    let left = from.x.min(to.x) - WALK_PAD;
    let top = from.y.min(to.y) - WALK_PAD;
    let wide = (to.x - from.x).abs() + WALK_PAD * 2 + 1;
    let tall = (to.y - from.y).abs() + WALK_PAD * 2 + 1;
    let place = |cell: Cell| {
        let (x, y) = (cell.x - left, cell.y - top);
        let known = (0..wide).contains(&x) && (0..tall).contains(&y);
        known.then_some((y * wide + x) as usize)
    };
    let mut before: Vec<Option<Cell>> = vec![None; (wide * tall) as usize];
    let mut queue = VecDeque::from([from]);
    for _ in 0..WALK_STEPS {
        let Some(cell) = queue.pop_front() else {
            return Vec::new();
        };
        if cell == to {
            let back = |&cell: &Cell| before[place(cell)?];
            let mut route: Vec<_> = core::iter::successors(Some(to), back).collect();
            route.reverse();
            return route;
        }
        for (dx, dy) in STEPS {
            let next = Cell {
                x: cell.x + dx,
                y: cell.y + dy,
            };
            let Some(i) = place(next).filter(|&i| before[i].is_none() && next != from) else {
                continue;
            };
            let open = inside(next) && !paths.is_solid(next) && can_step(paths, cell, next);
            if open && (next == to || has_floor(paths, next)) {
                before[i] = Some(cell);
                queue.push_back(next);
            }
        }
    }
    Vec::new()
}

/// Обойти яму: клетка рядом, куда можно шагнуть и откуда вся дорога пешая. Подъёма на ней не
/// бывает: на ступеньку поиск не идёт, она закрывает угол. Длинную берут, только если короткой нет.
fn detour(paths: &mut Paths, from: Cell, to: Cell) -> Option<Vec<Cell>> {
    let reach = paths.flood_downhill(to);
    let around = (1..=8).flat_map(|r| ring(from, r));
    let starts: Vec<_> = around
        .filter(|&cell| cell != to && paths.leads(reach, cell) && can_step(paths, from, cell))
        .collect();
    let mut long = None;
    for start in starts {
        let least = (start.x - to.x).abs().max((start.y - to.y).abs()) as usize + 2;
        if long.is_some() && least > LONGEST {
            continue;
        }
        let mut route = vec![from];
        route.extend(paths.find(start, to));
        let walks = route
            .windows(2)
            .all(|step| can_step(paths, step[0], step[1]));
        if walks && route.len() <= LONGEST {
            return Some(route);
        } else if walks {
            long = long.or(Some(route));
        }
    }
    long
}

impl Phantom {
    /// Куда шагнуть на этом шаге: направление длиной в единицу или ноль.
    pub(super) fn steer(&mut self, world: &mut GameWorld, gap: f64, travels: bool) -> Vec2 {
        let waves = !self.fear.wave || !self.fear.starts();
        self.route.wait -= STEP;
        if travels && self.route.wait <= 0.0 && !self.frozen && waves {
            self.route.wait = if gap > FAR { FAR_PERIOD } else { PERIOD };
            let route = &self.route;
            let away = route.is_done() && self.position.distance_to(self.goal) > GOAL_GAP;
            let moved = route.target.distance_to(self.goal) > SHIFT;
            if moved || away || route.lost || route.stuck > STUCK {
                self.find_route(world);
            }
        }
        if let Some(&next) = self.route.cells.get(self.route.next) {
            return self.follow(world, next);
        }
        if self.mood == Mood::Still {
            return Vec2::default();
        }
        self.route.go_on();
        let ahead = self.goal - self.position;
        if ahead.length() <= 1.0 {
            return Vec2::default();
        }
        let chases = self.mood == Mood::Chase;
        let digs = self.kind == Shadow::Burrower;
        if chases && self.route.lost && !self.sees_hero(world) && !digs {
            return self.flank(ahead);
        }
        let end = if chases && !digs {
            self.route.end
        } else {
            self.goal
        };
        let ahead = end - self.position;
        if ahead.length() <= 1.0 {
            return Vec2::default();
        }
        ahead.normalized()
    }

    fn follow(&mut self, world: &GameWorld, next: Cell) -> Vec2 {
        let here = spot(self.position);
        let walks = !self.flies() && self.on_ground && !self.takes_last_leap();
        if walks && !can_step(&world.paths, here, next) {
            // Под ногами не то, что было, когда дорогу искали.
            self.route.clear();
            self.route.lost = true;
            return Vec2::default();
        }
        let at = middle(next);
        let gap = self.position.distance_to(at);
        let route = &mut self.route;
        if gap < REACH {
            route.next += 1;
            route.go_on();
            return Vec2::default();
        }
        route.stuck += STEP;
        if gap < route.best - PROGRESS {
            route.best = gap;
            route.stuck = 0.0;
        }
        (at - self.position).normalized()
    }

    /// Вбок от цели и чуть-чуть к ней.
    fn flank(&self, ahead: Vec2) -> Vec2 {
        let side = Vec2 {
            x: -ahead.y,
            y: ahead.x,
        };
        (side.normalized() * self.flank + ahead.normalized() * 0.35).normalized()
    }

    fn find_route(&mut self, world: &mut GameWorld) {
        let goal = self.goal;
        self.route.reset();
        self.route.end = goal;
        let (from, to) = (spot(self.position), spot(goal));
        if !inside(from) || !inside(to) {
            self.route.lost = true;
            return;
        }
        let paths = &mut world.paths;
        let free = |paths: &Paths, cell| match paths.is_solid(cell) {
            true => free_near(paths, cell),
            false => Some(cell),
        };
        let (Some(from), Some(open)) = (free(paths, from), free(paths, to)) else {
            self.route.lost = true;
            return;
        };
        if open != to {
            self.route.end = middle(open);
        }
        if self.is_on_raid() && is_near(from, open) {
            // Общий поиск на две клетки не запрыгивает, а налёт идёт той дорогой, по которой выбран
            // вход. Дороги нет — тень идёт к стене дома, а не обыскивает весь мир.
            let cells = world.raid_ground().route(from, open);
            return self.take_route(cells);
        }
        let mut cells = Vec::new();
        if !self.flies() {
            cells = walk(paths, from, open);
        }
        if cells.len() <= 1 {
            cells = paths.find(from, open);
        }
        if !self.flies() && cells.len() > 1 && !can_step(paths, cells[0], cells[1]) {
            cells = detour(paths, from, open).unwrap_or(cells);
        }
        self.take_route(cells);
    }

    fn take_route(&mut self, mut cells: Vec<Cell>) {
        self.route.lost = cells.is_empty();
        if !cells.is_empty() {
            self.route.target = self.goal;
            cells.truncate(LONGEST);
            self.route.start = cells.remove(0);
            self.route.cells = cells;
        }
    }

    /// Можно ли прыгнуть в клетку над головой. Тень без лап висит и так.
    pub(super) fn can_climb(&self, world: &GameWorld) -> bool {
        let next = self.route.cells.get(self.route.next);
        let floor = |&Cell { x, y }: &Cell| world.space().def(x, y + 1).solid;
        let hangs = self.kind == Shadow::Shade || self.takes_last_leap();
        next.is_some_and(floor) || hangs
    }
}
