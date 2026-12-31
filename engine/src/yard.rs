//! Колокольчик в арке и Пушок на крыльце Большого дерева (YardBell, YardNeighbour).

use crate::{
    body::{center, TILE},
    math::Vec2,
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::{GameWorld, Spell},
    worldgen::Cell,
};
use alloc::{format, string::String};

pub const NAME: &str = "Пушок-сосед";
pub const BELL_WAKE: &str = "Мур? Кто звонит? А, это ты! Залезай ко мне на крыльцо по лиане!";
const PERCH_REACH: i32 = 40;
const PERCH_EVERY: f64 = 0.5;
const NOTICE: f64 = 72.0;
const NAME_DIST: f64 = 64.0;
const DOZE_AFTER: f64 = 6.0;
pub const GONE: &str = "Пушок-сосед ушёл: от Большого дерева почти ничего не осталось. Отстрой дерево — и он вернётся.";
pub const BACK: &str = "Пушок-сосед вернулся на Большое дерево!";

/// Такая же подпись, как у реплик Мурграда (Village.note_pack).
pub fn note(line: &str) -> String {
    format!("{NAME}: {line}")
}

pub const SAY_TIME: f64 = 8.0;

/// Весь двор пропадает, когда разбирают опоры Большого дерева.
pub fn visible(world: &GameWorld) -> bool {
    world.land.has_yard && world.yard_stands()
}

/// Низ столбика стоит на настиле в клетке слева от лагеря.
pub fn bell_pos(camp: Cell) -> Vec2 {
    center((camp.x, camp.y)).offset(-TILE, TILE * 0.5)
}

pub fn bell_center(camp: Cell) -> Vec2 {
    bell_pos(camp).offset(5.0, -10.0)
}

pub fn near(camp: Cell, hero: Vec2, stands: bool) -> bool {
    stands && hero.distance_to(bell_center(camp)) <= 28.0
}

/// Середина батута слева от лагеря, верхний слой: он в три клетки шириной и в два слоя толщиной.
pub fn trampoline(camp: Cell) -> Cell {
    Cell {
        x: camp.x - 16,
        y: camp.y + 1,
    }
}

pub fn home(camp: Cell) -> Cell {
    Cell {
        x: camp.x - 5,
        y: camp.y - 10,
    }
}

fn stand_pos(cell: Cell) -> Vec2 {
    center((cell.x, cell.y)).offset(0.0, TILE * 0.5 - 11.0)
}

/// Если пол разобрали, сначала ищем опору ниже. Если заложили крыльцо,
/// сначала ищем выше. Клетка Пушка и пол под ней должны быть внутри мира.
pub fn perch(home: Cell, solid: impl Fn(Cell) -> bool) -> Cell {
    let Cell { x, y } = home;
    if !(0..WIDTH as i32).contains(&x) {
        return home;
    }
    let fits = |y: i32| {
        (0..HEIGHT as i32 - 1).contains(&y) && !solid(Cell { x, y }) && solid(Cell { x, y: y + 1 })
    };
    if fits(y) {
        return home;
    }
    let blocked = y >= HEIGHT as i32 || y >= 0 && solid(home);
    let first = if blocked { -1 } else { 1 };
    for dir in [first, -first] {
        for distance in 1..=PERCH_REACH {
            let row = y.saturating_add(dir * distance);
            if fits(row) {
                return Cell { x, y: row };
            }
        }
    }
    home
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Neighbour {
    pub pos: Vec2,
    pub facing: i32,
    pub breath: f64,
    pub awake: bool,
    pub show_name: bool,
    /// Кому принадлежит ответ, пока его ещё читают.
    pub(crate) answers: Option<i64>,
    pub(crate) tip: u8,
    pub say: String,
    pub say_t: f64,
    pub rings: u32,
    pub spell: Option<Spell>,
    perch_t: f64,
    doze_t: f64,
}

impl Neighbour {
    pub fn new(camp: Cell) -> Self {
        Self {
            pos: stand_pos(home(camp)),
            facing: -1,
            breath: 0.0,
            awake: false,
            show_name: false,
            answers: None,
            tip: 0,
            say: String::new(),
            say_t: 0.0,
            rings: 0,
            spell: None,
            perch_t: 0.0,
            doze_t: 0.0,
        }
    }

    fn wake(&mut self) {
        self.awake = true;
        self.doze_t = 0.0;
    }

    pub(crate) fn speak(&mut self, line: String, uid: Option<i64>) {
        self.wake();
        self.answers = uid;
        self.say = line;
        self.say_t = SAY_TIME;
    }

    /// Повторный звон снова качает колокольчик, но не продлевает реплику.
    /// true — Пушок ответил и строку стоит показать у героя.
    pub fn ring(&mut self, stands: bool) -> bool {
        self.rings += 1;
        if !stands || self.say_t > 0.0 {
            return false;
        }
        self.speak(BELL_WAKE.into(), None);
        true
    }

    /// Поиск опоры нужен уже в первом видимом кадре: в загруженном мире
    /// крыльцо может оказаться разобрано. Пока дерева нет, таймеры стоят.
    pub fn step(&mut self, dt: f64, hero: Vec2, stands: bool, seat: impl FnOnce() -> Cell) {
        if !stands {
            return;
        }
        self.perch_t -= dt;
        if self.perch_t <= 0.0 {
            self.perch_t = PERCH_EVERY;
            self.pos = stand_pos(seat());
        }
        self.breath += dt;
        self.say_t = (self.say_t - dt).max(0.0);
        let distance = hero.distance_to(self.pos);
        if distance < NOTICE {
            self.wake();
            self.facing = if hero.x >= self.pos.x { 1 } else { -1 };
        } else if self.awake && self.say_t <= 0.0 {
            // Считается весь кадр, в котором исчезло облачко.
            self.doze_t += dt;
            if self.doze_t >= DOZE_AFTER {
                self.awake = false;
            }
        }
        self.show_name = distance < NAME_DIST;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn first_visible_frame_uses_the_rebuilt_porch() {
        let camp = Cell { x: 180, y: 80 };
        let mut cat = Neighbour::new(camp);
        let hero = stand_pos(camp);
        cat.step(1.0, hero, false, || unreachable!());
        cat.step(0.0, hero, true, || perch(home(camp), |c| c.y == 78));
        assert_eq!(cat.pos, stand_pos(Cell { x: 175, y: 77 }));
        cat.step(0.25, hero, true, || unreachable!());
        cat.step(0.25, hero, true, || home(camp));
        assert_eq!(cat.pos, stand_pos(home(camp)));
    }

    #[test]
    fn the_edge_of_the_world_is_not_a_floor() {
        let at = Cell {
            x: 15,
            y: HEIGHT as i32 - 1,
        };
        let seat = perch(at, |c| {
            assert!((0..HEIGHT as i32).contains(&c.y));
            c.y == at.y - 1
        });
        assert_eq!(seat.y, at.y - 2);
    }
}
