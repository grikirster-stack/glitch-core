//! Одна птица: кружит у котика, ныряет к нему и набирает высоту. Дом, дерево и скала ей не помеха:
//! под навесом она сжимает круг до места, откуда видно котика, стену облетает по клеткам, а закрылся
//! он в доме или ушёл в пещеру — ждёт над крышей.

use super::GameWorld;
use crate::{
    body::{cell_of, center, Space, Walker, TILE},
    catalog::balance::{
        BIRD_ALT_MAX, BIRD_ALT_MIN, BIRD_DROP_ELYTRA, BIRD_HP, BIRD_SPEED, BIRD_SWOOP_GAP,
        BIRD_SWOOP_SPEED,
    },
    math::{ceil, cos, sin, Vec2},
    path::Paths,
    rng::Rng,
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::STEP,
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

const SIZE: Vec2 = Vec2 { x: 10.0, y: 6.0 };
const ACCEL: f64 = 520.0;
/// Дальше стольких пикселей от котика птица перелетает к нему сразу.
const LEASH: f64 = 900.0;
/// Сколько секунд длится нырок, набор высоты после него и испуг.
const SWOOP: f64 = 2.2;
const CLIMB: f64 = 1.6;
const FLEE: f64 = 1.4;
/// Улетает и пропадает, поднявшись на столько клеток над землёй.
const LEAVE_ALT: f64 = 22.0;
/// Упёрлась утром в навес дольше этого — дальше летит сквозь него.
const LEAVE_STUCK: f64 = 0.6;
/// Столько секунд виден удар.
const HURT: f64 = 0.25;
/// Голова котика от его середины: её птица ищет глазами.
const HEAD: Vec2 = Vec2 { x: 0.0, y: -8.0 };
/// Осматривается раз в столько секунд, а прямую проверяет через столько пикселей.
const LOOK_GAP: f64 = 0.2;
const LOOK_STEP: f64 = 8.0;
/// Дорога в обход стен служит столько секунд. Дороги нет — снова её ищут нескоро: из дома над
/// большой шахтой поиск долгий.
const WAY_GAP: f64 = 0.6;
const SHUT_GAP: f64 = 4.0;
/// На столько клеток вперёд птица смотрит, срезая углы.
const WAY_AHEAD: usize = 12;
/// Дорога длиннее прямой больше чем на столько клеток — котик закрыт.
const WAY_EXTRA: i32 = 48;
/// Крышу над котиком ищут не выше стольких клеток.
const ROOF_LOOK: i32 = 40;

/// Чем птица занята.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Flight {
    Circle,
    Swoop,
    Climb,
    Flee,
    /// Рассвет, или её отпустили из сачка.
    Leave,
}

/// Круг над котиком. Стены рядом делают его уже.
#[derive(Clone, Copy, Debug, State)]
struct Ring {
    /// Где на круге ведущая точка, радианы.
    phase: f64,
    radius: f64,
    /// На сколько клеток он выше котика.
    rise: f64,
    y: f64,
    /// Точка, из которой виден весь круг, и какая доля радиуса свободна.
    hub: Vec2,
    reach: f64,
}

impl Ring {
    /// Ведущая точка полного круга, без стен.
    fn full(&self, anchor: Vec2) -> Vec2 {
        Vec2::new(
            anchor.x() + cos(self.phase) * self.radius,
            self.y + sin(self.phase * 2.0) * 18.0,
        )
    }

    fn point(&self, anchor: Vec2) -> Vec2 {
        let full = self.full(anchor);
        if self.reach >= 1.0 {
            full
        } else {
            self.hub.lerp(full, self.reach)
        }
    }

    /// Круг над точкой `focus` на высоте `y`. Низкий потолок прижимает его середину, стена сбоку
    /// сжимает: ведущая точка всегда видна из середины.
    fn settle(&mut self, space: &Space, anchor: Vec2, focus: Vec2, y: f64) {
        self.y = y;
        let over = Vec2::new(focus.x(), y);
        self.hub = focus.lerp(over, free_part(space, focus, over));
        let full = self.full(anchor);
        self.reach = free_part(space, self.hub, full);
        if self.reach < 1.0 {
            // Из-под навеса дальше видно от самого котика: проём сбоку, край карниза.
            let low = free_part(space, focus, full);
            if low * focus.distance_to(full) > self.reach * self.hub.distance_to(full) {
                (self.hub, self.reach) = (focus, low);
            }
        }
    }
}

/// Дорога в обход стен, от цели к птице.
#[derive(Clone, Debug, Default, State)]
struct Way {
    cells: Vec<Cell>,
    /// Сколько клеток от цели ещё впереди.
    left: usize,
    goal: Option<Cell>,
    /// Сколько секунд она ещё служит.
    time: f64,
    /// Точка, к которой лететь сейчас. `None` — прямо на круг.
    via: Option<Vec2>,
}

impl Way {
    /// Ищут с той стороны, которая может быть закрыта: котик в доме или птица в ловушке. Тогда
    /// «дороги нет» — это обход комнаты, а не всего неба.
    fn search(&mut self, paths: &mut Paths, me: Cell, goal: Cell, from_bird: bool) {
        self.time = WAY_GAP;
        self.goal = Some(goal);
        self.cells = if from_bird {
            let mut cells = paths.find(me, goal);
            cells.reverse();
            cells
        } else {
            paths.find(goal, me)
        };
        let straight = (goal.x - me.x).abs().max((goal.y - me.y).abs());
        if self.cells.len() as i32 > straight + WAY_EXTRA {
            self.cells.clear();
        }
        self.left = self.cells.len();
    }

    /// Самая близкая к цели клетка дороги, до которой открыта прямая.
    fn ahead(&mut self, space: &Space, from: Vec2) -> Option<Vec2> {
        let near = self.left.saturating_sub(WAY_AHEAD + 1);
        for i in near..self.left {
            let Cell { x, y } = self.cells[i];
            let at = center((x, y));
            if is_open(space, from, at) {
                self.left = i + 1;
                return Some(at);
            }
        }
        None
    }
}

#[derive(Clone, Debug, State)]
pub struct Bird {
    pub position: Vec2,
    pub velocity: Vec2,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub flight: Flight,
    /// Фаза взмаха крыльев.
    pub flap: f64,
    /// Сколько секунд ещё виден удар.
    pub hurt: f64,
    /// Поймана сачком и отпущена: больше её не поймать и не сбить.
    pub is_free: bool,
    hp: f64,
    /// Сколько секунд она этим занята.
    time: f64,
    /// Где она в последний раз видела котика. Смотрит раз в секунду.
    anchor: Vec2,
    anchor_left: f64,
    ring: Ring,
    way: Way,
    /// Через сколько секунд осмотрится и сколько ещё не ищет дорогу к закрытому котику.
    look_left: f64,
    shut_left: f64,
    /// Видит котика, ждёт над крышей, заперта сама.
    sees: bool,
    waits: bool,
    is_caged: bool,
    /// Через сколько секунд нырнёт и куда.
    swoop_left: f64,
    prey: Vec2,
    /// Сколько секунд упирается в навес, улетая.
    stuck: f64,
    rng: Rng,
}

/// Помещается ли птица в этой точке. Шлюз ей стена, даже открытый.
fn fits(space: &Space, at: Vec2) -> bool {
    !space.blocked(Walker::Phantom, at, SIZE)
}

/// Какую долю отрезка птица пролетит по прямой, не задев стен.
fn free_part(space: &Space, from: Vec2, to: Vec2) -> f64 {
    let steps = ceil(from.distance_to(to) / LOOK_STEP).max(1);
    let share = |i: i32| f64::from(i) / f64::from(steps);
    let wall = (1..=steps).find(|&i| !fits(space, from.lerp(to, share(i))));
    wall.map_or(1.0, |i| share(i - 1))
}

fn is_open(space: &Space, from: Vec2, to: Vec2) -> bool {
    free_part(space, from, to) >= 1.0
}

/// Клетка точки, а за краем мира — ближайшая к ней.
fn place(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell {
        x: x.clamp(0, WIDTH as i32 - 1),
        y: y.clamp(0, HEIGHT as i32 - 1),
    }
}

impl Bird {
    pub(super) fn new(at: Vec2, seed: u32) -> Self {
        let mut rng = Rng::new(seed.into());
        let phase = f64::from(rng.randf()) * TAU;
        let radius = rng.between(110.0, 240.0);
        let rise = rng.between(BIRD_ALT_MIN as f32, BIRD_ALT_MAX as f32);
        let swoop_left = rng.between(2.0, BIRD_SWOOP_GAP as f32);
        let flap = f64::from(rng.randf()) * TAU;
        Self {
            position: at,
            velocity: Vec2::default(),
            facing: 1,
            flight: Flight::Circle,
            flap,
            hurt: 0.0,
            is_free: false,
            hp: BIRD_HP,
            time: 0.0,
            anchor: at,
            anchor_left: 0.0,
            ring: Ring {
                phase,
                radius,
                rise,
                y: 0.0,
                hub: Vec2::default(),
                reach: 1.0,
            },
            way: Way::default(),
            look_left: 0.0,
            shut_left: 0.0,
            sees: false,
            waits: false,
            is_caged: false,
            swoop_left,
            prey: Vec2::default(),
            stuck: 0.0,
            rng,
        }
    }

    /// Птица в числах: по ним её сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 18] {
        let via = self.way.via.unwrap_or_default();
        [
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.facing.into(),
            f64::from(self.flight as u8),
            self.flap,
            self.hp,
            self.hurt,
            u8::from(self.is_free).into(),
            self.ring.phase,
            self.ring.reach,
            self.swoop_left,
            u8::from(self.sees).into(),
            u8::from(self.waits).into(),
            u8::from(self.is_caged).into(),
            via.x(),
            via.y(),
        ]
    }

    /// Состояние случая этой птицы.
    pub fn rolls(&self) -> i64 {
        self.rng.state()
    }

    /// Кружит или набирает высоту: только тогда она осматривается.
    fn is_circling(&self) -> bool {
        matches!(self.flight, Flight::Circle | Flight::Climb)
    }

    fn is_fast(&self) -> bool {
        matches!(self.flight, Flight::Swoop | Flight::Flee)
    }

    fn turn(&mut self, flight: Flight) {
        self.flight = flight;
        (self.time, self.look_left) = (0.0, 0.0);
    }

    /// Удар котика, который стоит в точке `from`. `true` — птица сбита.
    pub(super) fn hurt(&mut self, damage: f64, from: Vec2) -> bool {
        self.hp -= damage;
        self.hurt = HURT;
        if self.hp <= 0.0 {
            return true;
        }
        self.facing = if self.position.x >= from.x { 1 } else { -1 };
        self.turn(Flight::Flee);
        false
    }

    /// Роняет ли она элитры.
    pub(super) fn has_elytra(&mut self) -> bool {
        self.rng.chance(BIRD_DROP_ELYTRA)
    }

    /// Отпущена из сачка: летит вверх сквозь любой навес.
    pub(super) fn let_go(&mut self) {
        self.is_free = true;
        (self.hurt, self.stuck) = (0.0, LEAVE_STUCK);
        self.turn(Flight::Leave);
    }

    /// Ход птицы. `false` — она улетела.
    pub(super) fn step(&mut self, world: &mut GameWorld) -> bool {
        self.hurt = (self.hurt - STEP).max(0.0);
        self.time += STEP;
        self.flap += STEP * if self.is_fast() { 15.0 } else { 9.0 };
        if self.flight != Flight::Leave && !world.clock.is_night() {
            self.turn(Flight::Leave);
        }
        self.anchor_left -= STEP;
        if self.anchor_left <= 0.0 {
            self.anchor_left = 1.0;
            let near = world.cat_near(self.position, |hero| !hero.is_dead());
            if let Some(who) = near {
                self.anchor = world.cat(who).position;
            }
        }
        for timer in [&mut self.look_left, &mut self.way.time, &mut self.shut_left] {
            *timer -= STEP;
        }
        if self.look_left <= 0.0 && self.is_circling() {
            self.look(world);
        }
        let want = self.steer(world);
        self.velocity = self.velocity.move_toward(want, ACCEL * STEP);
        self.fly(world);
        self.flight != Flight::Leave || !self.is_high(world)
    }

    /// Куда и с какой скоростью птица хочет лететь.
    fn steer(&mut self, world: &GameWorld) -> Vec2 {
        let ahead = self.aim(world) - self.position;
        let speed = if self.is_fast() {
            BIRD_SWOOP_SPEED
        } else {
            BIRD_SPEED
        };
        if let Some(via) = self.way.via.filter(|_| self.is_circling()) {
            // Облёт стены: точно по дороге, у поворота медленнее. Долетела — смотрит дальше.
            if self.position.distance_to(via) < 8.0 {
                self.look_left = 0.0;
            }
            return (ahead * 6.0).limit_length(speed);
        }
        let mut want = if ahead.length() < 6.0 {
            Vec2::default()
        } else {
            ahead.limit_length(1.0) * speed
        };
        want.y = (want.y() + sin(self.flap * 0.5) * 14.0) as f32;
        want
    }

    fn fly(&mut self, world: &GameWorld) {
        let motion = self.velocity * STEP;
        let leaves = self.flight == Flight::Leave;
        // Застряла утром под навесом — улетает сквозь него: стая обязана покинуть мир до полудня.
        if leaves && self.stuck >= LEAVE_STUCK {
            self.position = self.position + motion;
            return;
        }
        let space = world.space();
        let moved = space.move_body(Walker::Phantom, self.position, motion, SIZE);
        self.position = moved.position;
        let hits = moved.hit_x || moved.hit_y;
        if leaves && hits {
            self.stuck += STEP;
        }
        if self.is_circling() && !self.is_caged {
            // Дорога известна: задела стену — скользит вдоль неё.
            if moved.hit_x {
                self.velocity.x = 0.0;
            }
            if moved.hit_y {
                self.velocity.y = 0.0;
            }
        } else if hits {
            if moved.hit_y && self.velocity.y < 0.0 {
                // Потолок над головой: вверх не пробиться — в сторону, пока не выйдет из-под навеса.
                self.velocity = Vec2::new(f64::from(self.facing) * BIRD_SPEED * 1.5, 0.0);
            } else {
                // Упёрлась в склон или дерево: вверх, нырок сорван.
                self.velocity.y = -BIRD_SPEED as f32;
            }
            if moved.hit_x {
                self.facing = -self.facing;
            }
            if self.flight == Flight::Swoop {
                self.turn(Flight::Climb);
            }
        }
        if self.velocity.x() < -6.0 {
            self.facing = -1;
        } else if self.velocity.x() > 6.0 {
            self.facing = 1;
        }
    }

    /// Поднялась так высоко, что её уже не видно.
    fn is_high(&self, world: &GameWorld) -> bool {
        self.position.y() < world.ground_y(self.position.x()) - LEAVE_ALT * TILE
    }

    /// Точка, к которой птица летит на этом шаге.
    fn aim(&mut self, world: &GameWorld) -> Vec2 {
        let ahead = f64::from(self.facing);
        match self.flight {
            Flight::Leave => return self.position.offset(ahead * 60.0, -200.0),
            Flight::Flee => {
                if self.time > FLEE {
                    self.turn(Flight::Circle);
                }
                return self.position.offset(ahead * 80.0, -120.0);
            }
            Flight::Swoop => {
                if self.time > SWOOP || self.position.distance_to(self.prey) < 10.0 {
                    self.turn(Flight::Climb);
                }
                return self.prey;
            }
            Flight::Climb => {
                if self.time > CLIMB {
                    self.turn(Flight::Circle);
                }
                return self.next_stop();
            }
            Flight::Circle => {}
        }
        // Ведущая точка бежит по эллипсу над котиком.
        self.ring.phase += STEP * BIRD_SPEED / self.ring.radius.max(60.0);
        if self.position.distance_to(self.anchor) > LEASH {
            let above = -self.ring.rise * TILE;
            self.position = world.clear_air(self.anchor.offset(ahead * 420.0, above));
            self.look_left = 0.0;
        }
        self.swoop_left -= STEP;
        // Пора нырять. Котика не видно — нырнёт, как увидит, а закрылся он — ждёт до следующего раза.
        if self.swoop_left <= 0.0 && (self.sees || self.waits) {
            self.swoop_left = BIRD_SWOOP_GAP * self.rng.between(0.6, 1.4);
            if self.sees {
                let head = self.anchor + HEAD;
                let prey = self.anchor.offset(self.rng.between(-24.0, 24.0), -18.0);
                self.prey = head.lerp(prey, free_part(&world.space(), head, prey));
                self.turn(Flight::Swoop);
                return self.prey;
            }
        }
        self.next_stop()
    }

    /// Ведущая точка круга — или место, откуда к ней открыта дорога.
    fn next_stop(&self) -> Vec2 {
        self.way.via.unwrap_or(self.ring.point(self.anchor))
    }

    /// Осмотреться: видно ли котика, где кружить и как туда долететь.
    fn look(&mut self, world: &mut GameWorld) {
        // У каждой птицы свой шаг: осмотры стаи не приходятся на один кадр.
        self.look_left = LOOK_GAP * (0.75 + 0.5 * (self.ring.radius % 1.0));
        let head = self.anchor + HEAD;
        let ground = world.ground_y(self.anchor.x());
        let above = self.ring.rise * TILE;
        let is_outside = self.anchor.y() <= ground + 2.0 * TILE && fits(&world.space(), head);
        self.sees = is_outside && is_open(&world.space(), self.position, head);
        if self.is_caged && !self.sees && self.shut_left > 0.0 {
            return;
        }
        if self.sees || is_outside && self.shut_left <= 0.0 {
            let y = ground.min(self.anchor.y()) - above;
            self.ring.settle(&world.space(), self.anchor, head, y);
            if self.find_way(world, head, self.is_caged) {
                (self.waits, self.is_caged) = (false, false);
                return;
            }
            self.shut_left = SHUT_GAP;
        }
        // В пещеру и в закрытый дом птица не полезет: кружит над крышей.
        self.waits = true;
        let roof = world.roof_over(self.anchor);
        let over = world.clear_air(Vec2::new(self.anchor.x(), roof - 0.5 * TILE));
        self.ring
            .settle(&world.space(), self.anchor, over, roof - above);
        self.is_caged = !self.find_way(world, over, true);
        if self.is_caged {
            self.shut_left = SHUT_GAP;
        }
    }

    /// Как попасть на круг у точки `focus`: прямо, к его середине, к самой точке или в обход стен.
    /// `false` — дороги нет.
    fn find_way(&mut self, world: &mut GameWorld, focus: Vec2, from_bird: bool) -> bool {
        self.way.via = None;
        let space = world.space();
        let from = self.position;
        if is_open(&space, from, self.ring.point(self.anchor)) {
            return true;
        }
        let mut stops = [self.ring.hub, focus].into_iter();
        self.way.via = stops.find(|&stop| is_open(&space, from, stop));
        if self.way.via.is_some() {
            return true;
        }
        let goal = place(focus);
        if self.way.time > 0.0 && self.way.goal == Some(goal) {
            self.way.via = self.way.ahead(&space, from);
        }
        if self.way.via.is_none() {
            self.way
                .search(&mut world.paths, place(from), goal, from_bird);
            self.way.via = self.way.ahead(&world.space(), from);
        }
        self.way.via.is_some()
    }
}

impl GameWorld {
    /// Верх земли в этом столбце, пиксели.
    fn ground_y(&self, x: f64) -> f64 {
        let Cell { x, .. } = place(Vec2::new(x, 0.0));
        f64::from(self.land.surface[x as usize]) * TILE
    }

    /// Ближайшее к точке место, где птице есть место: над землёй, а не в пещере склона, и не в
    /// небесном острове.
    pub(super) fn clear_air(&self, mut at: Vec2) -> Vec2 {
        let (half, space) = (SIZE.x() * 0.5, self.space());
        at.x = at.x().clamp(half, WIDTH as f64 * TILE - half) as f32;
        at.y = at.y().min(self.ground_y(at.x()) - 0.5 * TILE) as f32;
        while !fits(&space, at) {
            at.y -= TILE as f32;
        }
        at
    }

    /// Верх крыши над точкой: дома, скалы или кроны, пока над ними не откроется небо, где стае есть
    /// место кружить. Крыши нет — сама точка или земля над пещерой.
    fn roof_over(&self, at: Vec2) -> f64 {
        let base = at.y().min(self.ground_y(at.x()));
        let from = place(Vec2::new(at.x(), base));
        let mut top = None;
        for y in (0..=from.y).rev().take(ROOF_LOOK as usize) {
            if self.paths.is_solid(Cell { x: from.x, y }) {
                top = Some(y);
            } else if top.is_some_and(|top| f64::from(top - y) > BIRD_ALT_MAX + 2.0) {
                break;
            }
        }
        top.map_or(base, |top| f64::from(top) * TILE)
    }
}
