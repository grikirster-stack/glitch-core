//! Как червь ползёт (`GiantWorm._crawl` и `_follow_route`): вдоль стен и сквозь мягкую породу, а камень,
//! руду, постройки и воду обходит.

use super::{Wild, DOT, DOTS, DOWN, LEFT};
use crate::{
    body::{cell_of, center},
    catalog::{balance::*, Tile},
    math::Vec2,
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::{GameWorld, STEP},
    worldgen::Cell,
    worm::Breed,
};
use alloc::vec::Vec;
use core::f64::consts::{PI, TAU};

use super::reach::WAYS;

/// Клетку на столько пикселей впереди головы он проверяет и грызёт.
const AHEAD: f64 = 9.0;
/// Куда ещё повернуть, если прямо не проползти, радианы.
const TURNS: [f64; 8] = [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, PI];
/// Дорогу к котику ищет заново через столько секунд.
const ROUTE: f64 = 0.75;
/// Голова поворачивает за шаг на столько от разницы, а сильнее чем на `BACK` назад — сразу.
const TURNING: f64 = 6.0;
const BACK: f64 = -0.3;
/// Зажат со всех сторон — пробует другую через столько секунд.
const STUCK: f64 = 0.5;
/// Темноту он ищет на столько клеток от головы.
const DARK: i32 = 4;

/// Дорога по клеткам, ближняя в конце, когда искать её заново и куда она ведёт.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Route {
    cells: Vec<Cell>,
    rest: f64,
    goal: Option<Cell>,
}

impl Route {
    /// Искать заново на следующем же шаге.
    pub fn forget(&mut self) {
        self.rest = 0.0;
    }

    pub fn len(&self) -> usize {
        self.cells.len()
    }
}

fn spot(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell { x, y }
}

impl Wild {
    /// Ползёт к точке по найденной дороге. `false` — её нет.
    pub(super) fn follow_route(&mut self, world: &mut GameWorld, goal: Vec2) -> bool {
        let goal = spot(goal);
        self.route.rest -= STEP;
        if self.route.rest <= 0.0 || self.route.goal != Some(goal) {
            self.route = Route {
                cells: self.find_route(world, spot(self.position), goal),
                rest: ROUTE,
                goal: Some(goal),
            };
        }
        let Some(&next) = self.route.cells.last() else {
            return false;
        };
        let to = center((next.x, next.y)) - self.position;
        let far = to.length();
        if far < 2.0 {
            self.route.cells.pop();
            return true;
        }
        let way = to.normalized();
        self.turn_to(way);
        if world.is_rock(next) {
            if !world.lets_worm(next) {
                // Кто-то поставил на пути камень.
                self.route.cells.clear();
                self.route.forget();
                return false;
            }
            self.gnaws += STEP;
            if self.gnaws < WORM_DIG_TIME {
                return true;
            }
            self.gnaws = 0.0;
            world.set_tile(next.x, next.y, Tile::AIR.0);
        }
        self.position = self.position + way * (WORM_SPEED * STEP).min(far);
        self.leave_trail();
        true
    }

    /// Ползёт в сторону `want`. `press` — к котику за стеной: назад он тогда не отступает, а упирается в стену
    /// мордой к нему.
    pub(super) fn crawl(&mut self, world: &mut GameWorld, want: Vec2, speed: f64, press: bool) {
        if want == Vec2::default() {
            return;
        }
        let front = |way: Vec2| spot(self.position + way * AHEAD);
        let mut best: Option<(f64, Vec2)> = None;
        for turn in TURNS {
            let way = want.rotated(turn);
            let along = way.dot(want);
            if press && along < 0.05 || !world.lets_worm(front(way)) {
                continue;
            }
            let score = along + way.dot(self.dir) * 0.3;
            if best.is_none_or(|(most, _)| score > most) {
                best = Some((score, way));
            }
        }
        let Some((_, best)) = best else {
            return self.wait_stuck(world, want, press);
        };
        let free = front(best);
        self.stuck = 0.0;
        self.turn_to(best);
        let mut ahead = spot(self.position + self.dir * AHEAD);
        if ahead != free && !world.lets_worm(ahead) {
            // Плавный поворот смотрит в камень — сразу в свободную клетку.
            self.dir = best;
            ahead = free;
        }
        if world.is_rock(ahead) {
            self.gnaws += STEP;
            if self.gnaws < WORM_DIG_TIME {
                return;
            }
            self.gnaws = 0.0;
            if !world.lets_worm(ahead) {
                return;
            }
            world.set_tile(ahead.x, ahead.y, Tile::AIR.0);
        }
        let place = self.position + self.dir * speed * STEP;
        let edge = |cells: usize, gap: f32| (cells * 16) as f32 - gap;
        self.position = Vec2 {
            x: place.x.clamp(8.0, edge(WIDTH, 8.0)),
            y: place.y.clamp(8.0, edge(HEIGHT, 24.0)),
        };
        self.leave_trail();
    }

    /// Ползти некуда. На пути к котику смотрит на него и ждёт. Породу вокруг выкопали — падает до пола.
    /// Зажат — раз в полсекунды пробует другую сторону.
    fn wait_stuck(&mut self, world: &GameWorld, want: Vec2, press: bool) {
        if press {
            return self.turn_to(want);
        }
        let here = spot(self.position);
        let below = Cell {
            y: here.y + 1,
            ..here
        };
        let is_open = !world.is_rock(here) && !world.is_rock(below);
        let is_dry = !Tile(world.cells.tile(below.x, below.y)).is_liquid();
        if is_open && is_dry && below.y < HEIGHT as i32 - 2 {
            self.position.y = (self.position.y() + WORM_FALL_SPEED * STEP) as f32;
            self.dir = self.dir.lerp(DOWN, (STEP * TURNING).min(1.0)).normalized();
            return self.leave_trail();
        }
        self.stuck += STEP;
        if self.stuck >= STUCK {
            (self.stuck, self.pause) = (0.0, 0.0);
            self.dir = Vec2::from_angle(f64::from(self.rng.randf()) * TAU);
        }
    }

    /// Повернуть голову плавно, а назад — сразу.
    pub(super) fn turn_to(&mut self, want: Vec2) {
        self.dir = if self.dir.dot(want) < BACK {
            want
        } else {
            self.dir.lerp(want, (STEP * TURNING).min(1.0)).normalized()
        };
    }

    /// Назад от головы.
    pub(super) fn back(&self) -> Vec2 {
        if self.dir == Vec2::default() {
            LEFT
        } else {
            self.dir * -1.0
        }
    }

    /// Куда уползать от света: в самую тёмную сторону, а светло везде — туда, откуда приполз.
    pub(super) fn dark_side(&self, world: &GameWorld) -> Vec2 {
        let (x, y) = cell_of(self.position);
        let back = self.back();
        let (mut best, mut least) = (back, f64::INFINITY);
        for (dx, dy) in WAYS {
            let beside = Cell {
                x: x + dx,
                y: y + dy,
            };
            if !world.lets_worm(beside) {
                continue;
            }
            let side = Vec2::new(dx.into(), dy.into()).normalized();
            let light = world.worm_light((x + dx * DARK, y + dy * DARK));
            let score = light - side.dot(back) * 0.1;
            if score < least {
                (best, least) = (side, score);
            }
        }
        best
    }

    /// Запомнить, где была голова: по этому следу лежат колечки.
    fn leave_trail(&mut self) {
        let last = self.trail.last();
        if last.is_some_and(|last| last.distance_to(self.position) < DOT) {
            return;
        }
        self.trail.push(self.position);
        let extra = self
            .trail
            .len()
            .saturating_sub(WORM_SEGMENTS as usize * DOTS + 4);
        self.trail.drain(..extra);
    }
}

impl GameWorld {
    pub(super) fn is_rock(&self, Cell { x, y }: Cell) -> bool {
        self.cells.solid(self.cells.tile(x, y))
    }

    /// Проползёт ли червь этого края через клетку: сквозь свою породу или по пустоте у стены
    /// (`GiantWorm.passable_for`).
    pub(super) fn lets_worm(&self, cell: Cell) -> bool {
        self.building_at(cell).is_none() && self.suits_worm(cell, &Breed::of(self.land.biome))
    }

    /// То же для клетки без построек.
    pub(super) fn suits_worm(&self, cell @ Cell { x, y }: Cell, breed: &Breed) -> bool {
        const AROUND: [(i32, i32); 6] = [(0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, 1)];
        let is_inside = (1..WIDTH as i32 - 1).contains(&x) && (1..HEIGHT as i32 - 1).contains(&y);
        let tile = Tile(self.cells.tile(x, y));
        if !is_inside || tile == Tile::WATER {
            return false;
        }
        if tile == Tile::LAVA {
            return breed.swims;
        }
        if self.is_rock(cell) {
            let def = self.catalog.tile(tile);
            let is_soft = def.dig && def.hard <= WORM_DIG_MAX_HARD;
            return (is_soft || breed.digs.contains(&tile)) && !self.land.is_protected(x, y);
        }
        AROUND.iter().any(|(dx, dy)| {
            self.is_rock(Cell {
                x: x + dx,
                y: y + dy,
            })
        })
    }
}
