//! Бегство: от света, от испуга и отход волны.

use super::{breath::AWAY, middle, spot, Phantom, STEP};
use crate::state::State;
use crate::{math::Vec2, night::Shadow, path::Paths, world::GameWorld, worldgen::Cell};

/// Беглец, над которым навис тот, от кого он бежит, стороны не меняет.
const COMMIT: f64 = 48.0;
/// На столько клеток беглец смотрит вперёд. Яма шире — уже низина.
const AHEAD: i32 = 12;
/// Ступеньку в столько клеток он берёт прыжком.
const HOP: i32 = 2;
/// Столько клеток до преграды — пора поворачивать.
const TURN: i32 = 2;
/// Сзади места меньше — это карман, в нём беглец стоит, а не мечется.
const POCKET: i32 = 6;
const LOOK_PERIOD: f64 = 0.25;
/// Столько секунд на месте — тоже преграда.
const STILL: f64 = 0.5;
/// Рой, которому некуда лететь, висит чуть дальше, чем нужно отойти.
const AWAY_AIR: f64 = 216.0;
/// Место появления ближе стольких пикселей стороны не подсказывает.
const SIDE_MIN: f64 = 32.0;
/// Настолько далеко тень ищет темноту в своём ряду.
const DARK_REACH: i32 = 18;
const DOWN: Cell = Cell { x: 0, y: 1 };
const UP: Cell = Cell { x: 0, y: -1 };

#[derive(Clone, Debug, Default, State)]
pub(super) struct Fear {
    /// Сколько ещё бежать, что бы ни было вокруг, и от какой точки.
    pub left: f64,
    pub from: Option<Vec2>,
    /// Это отход волны, удар его не обрывает.
    pub wave: bool,
    /// С какой стороны от базы повиснет рой.
    side: f64,
    /// Шагов в отходе за всю жизнь. На первом дороги ещё не ищут.
    steps: u32,
    /// Клетка, из которой тень только что ушла от света.
    last: Option<Cell>,
    pub run: Run,
}

impl Fear {
    pub fn calm(&mut self) {
        self.left = 0.0;
        self.from = None;
    }

    pub fn fade(&mut self) {
        self.left = (self.left - STEP).max(0.0);
        self.wave &= self.left > 0.0;
    }

    pub fn count(&mut self, kind: Shadow) {
        if kind != Shadow::Swarm {
            self.steps = self.steps.saturating_add(1);
        }
    }

    pub fn starts(&self) -> bool {
        self.steps <= 1
    }
}

/// Бег по земле без дороги: беглец держит сторону, перепрыгивает ступеньки, а у стены, глубокой
/// воды и ямы разворачивается и пробегает мимо того, от кого бежит.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Run {
    /// Куда: −1 — влево, 1 — вправо, 0 — не бежит.
    side: i32,
    /// Пробегает мимо того, от кого бежит.
    past: bool,
    /// Дальше хода нет, стоит и ждёт.
    shut: bool,
    /// Столбец, в котором уже посмотрел вперёд, и когда посмотреть снова.
    column: Option<i32>,
    look: f64,
    /// Где топчется и сколько секунд.
    x: f64,
    still: f64,
}

impl Run {
    pub fn stop(&mut self) {
        self.side = 0;
    }

    fn turn(&mut self, side: i32, past: bool, x: f64) {
        *self = Self {
            side,
            past,
            shut: false,
            column: None,
            look: self.look,
            x,
            still: 0.0,
        };
    }
}

fn shift(cell: Cell, by: Cell) -> Cell {
    Cell {
        x: cell.x + by.x,
        y: cell.y + by.y,
    }
}

impl Phantom {
    /// Бежать столько секунд от точки `from`: сирена, взрыв, рык.
    pub(in crate::world) fn scare(&mut self, seconds: f64, from: Vec2) {
        self.flee(seconds, from, false);
    }

    /// Отойти от точки `from`. Подход к герою на этом кончается.
    pub(in crate::world) fn retreat(&mut self, seconds: f64, from: Vec2) {
        self.flee(seconds, from, true);
        self.approach = 0.0;
        self.bold = false;
    }

    fn flee(&mut self, seconds: f64, from: Vec2, wave: bool) {
        let fear = &mut self.fear;
        fear.left = fear.left.max(seconds);
        if !fear.wave {
            fear.side = 0.0;
        }
        fear.wave = wave;
        fear.from = Some(from);
        self.mood = super::Mood::Flee;
        self.prey = None;
    }

    // ---------------------------------------------------------------- БЕГ

    pub(super) fn run(&mut self, world: &GameWorld) -> Vec2 {
        let x = self.position.x();
        let away = self.fear.from.map_or(0.0, |from| x - from.x());
        let side = (away as i32).signum();
        let run = &mut self.fear.run;
        if run.side == 0 {
            run.turn(if side == 0 { self.facing } else { side }, false, x);
        } else if away.abs() >= COMMIT {
            if side == run.side {
                run.past = false;
            } else if !run.past {
                run.turn(side, false, x);
            }
        }
        run.look -= STEP;
        let column = spot(self.position).x;
        if run.column != Some(column) || run.look <= 0.0 {
            run.column = Some(column);
            run.look = LOOK_PERIOD;
            let side = run.side;
            let (foot, tall) = (self.foot(world), self.tall());
            let shut = world.runway(foot, side, tall) < TURN;
            let run = &mut self.fear.run;
            run.shut = shut;
            // Далеко отбежал или сзади карман — ждёт тут, иначе бежит обратно.
            if shut && away.abs() < AWAY && world.runway(foot, -side, tall) >= POCKET {
                run.turn(-side, true, x);
            }
        }
        let run = &mut self.fear.run;
        if run.shut {
            return self.position;
        }
        if self.frozen || (x - run.x).abs() > 4.0 {
            run.x = x;
            run.still = 0.0;
        } else {
            run.still += STEP;
            if run.still > STILL {
                run.turn(-run.side, true, x);
            }
        }
        self.position.offset(f64::from(run.side) * 64.0, 0.0)
    }

    /// Откуда беглец смотрит вперёд: в прыжке — с клетки, куда упадёт.
    pub(super) fn foot(&self, world: &GameWorld) -> Cell {
        let mut cell = spot(self.position);
        while !self.on_ground && is_open(&world.paths, shift(cell, DOWN)) {
            cell.y += 1;
        }
        cell
    }

    // ---------------------------------------------------------------- ОТ СВЕТА

    pub(super) fn flee_air(&self) -> Vec2 {
        let from = self.fear.from.unwrap_or(middle(spot(self.position)));
        let mut away = self.position - from;
        if away.x * away.x + away.y * away.y < 4.0 {
            away = Vec2::new(1.0, 0.0);
        }
        if away.x().abs() < 8.0 {
            away.x = if self.facing >= 0 { 16.0 } else { -16.0 };
        }
        self.position + away.normalized() * 90.0
    }

    /// Пеший уходит в темноту по своему ряду, а вверх и вниз — только если вбок хода нет.
    pub(super) fn flee_light(&mut self, world: &GameWorld) -> Vec2 {
        const CLIMBS: [(i32, i32); 6] = [(-1, -1), (1, -1), (-1, 1), (1, 1), (0, -1), (0, 1)];
        const SIDES: [(i32, i32); 2] = [(-1, 0), (1, 0)];
        let here = spot(self.position);
        let origin = self.fear.from.unwrap_or(middle(here));
        let last = self.fear.last;
        let best = self
            .dark_row(world, here, origin)
            .or_else(|| flee_step(world, here, &CLIMBS, origin, last))
            .or_else(|| flee_step(world, here, &SIDES, origin, None));
        let Some(best) = best else {
            let side = if self.facing >= 0 { 16.0 } else { -16.0 };
            return self.position.offset(side, 0.0);
        };
        if best != here {
            self.fear.last = Some(here);
        }
        middle(best)
    }

    /// Дальняя тёмная клетка своего ряда. Две стены подряд ещё не тупик, за ними может быть ход.
    fn dark_row(&self, world: &GameWorld, here: Cell, origin: Vec2) -> Option<Cell> {
        let flee = self.kind.spec().light_flee;
        let mut best = None;
        let mut score = f64::NEG_INFINITY;
        for side in [-1, 1] {
            let mut walls = 0;
            for step in 1..=DARK_REACH {
                let cell = shift(
                    here,
                    Cell {
                        x: side * step,
                        y: 0,
                    },
                );
                if !super::route::inside(cell) {
                    break;
                }
                if !is_open(&world.paths, cell) {
                    walls += 1;
                    if walls > 2 {
                        break;
                    }
                    continue;
                }
                walls = 0;
                if !has_floor(&world.paths, cell) || Some(cell) == self.fear.last {
                    continue;
                }
                let light = world.lights.at(cell.x, cell.y);
                let dark = light <= flee;
                let mut worth = middle(cell).distance_to(origin) - light * 48.0;
                if dark {
                    worth += 400.0;
                }
                if worth > score {
                    score = worth;
                    best = Some(cell);
                }
                if dark && step >= 3 {
                    break;
                }
            }
        }
        best
    }

    // ---------------------------------------------------------------- ВОЛНА

    /// Отходят к вентиляции, которая далеко от базы, — туда, откуда пришли.
    pub(super) fn wave_goal(&mut self, world: &GameWorld) -> Vec2 {
        let origin = self.fear.from.unwrap_or(self.position);
        let mut best = (f64::INFINITY, None);
        let mut loose = best;
        for &vent in &world.land.vents {
            let at = middle(vent);
            if at.distance_to(origin) + 8.0 < AWAY {
                continue;
            }
            let gap = self.position.distance_to(at);
            if gap < 24.0 {
                continue;
            }
            if gap < loose.0 {
                loose = (gap, Some(at));
            }
            if gap < best.0 && is_reachable(&world.paths, vent) {
                best = (gap, Some(at));
            }
        }
        if let Some(at) = best.1.or(loose.1) {
            return at.offset(0.0, 5.0);
        }
        let side = if self.position.x() >= origin.x() {
            1.0
        } else {
            -1.0
        };
        if self.flies() {
            return self.wave_goal_air(world, origin, side);
        }
        self.position.offset(AWAY * side, 0.0)
    }

    /// Рой без вентиляции повисает по ту сторону базы, откуда пришёл. Сторону он выбирает раз
    /// за отход, иначе метался бы между постройками.
    fn wave_goal_air(&mut self, world: &GameWorld, origin: Vec2, side: f64) -> Vec2 {
        let mut at = self.anchor(world);
        if near(at, self.position) {
            at = origin;
        }
        if self.fear.side == 0.0 {
            let home = self.birth.x() - at.x();
            self.fear.side = if home.abs() < SIDE_MIN {
                side
            } else {
                home.signum()
            };
        }
        let side = self.fear.side;
        let off = AWAY_AIR.max(side * (self.position.x() - at.x()));
        Vec2::new(at.x() + side * off, self.position.y())
    }
}

/// is_equal_approx у векторов: обе составляющие, в f32.
fn near(a: Vec2, b: Vec2) -> bool {
    let same = |a: f32, b: f32| {
        const EPSILON: f32 = 0.00001;
        a == b || (a - b).abs() < (EPSILON * a.abs()).max(EPSILON)
    };
    same(a.x, b.x) && same(a.y, b.y)
}

/// Сюда пеший может шагнуть: клетка внутри мира и не стена.
fn is_open(paths: &Paths, cell: Cell) -> bool {
    super::route::inside(cell) && !paths.is_solid(cell)
}

fn has_floor(paths: &Paths, cell: Cell) -> bool {
    paths.is_solid(shift(cell, DOWN))
}

/// Вентиляция открыта, и рядом есть на что встать.
fn is_reachable(paths: &Paths, vent: Cell) -> bool {
    let floor = |(dx, dy): (i32, i32)| has_floor(paths, shift(vent, Cell { x: dx, y: -dy }));
    let around = (0..4).flat_map(|dy| (-2..3).map(move |dx| (dx, dy)));
    is_open(paths, vent) && around.into_iter().any(floor)
}

/// Лучшая соседняя клетка: темнее и дальше от `origin`. `last` — туда не возвращаться.
fn flee_step(
    world: &GameWorld,
    here: Cell,
    steps: &[(i32, i32)],
    origin: Vec2,
    last: Option<Cell>,
) -> Option<Cell> {
    let mut best = None;
    let mut score = f64::NEG_INFINITY;
    for &(x, y) in steps {
        let cell = shift(here, Cell { x, y });
        let closed = !is_open(&world.paths, cell) || y < 0 && !has_floor(&world.paths, cell);
        if closed || Some(cell) == last {
            continue;
        }
        let light = world.lights.at(cell.x, cell.y);
        let worth = middle(cell).distance_to(origin) - light * 48.0;
        if worth > score {
            score = worth;
            best = Some(cell);
        }
    }
    best
}

impl GameWorld {
    /// Сколько клеток беглец ростом `tall` пройдёт отсюда. Обрыв, с которого назад не запрыгнуть, —
    /// ход, только если внизу есть куда бежать.
    pub(super) fn runway(&self, mut cell: Cell, side: i32, tall: i32) -> i32 {
        let wet = self.is_deep(cell);
        let mut edge = None;
        for n in 0..AHEAD {
            let Some(next) = self.run_step(cell, side, tall, wet) else {
                return edge.unwrap_or(n);
            };
            if next.y - cell.y > HOP {
                edge = edge.or(Some(n));
            }
            cell = next;
        }
        AHEAD
    }

    /// Где беглец окажется в соседнем столбце: рядом, на ступеньке или под обрывом. Глубокая вода
    /// для того, кто ещё на берегу, — стена.
    fn run_step(&self, cell: Cell, side: i32, tall: i32, wet: bool) -> Option<Cell> {
        let open = |cell| is_open(&self.paths, cell);
        for up in 0..=HOP {
            let over = Cell {
                x: 0,
                y: 1 - tall - up,
            };
            if up > 0 && !open(shift(cell, over)) {
                break; // Потолок: не подпрыгнуть.
            }
            let mut next = shift(cell, Cell { x: side, y: -up });
            if !open(next) || tall > 1 && !open(shift(next, UP)) {
                continue;
            }
            while open(shift(next, DOWN)) {
                next.y += 1;
            }
            return (wet || !self.is_deep(next)).then_some(next);
        }
        None
    }

    /// Вода или лава глубже одной клетки.
    fn is_deep(&self, Cell { x, y }: Cell) -> bool {
        let space = self.space();
        space.tile(x, y).is_liquid() && space.tile(x, y - 1).is_liquid()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_turn_starts_the_run_afresh() {
        let mut run = Run {
            look: 0.1,
            still: 0.4,
            shut: true,
            ..Run::default()
        };
        run.turn(-1, true, 40.0);
        assert!(run.side == -1 && run.past && !run.shut && run.column.is_none());
        assert_eq!((run.look, run.still, run.x), (0.1, 0.0, 40.0));
    }
}
