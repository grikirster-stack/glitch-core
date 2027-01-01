//! Тень в мире: решает, куда идти, идёт и бьёт (scripts/entities/phantom.gd).
//!
//! Какие тени выйдут и когда, решает директор ночи ([`crate::night`]), с миром их связывает
//! `threat.rs`.

mod breath;
mod flight;
mod quarry;
mod raider;
mod route;
mod sneak;
mod thief;
mod work;

pub(super) use breath::RING;
pub(super) use thief::Catch;

use super::{clock::STEP, fair::Bot, GameWorld, Omen};
use crate::{
    body::{cell_of, center, Ray, Walker},
    catalog::balance::{DOPPEL_GAZE_PX, SPY_SNEAK},
    hero::Hurt,
    light::Lights,
    math::{move_toward, sin, Vec2},
    night::{Body, Shadow},
    rng::Rng,
    shades::Shade,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use breath::Breath;
use flight::Fear;
use quarry::Quarry;
use raider::Raider;
use route::Route;
use sneak::Sneak;
use work::Work;

/// Тело пешей тени и мотылька.
const BODY: Vec2 = Vec2 { x: 12.0, y: 22.0 };
const MOTH: Vec2 = Vec2 { x: 8.0, y: 8.0 };
/// Скорости из таблицы видов даны рядом со скоростью эха.
const ECHO_SPEED: f64 = 160.0;
const ACCEL: f64 = 900.0;
const GRAVITY: f64 = 900.0;
const MAX_FALL: f64 = 520.0;
const JUMP: f64 = 280.0;
const FLIGHT_ACCEL: f64 = 1100.0;

/// Столько секунд свежая тень не растворяется, как бы далеко ни вышла.
const GRACE: f64 = 5.0;
/// Забывшая о герое растворяется дальше стольких пикселей от него, ночью — намного дальше.
const FADE: f64 = 900.0;
const FADE_NIGHT: f64 = 2000.0;
/// Двойник знает, где герой, на таком расстоянии.
const DOPPEL_HUNT: f64 = 1400.0;
/// Рой и тень замечают героя, эхо о нём помнит.
const NOTICE: f64 = 420.0;
/// Эхо слышит героя, если он шумит сильнее.
const LOUD: f64 = 28.0;
const EARSHOT: f64 = 260.0;
/// Ближе стольких пикселей тень бьёт героя.
const BITE: f64 = 22.0;
/// Во сколько раз медленнее идёт пробная тень главы и как слабо она бьёт. Она для пробы, а не засада.
const TRIAL_PACE: f64 = 0.6;
const TRIAL_DAMAGE: f64 = 8.0;
/// Сторону обхода тень меняет раз в столько секунд.
const FLIP: f64 = 2.0;
/// Столько шагов тень помнит свет под собой, свет у героя и видно ли его.
const LIGHT_STEPS: u64 = 15;
const HERO_LIGHT_STEPS: u64 = 12;
const SIGHT_STEPS: u64 = 12;
/// Герой сдвинулся дальше — видимость проверяется сразу.
const SIGHT_SHIFT: f64 = 24.0;

/// Чем тень занята.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Mood {
    /// Стоит: оглушена или не чует героя.
    Still,
    Roam,
    Chase,
    Flee,
}

/// Все тени, кроме той, чей сейчас ход.
pub(super) type Others<'a> = [&'a mut [Phantom]; 2];

#[derive(Clone, Debug, State)]
pub struct Phantom {
    pub kind: Shadow,
    pub mood: Mood,
    pub position: Vec2,
    pub velocity: Vec2,
    pub on_ground: bool,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub hp: f64,
    /// Столько секунд ещё оглушена.
    pub stun: f64,
    /// Двойник замер: герой на него смотрит.
    pub frozen: bool,
    /// Часы рисунка, у каждой тени они начинаются по-своему.
    pub phase: f64,
    /// Номер стаи, 0 — сама по себе.
    pub pack: u32,
    /// Которой по счёту вышла в этом мире: по номеру её помнит радужный кот.
    pub(super) number: i64,
    pub(super) alive: bool,
    /// Откуда вышла.
    birth: Vec2,
    age: f64,
    /// Столько ещё помнит о герое.
    alert: f64,
    /// Через сколько секунд выберет, куда брести.
    wander: f64,
    /// Куда идёт.
    goal: Vec2,
    before: Mood,
    /// Котик, за которым охотится.
    quarry: Quarry,
    /// Постройка, ради которой забыла о герое.
    prey: Option<Cell>,
    /// Рыбки из копилки.
    catch: Catch,
    /// Столько секунд идёт к точке `lead`. `bold` — и сквозь свет.
    approach: f64,
    lead: Vec2,
    bold: bool,
    /// Есть у тени налёта: она идёт к постройке, а не к герою.
    raid: Option<Raider>,
    /// Котик позвал её сам, чтобы проверить защиту: она вполсилы.
    is_trial: bool,
    /// Есть у лазутчика соседа: он идёт к копилке.
    sneak: Option<Sneak>,
    route: Route,
    fear: Fear,
    breath: Breath,
    work: Work,
    light: Glimpse,
    sight: Sight,
    /// С какой стороны обходит преграду и когда сменит её.
    flank: f64,
    flank_wait: f64,
    /// На прошлом шаге упёрлась в стену.
    blocked: bool,
    /// Сколько было до героя или до базы, когда директор смотрел в последний раз.
    pub(super) gap: f64,
}

/// Свет в клетке. Источники стоят на месте, поэтому тень смотрит на него не каждый шаг,
/// но сразу, если ламп стало больше или меньше.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Glimpse {
    value: f64,
    lamps: usize,
    seen: Option<u64>,
}

impl Glimpse {
    fn look(&mut self, lights: &Lights, at: Vec2, now: u64, keeps: u64) -> f64 {
        let lamps = lights.count();
        // Котик мог прийти из мира, где шагов прошло больше: увиденное там тоже устарело.
        let is_old = |seen: u64| now.wrapping_sub(seen) >= keeps;
        if lamps != self.lamps || self.seen.is_none_or(is_old) {
            let (x, y) = cell_of(at);
            *self = Self {
                value: lights.at(x, y),
                lamps,
                seen: Some(now),
            };
        }
        self.value
    }
}

/// Видно ли героя.
#[derive(Clone, Copy, Debug, Default, State)]
struct Sight {
    clear: bool,
    seen: Option<u64>,
    from: (i32, i32),
    hero: Vec2,
}

fn spot(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell { x, y }
}

fn middle(cell: Cell) -> Vec2 {
    center((cell.x, cell.y))
}

fn sign(x: f64) -> i32 {
    if x > 0.0 {
        1
    } else {
        -1
    }
}

impl Phantom {
    pub(super) fn new(kind: Shadow, at: Vec2, pack: u32, dice: &mut Rng) -> Self {
        let phase = f64::from(dice.randf()) * 10.0;
        let flank = if dice.chance(0.5) { 1.0 } else { -1.0 };
        Self {
            kind,
            mood: Mood::Still,
            position: at,
            velocity: Vec2::default(),
            on_ground: false,
            facing: -1,
            hp: kind.spec().hp,
            stun: 0.0,
            frozen: false,
            phase,
            pack,
            number: 0,
            alive: true,
            birth: at,
            age: 0.0,
            alert: 0.0,
            wander: 0.0,
            goal: Vec2::default(),
            before: Mood::Still,
            quarry: Quarry::default(),
            prey: None,
            catch: Catch::default(),
            approach: 0.0,
            lead: Vec2::default(),
            bold: false,
            raid: None,
            is_trial: false,
            sneak: None,
            route: Route::default(),
            fear: Fear::default(),
            breath: Breath::default(),
            work: Work::new(dice),
            light: Glimpse::default(),
            sight: Sight::default(),
            flank,
            flank_wait: 0.0,
            blocked: false,
            gap: f64::INFINITY,
        }
    }

    /// Какой тень видит директор.
    pub(super) fn body(&self) -> Body {
        Body {
            kind: self.kind,
            pack: self.pack,
            gap: self.gap,
            resting: self.is_resting(),
            on_duty: self.is_raider(),
            spy: self.is_spy(),
        }
    }

    pub fn max_hp(&self) -> f64 {
        self.kind.spec().hp
    }

    /// Рой летает, остальные ходят.
    pub fn flies(&self) -> bool {
        self.kind == Shadow::Swarm
    }

    pub fn size(&self) -> Vec2 {
        if self.flies() {
            MOTH
        } else {
            BODY
        }
    }

    /// Порядковый номер в этом мире остаётся за тенью, даже если соседи рассеялись.
    pub fn number(&self) -> i64 {
        self.number
    }

    /// Что у неё видно в этом кадре.
    pub fn shade(&self) -> Shade {
        Shade {
            kind: self.kind,
            chases: self.mood == Mood::Chase,
            facing: self.facing,
            walks: self.velocity.x().abs() > 10.0,
            stunned: self.stun > 0.0,
            frozen: self.frozen,
            phase: self.phase,
            life: self.hp / self.max_hp(),
            called: false,
            listens: false,
            scarf: self.spies_for().map(Bot::scarf),
        }
    }

    /// Тень в числах: по ним её сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 19] {
        [
            f64::from(self.kind as u8),
            f64::from(self.mood as u8),
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.facing.into(),
            u8::from(self.on_ground).into(),
            self.hp,
            self.stun,
            u8::from(self.frozen).into(),
            self.phase,
            self.pack.into(),
            self.route.ahead() as f64,
            self.fear.left,
            self.approach,
            self.breath.touch,
            self.breath.left(),
            self.catch.fish.into(),
        ]
    }

    /// Пробная тень: помнит о герое столько секунд, но идёт и бьёт вполсилы.
    pub(super) fn go_easy(&mut self, seconds: f64) {
        (self.is_trial, self.alert) = (true, seconds);
    }

    fn damage(&self) -> f64 {
        if self.is_trial {
            TRIAL_DAMAGE
        } else {
            self.kind.spec().dmg
        }
    }

    /// Гонится за героем, а не за постройкой.
    pub fn hunts(&self) -> bool {
        self.mood == Mood::Chase && self.prey.is_none() && !self.is_small()
    }

    /// Идти к точке столько секунд. `bold` — и сквозь свет, пока не дойдёт.
    pub(super) fn call(&mut self, seconds: f64, at: Vec2, bold: bool) {
        self.bold |= bold;
        self.approach = self.approach.max(seconds);
        self.lead = at;
        if self.mood != Mood::Flee && self.stun <= 0.0 {
            self.mood = Mood::Chase;
            self.prey = None;
            self.route.wait = 0.0;
        }
    }

    /// Звёздочка ниндзя ранила тень: столько секунд она идёт к нему, а не к герою. Тень налёта и
    /// лазутчика с курса не сбить.
    pub(super) fn grudge(&mut self, seconds: f64, at: Vec2) {
        if self.stun > 0.0 || self.is_small() {
            return;
        }
        (self.bold, self.approach, self.lead) = (false, seconds, at);
        if self.mood != Mood::Flee {
            self.mood = Mood::Chase;
            self.prey = None;
            self.route.wait = 0.0;
        }
    }

    /// Оглушить. Отход волны оглушение не обрывает, а испуг — да.
    pub(super) fn daze(&mut self, seconds: f64) {
        self.stun = self.stun.max(seconds);
        if !self.fear.wave {
            self.fear.calm();
        }
    }

    /// Удар из точки `from`. `true` — тень рассеялась.
    pub(super) fn hurt(&mut self, amount: f64, from: Vec2) -> bool {
        if !self.alive {
            return false;
        }
        self.hp -= amount;
        self.shake_mask();
        if self.kind == Shadow::Swarm {
            // Мотылёк рассыпается от одного удара.
            self.hp = 0.0;
        }
        self.alert = 4.0;
        if !self.fear.wave {
            self.mood = Mood::Chase;
            self.goal = from;
            self.fear.calm();
            self.velocity = self.velocity + (self.position - from).normalized() * 90.0;
        }
        self.alive = self.hp > 0.0;
        !self.alive
    }

    /// Ход тени. Мир на это время — глазами котика, за которым она охотится.
    pub(super) fn step(&mut self, world: &mut GameWorld, others: &mut Others) {
        self.phase += STEP;
        self.age += STEP;
        self.stun = (self.stun - STEP).max(0.0);
        self.alert = (self.alert - STEP * 0.5).max(0.0);
        self.flank_wait -= STEP;
        if self.flank_wait <= 0.0 {
            self.flank_wait = FLIP;
            self.flank = -self.flank;
        }
        self.face_quarry(world);
        let gap = self.position.distance_to(world.hero.position);
        self.arrive(world, others);
        if !self.stays(world, gap) {
            self.alive = false;
            return;
        }
        let (light, hero_light) = self.look_around(world);
        // У налёта и лазутчика свой курс: передышек они не знают.
        if self.stun <= 0.0 && !self.is_small() {
            self.breathe(world, others);
        }
        // Кто в гостях, того на улице нет: тень его не видит, не слышит и не бьёт. Мышку она тоже не
        // замечает: ищет котиков.
        let hidden = world.hero.indoors || world.hero.is_unseen();
        self.choose(world, if hidden { f64::INFINITY } else { gap }, light);
        let travels = self.aim(world);
        if self.kind == Shadow::Doppel {
            let frozen = self.stun <= 0.0 && !self.fear.wave && self.is_watched(world, gap);
            if frozen && !self.frozen {
                world.omens.push(Omen::Whisper { at: self.position });
            }
            self.frozen = frozen;
        }
        let speed = if self.stun > 0.0 || self.frozen {
            0.0
        } else {
            self.pace(hero_light) * world.chill_at(self.position)
        };
        let way = self.steer(world, gap, travels);
        let way = if self.is_gnawing() || self.is_at_bank() {
            Vec2::default()
        } else {
            self.keep_dry(world, way)
        };
        if way.length() > 0.01 && way.x().abs() > 0.05 {
            self.facing = sign(way.x());
        }
        if self.flies() {
            self.fly(world, way, speed);
        } else {
            self.walk(world, way, speed);
        }
        self.gnaw(world);
        if self.stun > 0.0 {
            return;
        }
        self.toil(world);
        if self.hunts() && !self.frozen && !hidden && gap < BITE {
            let knock = (world.hero.position - self.position).normalized() * 190.0;
            // Слышно и пока котик ещё неуязвим после прошлого удара: так в игре.
            world.hear(Sound::Hit, -4.0, 0.8);
            if world.hero.strike(self.damage(), knock, Hurt::Shadow) {
                world.omens.push(Omen::Bite {
                    kind: self.kind,
                    at: world.hero.position,
                });
                world.check_life();
            }
            self.alert = 3.0;
        }
    }

    /// Ход тени под песню у ядра: котик ей ни к чему, она стоит лицом к песне. Мотылёк повисает на месте, а пешая, кого
    /// песня застала в прыжке, сперва опускается на землю.
    pub(super) fn heed(&mut self, world: &GameWorld, song: Vec2) {
        self.phase += STEP;
        (self.mood, self.frozen) = (Mood::Still, false);
        let aside = song.x() - self.position.x();
        if aside.abs() > 4.0 {
            self.facing = sign(aside);
        }
        if self.flies() {
            self.fly(world, Vec2::default(), 0.0);
        } else {
            self.walk(world, Vec2::default(), 0.0);
        }
    }

    /// Дошла до того, к кому шла сквозь свет, или дороги к нему нет: дальше свет её гонит.
    fn arrive(&mut self, world: &GameWorld, others: &mut Others) {
        if self.bold && self.breath.touch >= self.patience(world, others) {
            self.bold = false;
        }
        if self.bold && self.route.is_done() {
            let near = self.position.distance_to(world.hero.position) <= route::GOAL_GAP;
            let nowhere = self.route.lost && self.touch_gap(world) > breath::RING;
            if (near && !self.route.lost) || nowhere {
                self.bold = false;
                self.approach = 0.0;
            }
        }
    }

    /// Остаётся ли в мире. Забывшая о герое растворяется, если он далеко.
    fn stays(&self, world: &GameWorld, gap: f64) -> bool {
        let is_busy = self.mood == Mood::Chase || self.is_small();
        if is_busy || self.fear.left > 0.0 || self.approach > 0.0 {
            return true;
        }
        let fade = if world.clock.is_night() {
            FADE_NIGHT
        } else {
            FADE
        };
        self.age <= GRACE || gap <= fade
    }

    /// Свет под тенью и у героя. Тем, кто его не боится, он не нужен.
    fn look_around(&mut self, world: &mut GameWorld) -> (f64, f64) {
        if self.kind.spec().light_flee == f64::INFINITY {
            return (0.0, 0.0);
        }
        let now = world.threat.steps;
        let here = self
            .light
            .look(&world.lights, self.position, now, LIGHT_STEPS);
        let hero = world.hero.position;
        let glimpse = &mut world.hero_light;
        (
            here,
            glimpse.look(&world.lights, hero, now, HERO_LIGHT_STEPS),
        )
    }

    fn choose(&mut self, world: &mut GameWorld, gap: f64, light: f64) {
        self.fear.fade();
        if self.fear.wave {
            self.prey = None;
            self.fear.count(self.kind);
        }
        self.approach = (self.approach - STEP).max(0.0);
        let dark = light <= self.kind.spec().light_flee;
        if self.stun > 0.0 {
            self.mood = Mood::Still;
        } else if self.fear.left > 0.0 {
            self.mood = Mood::Flee;
            self.prey = None;
        } else if self.approach > 0.0 && (dark || self.bold || self.is_raider()) {
            self.mood = Mood::Chase;
            self.prey = None;
        } else if dark {
            self.mood = self.decide(world, gap);
        } else {
            self.mood = Mood::Flee;
            self.prey = None;
        }
    }

    /// Чем заняться в темноте.
    fn decide(&mut self, world: &mut GameWorld, gap: f64) -> Mood {
        if self.is_spy() {
            return self.creep(world, gap);
        } else if self.finds_prey(world) {
            return Mood::Chase;
        }
        let (hunts, alert) = match self.kind {
            Shadow::Swarm => (gap < NOTICE, 2.0),
            Shadow::Burrower => (gap < crate::catalog::balance::BURROWER_HUNT_PX, 2.0),
            Shadow::Doppel => (gap < DOPPEL_HUNT, self.alert),
            Shadow::Shade if self.catch.fish > 0 => return self.sneak(world, gap),
            Shadow::Echo | Shadow::Shade => return self.listen(world, gap),
        };
        if hunts {
            self.alert = alert;
            Mood::Chase
        } else {
            Mood::Roam
        }
    }

    /// Эхо охотится, когда видит героя, слышит его или ещё помнит.
    fn listen(&mut self, world: &GameWorld, gap: f64) -> Mood {
        let eyes = if world.clock.is_night() { 170.0 } else { 120.0 };
        if gap < eyes && self.sees_hero(world) {
            self.alert = 3.0;
            Mood::Chase
        } else if world.hero.noise > LOUD && gap < EARSHOT {
            self.alert = 2.0;
            Mood::Chase
        } else if self.alert > 0.0 && gap < NOTICE {
            Mood::Chase
        } else if gap > EARSHOT {
            Mood::Roam
        } else {
            Mood::Still
        }
    }

    /// Выбрать, куда идти. `true` — идёт дорогой по клеткам, а не напрямик.
    fn aim(&mut self, world: &mut GameWorld) -> bool {
        let walks = self.mood == Mood::Flee && !self.flies();
        let hurries = self.fear.left > 0.0 || self.catch.fish > 0 || self.is_spy();
        let runs = walks && !self.fear.wave && hurries;
        if runs {
            // Дороги у бега нет, но застрявшей такая тень не считается.
            self.route.lost = false;
        } else {
            self.fear.run.stop();
        }
        match self.mood {
            Mood::Still => {}
            Mood::Chase => self.goal = self.prize(world),
            Mood::Flee if self.fear.wave => {
                if self.fear.starts() {
                    self.route.clear();
                    self.route.wait = 0.0;
                }
                self.goal = self.wave_goal(world);
            }
            Mood::Flee if self.flies() => self.goal = self.flee_air(),
            Mood::Flee if runs => self.goal = self.run(world),
            Mood::Flee => self.goal = self.flee_light(world),
            Mood::Roam => {
                self.wander -= STEP;
                if self.wander <= 0.0 {
                    self.wander = world.threat.dice.between(1.5, 3.5);
                    self.goal = self.stroll(world);
                }
            }
        }
        let travels = self.mood == Mood::Chase || walks && !runs;
        if !travels && !self.route.is_empty() {
            self.route.clear();
            self.route.go_on();
        } else if travels && self.before != self.mood {
            self.route.clear();
            self.route.wait = 0.0;
        }
        self.before = self.mood;
        travels
    }

    /// За чем гонится: постройка, точка, куда позвали, или герой.
    fn prize(&self, world: &GameWorld) -> Vec2 {
        match self.prey {
            Some(cell) => middle(cell),
            None if self.approach > 0.0 => self.lead,
            None => world.hero.position,
        }
    }

    /// Днём тени уходят прочь от героя, ночью кружат рядом.
    fn stroll(&self, world: &mut GameWorld) -> Vec2 {
        let away = self.position - world.hero.position;
        let day = !world.clock.is_night();
        let dice = &mut world.threat.dice;
        if day && away.length() > 1.0 {
            let far = self.position + away.normalized() * dice.between(120.0, 200.0);
            let (x, y) = (dice.between(-30.0, 30.0), dice.between(-20.0, 20.0));
            return far.offset(x, y);
        }
        let (x, y) = (dice.between(-110.0, 110.0), dice.between(-40.0, 40.0));
        self.position.offset(x, y)
    }

    /// Скорость. Тот, кто боится света, на свету у героя идёт медленнее.
    fn pace(&self, hero_light: f64) -> f64 {
        let spec = self.kind.spec();
        let slow = if self.is_trial { TRIAL_PACE } else { 1.0 };
        let share = spec.speed / ECHO_SPEED * slow;
        if self.fear.left > 0.0 {
            return ECHO_SPEED * share * 1.1;
        }
        if spec.light_flee < f64::INFINITY {
            let speed = match self.mood {
                Mood::Chase if hero_light < 0.3 => 172.0,
                Mood::Chase => 138.0,
                Mood::Flee => 175.0,
                _ => 150.0,
            };
            return speed * share;
        }
        let speed = ECHO_SPEED * share;
        if self.is_spy() {
            return if self.mood == Mood::Chase {
                SPY_SNEAK
            } else {
                speed
            };
        }
        // С добычей она убегает во весь дух, и всё же медленнее котика.
        let hurries = self.mood == Mood::Flee && self.catch.fish > 0;
        if self.mood == Mood::Chase || hurries {
            speed
        } else {
            speed * 0.6
        }
    }

    /// Смотрит ли на двойника хоть один герой. Кто копает или открыл окно, тот не смотрит.
    fn is_watched(&mut self, world: &GameWorld, gap: f64) -> bool {
        let alone = world.players() == 1;
        (0..world.players()).any(|who| {
            let hero = world.cat(who);
            // Одиночная игра меряет в начале кадра: вышедшая заново тень один кадр ещё «под взглядом».
            let gap = if alone {
                gap
            } else {
                self.position.distance_to(hero.position)
            };
            let near = gap < DOPPEL_GAZE_PX;
            let aside = self.position.x() - hero.position.x();
            let turned = aside.abs() > 4.0 && sign(aside) != hero.facing;
            if !near || turned || world.is_engrossed(who) || hero.is_dead() && !alone {
                false
            } else if who == world.seated() {
                self.sees_hero(world)
            } else {
                world.in_sight(cell_of(self.position), cell_of(hero.position))
            }
        })
    }

    fn sees_hero(&mut self, world: &GameWorld) -> bool {
        let (now, hero) = (world.threat.steps, world.hero.position);
        let from = cell_of(self.position);
        let Sight {
            seen, from: last, ..
        } = self.sight;
        let stale = seen.is_none_or(|seen| now - seen >= SIGHT_STEPS);
        if stale || hero.distance_to(self.sight.hero) > SIGHT_SHIFT || from != last {
            self.sight = Sight {
                clear: world.in_sight(from, cell_of(hero)),
                seen: Some(now),
                from,
                hero,
            };
        }
        self.sight.clear
    }

    // ---------------------------------------------------------------- ДВИЖЕНИЕ

    fn walk(&mut self, world: &GameWorld, way: Vec2, speed: f64) {
        let way = self.climb_ledge(world, way);
        let wall = |dx: f64, dy: f64| world.space().def_at(self.position.offset(dx, dy)).solid;
        if self.on_ground && way.x().abs() > 0.2 && wall(f64::from(self.facing) * 14.0, 0.0) {
            self.velocity.y = -JUMP as f32;
            self.on_ground = false;
        } else if self.on_ground && way.y() < -0.75 && !wall(0.0, -20.0) && self.can_climb(world) {
            // Следующая клетка прямо над головой.
            self.velocity.y = -JUMP as f32;
            self.on_ground = false;
            if let Some(next) = self.route.after() {
                let ahead = middle(next).x() - self.position.x();
                if ahead.abs() > 4.0 {
                    self.facing = sign(ahead);
                    self.velocity.x = (f64::from(self.facing) * speed.min(120.0)) as f32;
                }
            }
        }
        let change = ACCEL * STEP;
        self.velocity.x = move_toward(self.velocity.x(), way.x() * speed, change) as f32;
        if self.stun > 0.0 || self.frozen {
            self.velocity.x = move_toward(self.velocity.x(), 0.0, change) as f32;
        }
        self.velocity.y = (self.velocity.y() + GRAVITY * STEP).min(MAX_FALL) as f32;
        if self.is_gnawing() {
            self.hold_on(world);
        }
        let motion = self.velocity * STEP;
        let (size, sunk) = self.build();
        let space = world.space();
        let from = self.position.offset(0.0, sunk);
        let moved = space.move_body(Walker::Phantom, from, motion, size);
        self.position = moved.position.offset(0.0, -sunk);
        if moved.hit_y {
            self.velocity.y = 0.0;
        }
        self.on_ground = moved.hit_y && (self.on_ground || moved.on_ground);
        self.blocked = moved.hit_x;
        if moved.hit_x {
            self.velocity.x = 0.0;
        }
    }

    /// Рой летит без тяжести и чуть покачивается.
    fn fly(&mut self, world: &GameWorld, way: Vec2, speed: f64) {
        let mut want = way * speed;
        if speed > 0.0 {
            want.y = (want.y() + sin(self.phase * 7.0) * 18.0) as f32;
        }
        self.velocity = self.velocity.move_toward(want, FLIGHT_ACCEL * STEP);
        let motion = self.velocity * STEP;
        let space = world.space();
        let moved = space.move_body(Walker::Phantom, self.position, motion, MOTH);
        self.position = moved.position;
        self.blocked = moved.hit_x;
        if moved.hit_x {
            self.velocity.x = 0.0;
        }
        if moved.hit_y {
            self.velocity.y = 0.0;
        }
        self.on_ground = moved.on_ground;
    }
}

impl GameWorld {
    /// Нет ли между клетками стены. Стена в самой цели не в счёт.
    pub(super) fn in_sight(&self, from: (i32, i32), to: (i32, i32)) -> bool {
        let clear = |_, _| false;
        let hit = self
            .space()
            .first_on_ray(Ray::Sight, center(from), center(to), clear);
        hit.is_none_or(|hit| hit == to)
    }
}
