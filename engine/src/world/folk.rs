//! Котики на улицах: жители Мурграда (scripts/entities/village_cat.gd) и горожане Города котиков
//! (scripts/entities/city_cat.gd). Гуляют у своего места, замечают героя, здороваются.
//!
//! Физики у них нет, поэтому стоят они только на целой земле: выкопали её — переходят рядом. Хозяин
//! домика принимает гостя в своей комнате, а за котиком-мышкой житель бегает по своей улице. С мячиком
//! играют все, правила — в [`super::ball::chase`], чары — в [`super::spell`], а за своего котёнка на крыше
//! житель просит в [`super::kitten`].

use super::{
    ball::chase::{Chaser, Neighbor},
    clock::STEP,
    power::tick,
    quests::NPCS,
    spell::Cat,
    GameWorld, Memo, Reply, Spell,
};
use crate::{
    cat::Look,
    catalog::{balance::NPC_BALL_ZONE, Form},
    cells::Cells,
    hero::Hero,
    math::{round, Vec2},
    rng::Rng,
    room::Room,
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::{Cell, Stroll, World},
};
use alloc::{borrow::ToOwned, string::String, vec::Vec};

/// Ступни — на столько ниже середины тела.
const FEET: f64 = 11.0;
/// От середины тела до носа и до хвоста.
const HALF_BODY: f64 = 6.0;
/// За шаг в пиксель лапки проходят такую долю круга.
const GAIT: f64 = 0.08;

/// Житель отходит от своего места не дальше стольких пикселей.
const WANDER: f64 = 22.0;
const VILLAGER_SPEED: f64 = 26.0;
/// Ближе этого житель смотрит на героя, ближе следующего — называет себя.
const NOTICE: f64 = 120.0;
const NAMED: f64 = 64.0;
/// До жителя достаёт клавиша E. У двери домика она — двери.
pub(super) const TALK: f64 = 46.0;
/// Сколько секунд висит облачко и сколько из них его не сменит новое нажатие.
pub const SAY: f64 = 7.0;
pub(super) const READING: f64 = 3.0;
/// Как часто житель проверяет, что у героя в рюкзаке.
const MARK_PERIOD: f64 = 0.25;

/// За мышкой житель бежит с такой скоростью и ближе стольких пикселей её «догнал».
const MOUSE_RUN: f64 = 80.0;
const MOUSE_TOUCH: f64 = 12.0;
/// Мышка выше или ниже него больше чем на столько — она не на его улице.
const MOUSE_LEVEL: f64 = 28.0;
/// Кричит он не чаще раза в столько секунд.
const MOUSE_CRY: f64 = 9.0;
const MOUSE_SEEN: [&str; 3] = ["Ой, мышка!", "Мышь! Лови её!", "Мяу?! Кто это тут бегает?"];
/// Бубенчик его выдал.
const MOUSE_CAUGHT: [&str; 2] = [
    "Попалась! Ой… да это же ты!",
    "Хвать! Постой, а бубенчик-то котика!",
];

const CITIZEN_SPEED: f64 = 22.0;
const CITIZEN_NOTICE: f64 = 96.0;
const HELLO: f64 = 44.0;
const HELLO_REST: f64 = 45.0;
const CITIZEN_SAY: f64 = 5.0;
/// Дальше от героя горожанин стоит: его не видно.
const AWAKE: f64 = 1100.0;
/// Встать на улице негде — заглядывает на неё раз в столько секунд.
const RETRY: f64 = 1.0;
const CITIZEN_SALT: i64 = 0x4341_5453;

const HELLOS: [&str; 8] = [
    "Мяу! Ты с котолёта?",
    "Добрый день! В пекарне пахнет пирогом.",
    "А часы на ратуше? Идут как надо!",
    "Мур-р, гость! У нас тут улицы, не луга.",
    "Осторожно на мостовой — скользко после дождя.",
    "За городом растут колоски — на муку.",
    "Привет! Загляни в Мурград, это старый город.",
    "Мяу-мяу! Хорошего дня!",
];
/// Тому, кто залез к горожанину на балкончик.
const BALCONY_HELLOS: [&str; 4] = [
    "Мур! С балкона весь город видно.",
    "Ого, по карнизам — и на балкон? Ловко!",
    "Тс-с, у меня тут цветы. Не урони горшок!",
    "Мяу! Смотри, канатка едет над крышами.",
];

/// Реплика облачком над головой.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Speech {
    pub text: String,
    /// Сколько секунд она уже висит и сколько ещё провисит.
    pub age: f64,
    pub left: f64,
}

impl Speech {
    fn new(text: String, left: f64) -> Self {
        Self {
            text,
            age: 0.0,
            left,
        }
    }
}

/// Котик на прогулке.
#[derive(State)]
pub struct Walker {
    pub look: Look,
    /// Середина тела.
    pub at: Vec2,
    /// 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Фазы шага и дыхания, как у рисунка котика.
    pub stride: f64,
    pub breath: f64,
    pub speech: Option<Speech>,
    /// Склянка зелья превратила его в зверя.
    pub spell: Option<Spell>,
    pub(super) chaser: Chaser,
    /// Куда идёт и сколько ещё постоит.
    goal: f64,
    rest: f64,
    /// Ряд пола его улицы.
    floor: i32,
    rng: Rng,
}

impl Walker {
    /// Облачко повисит только столько секунд.
    fn hurry(&mut self, seconds: f64) {
        if let Some(speech) = &mut self.speech {
            (speech.age, speech.left) = (speech.left - seconds, seconds);
        }
    }

    fn breathe(&mut self) {
        self.breath += STEP;
        if let Some(speech) = &mut self.speech {
            speech.age += STEP;
            speech.left -= STEP;
        }
        self.speech.take_if(|speech| speech.left <= 0.0);
    }

    /// Машет лапой по мячику: у рисунка лапа вперёд и подскок.
    pub fn swings(&self) -> bool {
        self.chaser.swings()
    }

    /// Его игра с мячиком в числах: по ним её сверяют с игрой.
    pub fn ball_numbers(&self) -> [f64; 5] {
        self.chaser.numbers()
    }

    pub(super) fn face(&mut self, x: f64) {
        self.facing = if x >= self.at.x() { 1 } else { -1 };
        self.stride = 0.0;
    }

    /// Можно ли стоять в `x`: под лапами твёрдо, на высоте тела пусто.
    fn stands(&self, cells: &Cells, x: f64) -> bool {
        let row = self.floor;
        let mut columns = column(x - HALF_BODY)..=column(x + HALF_BODY);
        let firm = |x, y| cells.solid(cells.tile(x, y));
        columns.all(|x| {
            super::inside(x.into(), row.into()).is_some()
                && firm(x, row)
                && !firm(x, row - 1)
                && !firm(x, row - 2)
        })
    }

    /// От места до места его пол ровный: ни ямы, ни стены.
    pub(super) fn is_clear(&self, cells: &Cells, from: f64, to: f64) -> bool {
        let row = self.floor;
        let firm = |x, y| cells.solid(cells.tile(x, y));
        (column(from.min(to))..=column(from.max(to))).all(|x| {
            super::inside(x.into(), row.into()).is_some()
                && firm(x, row)
                && !firm(x, row - 1)
                && !firm(x, row - 2)
        })
    }

    /// Ближайшая целая клетка между краями прогулки.
    fn footing(&self, cells: &Cells, (left, right): (f64, f64)) -> Option<f64> {
        let here = column(self.at.x());
        let (low, high) = (column(left), column(right));
        let sides = (0..=(here - low).max(high - here)).flat_map(|away| {
            let other = (away > 0).then_some(here + away);
            [Some(here - away), other].into_iter().flatten()
        });
        let mut places = sides
            .filter(|column| (low..=high).contains(column))
            .map(|column| ((f64::from(column) + 0.5) * 16.0).clamp(left, right));
        places.find(|&x| self.stands(cells, x))
    }

    fn settle(&mut self, x: f64) {
        self.at.x = x as f32;
        self.goal = x;
        self.rest = self.rng.between(0.5, 1.5);
        self.stride = 0.0;
    }

    fn next_move(&mut self, speed: f64) -> Move {
        if self.rest > 0.0 {
            self.rest -= STEP;
            self.stride = 0.0;
            return Move::Stand;
        }
        let way = self.goal - self.at.x();
        if way.abs() < 1.0 {
            return Move::Arrived;
        }
        self.facing = if way > 0.0 { 1 } else { -1 };
        Move::Step(way.signum() * way.abs().min(speed * STEP))
    }

    pub(super) fn walk(&mut self, step: f64) {
        self.at.x = (self.at.x() + step) as f32;
        self.stride += step.abs() * GAIT;
    }
}

enum Move {
    Stand,
    /// Пришёл: пора выбрать, сколько постоять и куда идти дальше.
    Arrived,
    Step(f64),
}

fn column(x: f64) -> i32 {
    let cell = x / 16.0;
    cell as i32 - i32::from(f64::from(cell as i32) > cell)
}

/// Житель Мурграда. Как его зовут и о чём он просит — [`NPCS`] под тем же номером.
#[derive(State)]
pub struct Villager {
    pub body: Walker,
    pub home: Vec2,
    /// Через сколько секунд снова посмотреть, у кого из котиков есть то, о чём он просит.
    mark_rest: f64,
    /// Чей котик говорил с ним последним: облачко — ответ ему.
    answers: Option<i64>,
    /// Он дома, у него гость.
    receives: bool,
    /// Его сейчас нет в деревне.
    pub is_gone: bool,
    /// Когда в последний раз просил о помощи, по своему дыханию.
    asked: f64,
    chase: Chase,
}

/// Игра с котиком-мышкой (`VillageCat._mouse_play`).
#[derive(State)]
struct Chase {
    /// Бежит к ней и уже догнал.
    runs: bool,
    met: bool,
    /// Когда закричал в последний раз, по своему дыханию.
    cried: f64,
    /// Сколько раз кричал и сколько — догонял.
    cries: usize,
    catches: usize,
}

impl Villager {
    fn new(npc: usize, Cell { x, y }: Cell, biome: Biome) -> Self {
        // В снегу жители в шарфиках, а в Грибном лесу — в шляпках.
        let look = NPCS[npc].look;
        let look = match biome {
            Biome::Snow => look & !0x0f00,
            Biome::Mushroom => look & !0x0f00 | 0x0400,
            _ => look,
        };
        let home = Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16) - FEET);
        let around = |reach: f64| (home.x() - reach, home.x() + reach);
        Self {
            body: Walker {
                look: Look(look),
                at: home,
                facing: 1,
                stride: 0.0,
                breath: npc as f64 * 1.7,
                speech: None,
                spell: None,
                chaser: Chaser::new(
                    home.x(),
                    home.y() + FEET,
                    around(NPC_BALL_ZONE),
                    around(WANDER),
                    true,
                ),
                goal: home.x(),
                rest: 0.0,
                floor: y,
                rng: Rng::new(7919 * (npc as i64 + 1)),
            },
            home,
            mark_rest: 0.0,
            answers: None,
            receives: false,
            is_gone: false,
            asked: f64::NEG_INFINITY,
            chase: Chase {
                runs: false,
                met: false,
                cried: -1.0e9,
                cries: 0,
                catches: 0,
            },
        }
    }

    fn borders(&self) -> (f64, f64) {
        (self.home.x() - WANDER, self.home.x() + WANDER)
    }

    /// Теперь его место здесь, и он уже пришёл.
    pub(super) fn move_to(&mut self, home: Vec2) {
        let ground = home.y() + FEET;
        let zone = (home.x() - NPC_BALL_ZONE, home.x() + NPC_BALL_ZONE);
        self.home = home;
        let borders = self.borders();
        let body = &mut self.body;
        (body.at, body.goal) = (home, home.x());
        body.floor = round(ground / 16.0);
        body.chaser = Chaser::new(home.x(), ground, zone, borders, true);
    }

    /// Где он на этом шаге. `host_place` — его место в комнате, где он принимает гостя.
    fn settle_in(&mut self, world: &GameWorld, host_place: Option<Vec2>) {
        let borders = self.borders();
        let body = &mut self.body;
        body.breathe();
        let was_home = core::mem::replace(&mut self.receives, host_place.is_some());
        if let Some(place) = host_place {
            body.at = place;
        } else if was_home {
            (body.at, body.goal) = (self.home, self.home.x());
        }
        if !self.receives && !body.stands(&world.cells, body.at.x()) {
            // Рядом с крыльцом целой земли нет — остаётся: он даёт задания, пропадать ему нельзя.
            if let Some(x) = body.footing(&world.cells, borders) {
                body.settle(x);
            }
        }
    }

    /// Смотрит на котика рядом, а нет его — гуляет. `guest` — где котик, которого он принимает.
    fn look_around(&mut self, world: &GameWorld, guest: Option<Vec2>) {
        let at = self.body.at;
        let cat = guest.unwrap_or_else(|| world.cat_beside(at));
        if self.receives || cat.distance_to(at) < NOTICE {
            self.body.face(cat.x());
        } else {
            self.wander(&world.cells);
        }
    }

    /// Котик-мышка рядом: житель подбегает посмотреть, но со своей улицы не уходит. `false` — мышки
    /// здесь нет.
    fn play_mouse(&mut self, world: &GameWorld, npc: usize) -> bool {
        let (at, home) = (self.body.at, self.home.x());
        let is_here = |hero: &Hero| {
            hero.is(Form::Mouse)
                && hero.position.distance_to(at) < NOTICE
                && (hero.position.y() - at.y()).abs() <= MOUSE_LEVEL
        };
        let mouse = world.cat_near(at, is_here);
        let (body, chase) = (&mut self.body, &mut self.chase);
        let Some(who) = mouse else {
            if core::mem::take(&mut chase.runs) {
                // Убежала или снова котик: постоит — и обратно к своему месту.
                chase.met = false;
                body.rest = 0.6;
                body.goal = home + body.rng.between(-WANDER as f32, WANDER as f32);
            }
            return false;
        };
        chase.runs = true;
        let (hero, here) = (world.cat(who).position, at.x());
        body.facing = if hero.x() >= here { 1 } else { -1 };
        if (hero.x() - here).abs() <= MOUSE_TOUCH {
            body.stride = 0.0;
            if !core::mem::replace(&mut chase.met, true) {
                let words = MOUSE_CAUGHT[chase.catches % MOUSE_CAUGHT.len()];
                chase.catches += 1;
                self.say(words.to_owned());
            }
            return true;
        }
        let (breath, is_silent) = (body.breath, body.speech.is_none());
        if breath - chase.cried >= MOUSE_CRY && is_silent {
            let words = MOUSE_SEEN[(npc + chase.cries) % MOUSE_SEEN.len()];
            chase.cried = breath;
            chase.cries += 1;
            self.say(words.to_owned());
        }
        let (left, right) = self.body.chaser.zone;
        let goal = hero.x().clamp(left, right);
        let (body, way) = (&mut self.body, goal - here);
        if way.abs() < 1.0 || !body.is_clear(&world.cells, here, goal) {
            body.stride = 0.0;
        } else {
            body.walk(way.signum() * way.abs().min(MOUSE_RUN * STEP));
        }
        true
    }

    fn wander(&mut self, cells: &Cells) {
        let home = self.home.x();
        let body = &mut self.body;
        let here = body.at.x();
        match body.next_move(VILLAGER_SPEED) {
            Move::Stand => {}
            Move::Arrived => {
                body.rest = body.rng.between(1.5, 4.0);
                body.goal = home + body.rng.between(-WANDER as f32, WANDER as f32);
            }
            // Впереди яма или блок: постоит и пойдёт обратно.
            Move::Step(step) if body.stands(cells, here) && !body.stands(cells, here + step) => {
                body.stride = 0.0;
                body.rest = body.rng.between(1.5, 4.0);
                body.goal = here;
            }
            Move::Step(step) => body.walk(step),
        }
    }

    /// Принимает героя у себя дома.
    pub(super) fn receives(&self) -> bool {
        self.receives
    }

    /// В момент обновления метки житель на улице замечает наряд игрока.
    pub fn checks_outfit(&self) -> bool {
        !self.receives && self.mark_rest == MARK_PERIOD
    }

    /// Сказать что-то самому.
    pub(super) fn say(&mut self, words: String) {
        self.body.speech = Some(Speech::new(words, SAY));
        self.answers = None;
    }

    /// Он на улице и молчит: можно заговорить, никого не перебив.
    pub(super) fn is_silent(&self) -> bool {
        !self.receives && self.body.speech.is_none()
    }

    /// Попросить о помощи того, кто рядом, но не перебивая себя и не чаще раза в `gap` секунд.
    pub(super) fn ask(&mut self, words: &str, gap: f64) {
        if self.is_silent() && self.body.breath - self.asked >= gap {
            self.asked = self.body.breath;
            self.say(words.to_owned());
        }
    }

    fn answer(&mut self, words: String, uid: i64) {
        self.say(words);
        self.answers = Some(uid);
    }

    /// Он только что ответил этому котику, и тот ещё читает.
    fn is_read(&self, uid: i64) -> bool {
        let fresh = |speech: &Speech| SAY - speech.left < READING;
        self.answers == Some(uid) && self.body.speech.as_ref().is_some_and(fresh)
    }
}

impl Neighbor for Villager {
    fn body(&self) -> &Walker {
        &self.body
    }

    fn body_mut(&mut self) -> &mut Walker {
        &mut self.body
    }

    fn call(&mut self, words: String, seconds: f64) {
        self.say(words);
        self.body.hurry(seconds);
    }
}

/// Горожанин. Заданий не даёт, ночью он дома.
#[derive(State)]
pub struct Citizen {
    pub body: Walker,
    /// Днём на улице, если там есть где встать.
    pub outside: bool,
    /// Дом и угол балкончика, на котором он стоит.
    pub balcony: Option<(usize, (f32, f32))>,
    walk: (f64, f64),
    hello_rest: f64,
    /// Улицу перекопали: сколько секунд до следующего взгляда на неё.
    evicted: Option<f64>,
}

impl Citizen {
    fn new(stroll: &Stroll, seed: i64) -> Self {
        let &Stroll {
            number,
            walk: (from, to),
            y,
            balcony,
        } = stroll;
        let walk = (from.min(to), from.max(to));
        let mut rng = Rng::new(seed ^ (CITIZEN_SALT + number * 7919));
        let look = Look::random(&mut rng);
        let x = round(rng.between(walk.0 as f32, walk.1 as f32));
        Self {
            body: Walker {
                look,
                at: Vec2::new(x.into(), y),
                facing: if rng.chance(0.5) { 1 } else { -1 },
                stride: 0.0,
                breath: number as f64 * 1.3,
                speech: None,
                spell: None,
                // Его место — середина улицы, а мячик — его дело на всей улице.
                chaser: Chaser::new((walk.0 + walk.1) * 0.5, y + FEET, walk, walk, false),
                goal: x.into(),
                rest: rng.between(0.0, 3.0),
                floor: round((y + FEET) / 16.0),
                rng,
            },
            outside: true,
            balcony,
            walk,
            hello_rest: 0.0,
            evicted: None,
        }
    }

    /// На улице ли он сейчас. Ночью и пока там негде встать — дома.
    fn come_out(&mut self, world: &GameWorld) {
        let day = !world.clock.is_night();
        if day {
            self.keep_footing(&world.cells);
        }
        self.outside = day && self.evicted.is_none();
    }

    /// Здоровается с котиком рядом, а нет его — гуляет. Когда все далеко, стоит: его не видно.
    fn look_around(&mut self, world: &GameWorld) {
        let body = &mut self.body;
        let hero = world.cat_beside(body.at);
        if (hero.x() - body.at.x()).abs() > AWAKE {
            return;
        }
        body.breathe();
        self.hello_rest = (self.hello_rest - STEP).max(0.0);
        let away = hero.distance_to(body.at);
        if away >= CITIZEN_NOTICE {
            self.stroll(&world.cells);
            return;
        }
        body.face(hero.x());
        if away < HELLO && self.hello_rest <= 0.0 {
            let lines: &[&str] = if self.balcony.is_some() {
                &BALCONY_HELLOS
            } else {
                &HELLOS
            };
            let line = lines[body.rng.int(0, lines.len() as i32 - 1) as usize];
            self.say(line.to_owned());
            self.hello_rest = HELLO_REST;
        }
    }

    pub(super) fn say(&mut self, words: String) {
        self.body.speech = Some(Speech::new(words, CITIZEN_SAY));
    }

    /// Мостовую под ним выкопали или застроили — перебирается на целое место, а если такого
    /// нет, уходит домой, пока улицу не починят.
    fn keep_footing(&mut self, cells: &Cells) {
        let body = &mut self.body;
        let place = match &mut self.evicted {
            Some(wait) => {
                *wait -= STEP;
                if *wait > 0.0 {
                    return;
                }
                let here = body.at.x();
                let here = body.stands(cells, here).then_some(here);
                here.or_else(|| body.footing(cells, self.walk))
            }
            None if self.balcony.is_some() || body.stands(cells, body.at.x()) => return,
            None => body.footing(cells, self.walk),
        };
        self.evicted = place.is_none().then_some(RETRY);
        if let Some(x) = place {
            body.settle(x);
        }
    }

    fn stroll(&mut self, cells: &Cells) {
        let (left, right) = self.walk;
        let body = &mut self.body;
        let here = body.at.x();
        match body.next_move(CITIZEN_SPEED) {
            Move::Stand => {}
            Move::Arrived => {
                body.rest = body.rng.between(1.5, 5.0);
                self.head_between(left, right);
            }
            // Впереди яма или блок: постоит и повернёт назад.
            Move::Step(step) if self.balcony.is_none() && !body.stands(cells, here + step) => {
                body.stride = 0.0;
                body.rest = body.rng.between(1.0, 3.0);
                if step > 0.0 {
                    self.head_between(left, here);
                } else {
                    self.head_between(here, right);
                }
            }
            Move::Step(step) => body.walk(step),
        }
    }

    fn head_between(&mut self, from: f64, to: f64) {
        let goal = self.body.rng.between(from as f32, to as f32);
        self.body.goal = round(goal).into();
    }
}

impl Neighbor for Citizen {
    fn body(&self) -> &Walker {
        &self.body
    }

    fn body_mut(&mut self) -> &mut Walker {
        &mut self.body
    }

    fn call(&mut self, words: String, seconds: f64) {
        self.say(words);
        self.body.hurry(seconds);
    }
}

/// Кто живёт на улицах этого мира.
pub(super) fn settle(land: &World) -> (Vec<Villager>, Vec<Citizen>) {
    let homes = land.village.iter().flat_map(|village| village.homes);
    let villagers = homes.enumerate();
    let villagers = villagers.map(|(npc, home)| Villager::new(npc, home, land.biome));
    let strolls = land.city.iter().flat_map(|city| &city.strolls);
    let citizens = strolls.map(|stroll| Citizen::new(stroll, land.seed));
    (villagers.collect(), citizens.collect())
}

impl GameWorld {
    /// Шаг всех, кто на улице. Чары каждого — сразу за ним: они смотрят, кто рядом молчит.
    pub fn move_folk(&mut self) {
        for npc in 0..self.villagers.len() {
            if self.villagers[npc].is_gone {
                continue;
            }
            let mut villagers = core::mem::take(&mut self.villagers);
            let is_near = self.step_villager(&mut villagers, npc);
            if tick(&mut villagers[npc].mark_rest, MARK_PERIOD) {
                self.each_cat(|world| {
                    world.marks[npc] = world.mark(npc);
                    world.cheer_wish(&mut villagers[npc]);
                });
                self.mind_kitten(npc, &mut villagers[npc], is_near);
                if npc == 0 {
                    self.gather_news();
                }
                self.share_news(npc, &mut villagers);
            }
            self.villagers = villagers;
            self.tend_spell(Cat::Villager(npc));
        }
        for number in 0..self.citizens.len() {
            let mut citizens = core::mem::take(&mut self.citizens);
            self.step_citizen(&mut citizens, number);
            self.citizens = citizens;
            self.tend_spell(Cat::Citizen(number));
        }
    }

    /// Ход жителя. Ответ — был ли рядом котик, пока тот стоял.
    fn step_villager(&mut self, villagers: &mut [Villager], npc: usize) -> bool {
        let guest = self.guest_at(npc).map(|(at, room)| (at, room.host_place()));
        let villager = &mut villagers[npc];
        villager.settle_in(self, guest.map(|(_, place)| place));
        let at = villager.body.at;
        let is_near = self.cat_beside(at).distance_to(at) < NOTICE;
        // Гость и мышка важнее мячика, а мячик — котика, который просто рядом.
        let is_with_mouse = guest.is_none() && villager.play_mouse(self, npc);
        if is_with_mouse || guest.is_some() {
            villager.body.chaser.stop();
        }
        if !is_with_mouse && (guest.is_some() || !self.play_ball(villagers, npc)) {
            villagers[npc].look_around(self, guest.map(|(at, _)| at));
        }
        is_near
    }

    fn step_citizen(&mut self, citizens: &mut [Citizen], number: usize) {
        let citizen = &mut citizens[number];
        citizen.come_out(self);
        if !citizen.outside {
            citizen.body.chaser.stop();
        } else if citizen.balcony.is_none() && self.play_ball(citizens, number) {
            // За мячиком он бежит, даже когда котик далеко: пас отдают и другому горожанину. А с балкончика
            // за ним не прыгают.
            citizens[number].body.breathe();
        } else {
            citizens[number].look_around(self);
        }
    }

    /// Котик, который сейчас в гостях у этого жителя.
    fn guest_at(&self, npc: usize) -> Option<(Vec2, &Room)> {
        let guest = |who| {
            let visit = self.visit_of(who)?;
            let owner = self.land.houses[visit.house()?].house.kind.owner();
            (owner == Some(npc)).then(|| (self.cat(who).position, visit.room()))
        };
        (0..self.players()).find_map(guest)
    }

    /// Ближайший к герою житель не дальше `reach`.
    fn nearest_villager(&self, reach: f64) -> Option<usize> {
        let hero = self.hero.position;
        let away = |villager: &Villager| villager.body.at.distance_to(hero);
        let here = self.villagers.iter().enumerate();
        let here = here.filter(|(_, villager)| !villager.is_gone);
        let all = here.map(|(npc, villager)| (npc, away(villager)));
        let near = all.filter(|&(_, away)| away < reach);
        near.min_by(|(_, a), (_, b)| a.total_cmp(b))
            .map(|(npc, _)| npc)
    }

    /// Над кем сейчас написано имя.
    pub fn named_villager(&self) -> Option<usize> {
        self.nearest_villager(NAMED)
    }

    /// С кем заговорит клавиша E. У двери домика она — двери, а в комнате слышно только хозяина.
    pub fn talker(&self) -> Option<usize> {
        if self.hero.indoors {
            let host = self.host()?;
            let away = self.villagers[host].body.at.distance_to(self.hero.position);
            return (away < TALK).then_some(host);
        }
        self.nearest_villager(TALK)
            .filter(|_| self.house_near().is_none())
    }

    /// Начав беседу с другим котиком, к предыдущему можно вернуться без задержки.
    pub(super) fn end_conversation(&mut self) {
        let other = |&uid: &i64| uid != self.uid;
        for villager in &mut self.villagers {
            villager.answers = villager.answers.filter(other);
        }
        self.neighbour.answers = self.neighbour.answers.filter(other);
    }

    /// Заговорить с жителем. `None` — он только что ответил, и ответ ещё читают.
    pub fn talk_to(&mut self, npc: usize) -> Option<Reply> {
        let me = self.uid;
        let brings = self.brings(npc) || self.mail_to() == Some(npc);
        let waits = self.villagers[npc].is_read(me) && !brings;
        self.hear(Sound::CatMeow, -10.0, 1.1..=1.35);
        if waits {
            return None;
        }
        let (words, talk) = self.hear_out(npc);
        self.end_conversation();
        self.villagers[npc].answer(words, me);
        self.jot(Memo::Talked(Some(npc)));
        Some(Reply::Talked(talk))
    }
}
