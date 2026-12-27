//! Директор ночи из scripts/autoload/threat.gd: какие тени выйдут, когда и откуда.
//! Теней он не водит, а только сообщает о них событиями. Тень налёта выходит вместе со всеми, а когда
//! и к чему она идёт, решает сам налёт.

mod exit;
mod plan;
mod record;

pub use exit::{vents_near, Ground};
pub use plan::{budget, crowd_limit, interval, is_quiet, Shadow, Tonight};

use crate::catalog::balance::*;
use crate::math::Vec2;
use crate::rng::Rng;
use crate::state::State;
use crate::worldgen::Cell;
use alloc::{collections::VecDeque, vec::Vec};
use exit::{center, distance};

/// Половину минуты тени подходят, половину — дают передышку.
const WAVE: f64 = 30.;
/// Сколько теней выходит за одну волну. Тихой ночью одна.
const WAVE_SIZE: u32 = 2;
/// Кто-то стоит ближе стольких пикселей к базе столько секунд — все отходят на REST
/// и ещё PAUSE секунд не копят новую стоянку.
const RING: f64 = 112.;
const HOLD: f64 = 10.;
const REST: f64 = 20.;
const PAUSE: f64 = 6.;
/// Сколько секунд тень идёт сквозь свет в тихую ночь. В обычную — до конца волны.
const QUIET_SEEK: f64 = 90.;
/// Застрявшая тень выходит заново. Столько раз за ночь — тени одного вида и все вместе.
const REBIRTHS: u32 = 3;
const REBIRTHS_ALL: u32 = 9;

/// Герой, за которым могут охотиться.
#[derive(Clone, Copy, Debug)]
pub struct Hero {
    pub at: Vec2,
    /// Сколько теней уже гонится за ним.
    pub chased: usize,
}

/// Тень в мире глазами директора.
#[derive(Clone, Copy, Debug, State)]
pub struct Body {
    pub kind: Shadow,
    /// Номер стаи, 0 — сама по себе.
    pub pack: u32,
    /// Пикселей до своего героя или до машины базы.
    pub gap: f64,
    /// Отдыхает после общего выдоха.
    pub resting: bool,
    /// Налёт до удара и осада идут своим курсом.
    pub on_duty: bool,
    /// Лазутчик соседа, в счёт ночи не идёт.
    pub spy: bool,
}

/// Что происходит в этом шаге.
#[derive(Clone, Copy, Debug)]
pub struct Scene<'a> {
    pub tonight: Tonight,
    /// На часах ночь.
    pub dark: bool,
    /// Волны ведёт глава кампании, директор выпускает только её тени.
    pub scripted: bool,
    /// Правило мира сервера. 1 — обычная ночь, 0 — ночь без теней.
    pub danger: f64,
    /// Первым идёт хозяин мира. Тех, кого сейчас не тронуть, в списке нет.
    pub heroes: &'a [Hero],
    /// Точка возрождения у лагеря. От неё считают, если героев нет.
    pub home: Vec2,
    pub bodies: &'a [Body],
    /// Постройки базы. Тень, вышедшая вплотную к ним, уже стоит у базы.
    pub base: &'a [Vec2],
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Event {
    /// Из вентиляции пошёл пар. Через VENT_TELEGRAPH секунд оттуда выйдет тень.
    Warning { cell: Cell, kind: Shadow },
    /// Тень вышла, стая выходит несколькими событиями.
    Arrival {
        kind: Shadow,
        at: Vec2,
        pack: u32,
        /// Столько секунд идёт к герою сквозь свет.
        seek: Option<f64>,
        /// Это тень налёта, она идёт к постройке.
        raid: bool,
    },
    /// Волна кончилась, все отходят от базы на столько секунд.
    Retreat { seconds: f64 },
    /// Тени засиделись у базы. Те, кто в кольце, отходят и потом отдыхают.
    Breath { rest: f64, pause: f64 },
}

/// Тень, которая вот-вот выйдет.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Pending {
    pub cell: Cell,
    pub kind: Shadow,
    pub seconds: f64,
    /// Тень налёта.
    pub raid: bool,
}

#[derive(State)]
pub struct Night {
    pub active: bool,
    /// Смена, в которую ночь началась.
    pub day: i32,
    pub budget: f64,
    /// Кто ещё выйдет.
    pub roster: VecDeque<Shadow>,
    pub pending: Vec<Pending>,
    /// Секунд до следующей тени.
    pub spawn_timer: f64,
    /// Секунд с начала ночи, по ним чередуются волны.
    pub clock: f64,
    /// Вышло в этой волне.
    pub sent: u32,
    /// Сколько секунд подряд у базы кто-то стоит.
    pub crowded: f64,
    /// Длина последнего отзыва. 0 — этой ночью волну ещё не отзывали.
    recalled: f64,
    /// Сколько теней каждого вида вышло заново.
    reborn: [u32; Shadow::ALL.len()],
    players: i32,
    resting: bool,
    retreat_due: bool,
    relay_seen: bool,
    packs: u32,
    rng: Rng,
    /// Тени этого шага вместе с только что вышедшими.
    bodies: Vec<Body>,
}

impl Night {
    pub fn new(seed: i64) -> Self {
        Self {
            active: false,
            day: 0,
            budget: 0.,
            roster: VecDeque::new(),
            pending: Vec::new(),
            players: 1,
            spawn_timer: 0.,
            clock: 0.,
            sent: 0,
            resting: false,
            retreat_due: false,
            crowded: 0.,
            recalled: 0.,
            reborn: [0; Shadow::ALL.len()],
            relay_seen: false,
            packs: 0,
            rng: Rng::new(seed),
            bodies: Vec::new(),
        }
    }

    /// Ночь ещё не начиналась, а случай и счёт стай у неё прежние (`Threat.reset`).
    pub(crate) fn forget(self) -> Self {
        Self {
            rng: self.rng,
            packs: self.packs,
            ..Self::new(0)
        }
    }

    /// Ночь из записи края, куда котик вернулся. Часы волн у игры одни, и они идут дальше.
    pub(crate) fn keep_pace(&mut self, old: &Self) {
        (self.clock, self.resting) = (old.clock, old.resting);
    }

    /// Один шаг длиной dt секунд. События дописываются в events по порядку.
    pub fn step(&mut self, dt: f64, scene: &Scene, ground: &mut Ground, events: &mut Vec<Event>) {
        self.release(dt, scene, ground, events);
        self.lead(dt, scene, ground, events);
    }

    /// Вторая половина шага: ночь начинается и кончается, тени отходят волнами и зовут следующих.
    /// Между половинами идёт налёт.
    pub(crate) fn lead(
        &mut self,
        dt: f64,
        scene: &Scene,
        ground: &mut Ground,
        events: &mut Vec<Event>,
    ) {
        let tonight = &scene.tonight;
        if scene.scripted {
            return;
        }
        let is_night = scene.dark || tonight.relay;
        if is_night && !self.active {
            self.begin(scene);
        } else if !is_night && self.active {
            self.end();
        }
        if !self.active {
            return;
        }
        self.breathe(dt, events);
        if tonight.relay && !self.relay_seen {
            // Релей запустили посреди ночи, его очки добавляются к ночным.
            self.relay_seen = true;
            let extra = NIGHT_BUDGET_PER_T * THREAT_RELAY * plan::team_factor(self.players);
            self.budget += extra;
            let more = tonight.roster(extra, self.day, self.doppels());
            self.roster.extend(more);
            self.hurry_doppel(0);
        }
        self.clock += dt;
        let quiet = is_quiet(self.day, tonight.relay);
        if !quiet && self.clock % (WAVE * 2.) >= WAVE {
            if !self.resting {
                events.push(Event::Retreat { seconds: WAVE });
                self.recalled = WAVE;
                self.retreat_due = true;
            }
            self.resting = true;
            return;
        }
        let pause = interval(tonight.level(), tonight.players);
        if self.resting {
            self.resting = false;
            self.sent = 0;
            self.spawn_timer = pause.min(1.5);
        }
        self.spawn_timer -= dt;
        if self.spawn_timer > 0. || self.roster.is_empty() {
            return;
        }
        let crowd = self.units() + self.pending.len();
        let limit = crowd_limit(tonight.level(), tonight.players, self.day, tonight.relay);
        if crowd as i32 >= limit || self.sent >= if quiet { 1 } else { WAVE_SIZE } {
            return;
        }
        self.spawn_timer = pause;
        let Some(kind) = self.roster.pop_front() else {
            return;
        };
        if kind == Shadow::Doppel && self.doppels() > 0 {
            return;
        }
        if self.call(kind, scene, ground, events) {
            self.sent += 1;
        } else {
            self.roster.push_front(kind);
        }
    }

    /// Состояние генератора случайных чисел.
    pub fn rng_state(&self) -> i64 {
        self.rng.state()
    }

    /// Случай ночи. Из него же берут записку, которую уронила тень.
    pub(crate) fn rng(&mut self) -> &mut Rng {
        &mut self.rng
    }

    /// Днём без дела: никто не выходит и отзывать некого.
    pub fn is_idle(&self) -> bool {
        !self.active && self.pending.is_empty() && !self.retreat_due
    }

    /// Можно ли тени этого вида выйти заново.
    pub fn can_be_reborn(&self, kind: Shadow) -> bool {
        self.reborn.iter().sum::<u32>() < REBIRTHS_ALL && self.reborn[kind as usize] < REBIRTHS
    }

    pub fn note_rebirth(&mut self, kind: Shadow) {
        self.reborn[kind as usize] += 1;
    }

    /// Клетка, из которой до `anchor` есть дорога: у вентиляции или в пещере, ближняя к `at`.
    /// В `avoid` тень уже была, туда — только если больше некуда.
    pub fn rebirth_cell(
        &mut self,
        ground: &mut Ground,
        at: Vec2,
        anchor: Vec2,
        avoid: Option<Cell>,
    ) -> Option<Cell> {
        ground.rebirth(&mut self.rng, at, anchor, avoid)
    }

    /// Выпустить тень из этой вентиляции. Так же зовёт своих глава кампании.
    pub fn warn(&mut self, cell: Cell, kind: Shadow, events: &mut Vec<Event>) {
        self.pending.push(Pending {
            cell,
            kind,
            seconds: VENT_TELEGRAPH,
            raid: false,
        });
        events.push(Event::Warning { cell, kind });
    }

    /// Через столько секунд отсюда выйдет тень налёта.
    pub(crate) fn warn_raid(&mut self, cell: Cell, seconds: f64) {
        self.pending.push(Pending {
            cell,
            kind: Shadow::Echo,
            seconds,
            raid: true,
        });
    }

    /// Налёт кончился, а тень до постройки не дошла: в счёт ночи она больше не идёт. Возвращает место
    /// в очереди, если она ещё и не вышла.
    pub(crate) fn call_off_raid(&mut self) -> Option<usize> {
        self.bodies.retain(|body| !body.on_duty);
        let place = self.pending.iter().position(|exit| exit.raid)?;
        self.pending.remove(place);
        Some(place)
    }

    /// Выйдет ли ещё тень налёта.
    pub(crate) fn awaits_raider(&self) -> bool {
        self.pending.iter().any(|exit| exit.raid)
    }

    fn begin(&mut self, scene: &Scene) {
        let tonight = &scene.tonight;
        self.active = true;
        self.day = tonight.day;
        self.players = tonight.players;
        self.relay_seen = tonight.relay;
        let points = budget(tonight.level(), self.players, self.day, tonight.relay);
        self.budget = points * scene.danger;
        let mut rest = tonight.roster(self.budget, self.day, self.doppels());
        // Первым эхо на разведку, сразу за ним стая: иначе эхо займут все места.
        let mut roster = VecDeque::new();
        if rest.front() == Some(&Shadow::Echo) {
            roster.extend(rest.pop_front());
        }
        if let Some(i) = rest.iter().position(|&kind| kind == Shadow::Swarm) {
            roster.extend(rest.remove(i));
        }
        self.rng.shuffle(rest.make_contiguous());
        roster.append(&mut rest);
        self.roster = roster;
        if tonight.relay {
            self.hurry_doppel(1);
        }
        self.spawn_timer = interval(tonight.level(), self.players).min(3.);
        self.sent = 0;
        self.clock = 0.;
        self.resting = false;
        self.crowded = 0.;
        self.recalled = 0.;
        self.reborn = Default::default();
    }

    fn end(&mut self) {
        self.recalled = 0.;
        self.reborn = Default::default();
        self.active = false;
        self.roster.clear();
        self.sent = 0;
        self.clock = 0.;
        self.resting = false;
        self.retreat_due = false;
        self.crowded = 0.;
        self.relay_seen = false;
    }

    /// Стая считается за одну тень.
    fn units(&self) -> usize {
        let bodies = &self.bodies;
        let counted = bodies.iter().enumerate().filter(|(i, body)| {
            let packmate = |other: &Body| !other.spy && other.pack == body.pack;
            !body.spy && (body.pack == 0 || !bodies[..*i].iter().any(packmate))
        });
        counted.count()
    }

    /// Двойники в мире и те, что уже выходят.
    fn doppels(&self) -> usize {
        let bodies = self.bodies.iter().map(|body| body.kind);
        let pending = self.pending.iter().map(|exit| exit.kind);
        bodies
            .chain(pending)
            .filter(|&kind| kind == Shadow::Doppel)
            .count()
    }

    /// При удержании сигнала двойник не ждёт конца перемешанного состава.
    fn hurry_doppel(&mut self, place: usize) {
        let found = self.roster.iter().position(|&kind| kind == Shadow::Doppel);
        if let Some(i) = found.filter(|&i| i > place) {
            self.roster.remove(i);
            self.roster.insert(place, Shadow::Doppel);
        }
    }

    /// База под давлением непрерывно, даже если тени меняются. Считаем это время
    /// и отзываем всех разом.
    fn breathe(&mut self, dt: f64, events: &mut Vec<Event>) {
        let mut ring = self.bodies.iter().filter(|body| !body.on_duty && !body.spy);
        let near = ring.any(|body| body.gap <= RING);
        if !near || self.bodies.iter().any(|body| body.resting) {
            self.crowded = 0.;
            return;
        }
        self.crowded += dt;
        if self.crowded >= HOLD {
            self.crowded = 0.;
            events.push(Event::Breath {
                rest: REST,
                pause: PAUSE,
            });
        }
    }

    /// Первая половина шага: выходят те, чей телеграф кончился.
    pub(crate) fn release(
        &mut self,
        dt: f64,
        scene: &Scene,
        ground: &mut Ground,
        events: &mut Vec<Event>,
    ) {
        self.bodies.clear();
        self.bodies.extend_from_slice(scene.bodies);
        // Волну отзывают ещё раз: эти тени в момент первого отзыва только выходили.
        if core::mem::take(&mut self.retreat_due) {
            events.push(Event::Retreat { seconds: WAVE });
        }
        for mut exit in core::mem::take(&mut self.pending) {
            exit.seconds -= dt;
            if exit.seconds > 0. {
                self.pending.push(exit);
            } else {
                self.arrive(
                    exit.kind,
                    center(exit.cell),
                    exit.raid,
                    scene,
                    ground,
                    events,
                );
            }
        }
    }

    /// Найти место и выпустить. false — выходить неоткуда.
    fn call(
        &mut self,
        kind: Shadow,
        scene: &Scene,
        ground: &mut Ground,
        events: &mut Vec<Event>,
    ) -> bool {
        let hero = target(scene);
        let vent = ground.pick_vent(&mut self.rng, hero, kind).or_else(|| {
            let flee = kind.spec().light_flee;
            kind.seeks()
                .then(|| ground.dark_mouth(hero, flee))
                .flatten()
        });
        if let Some(vent) = vent {
            self.warn(vent, kind, events);
            return true;
        }
        let cave = ground.cave(&mut self.rng, hero);
        if let Some(cave) = cave {
            self.arrive(kind, center(cave), false, scene, ground, events);
        }
        cave.is_some()
    }

    fn arrive(
        &mut self,
        kind: Shadow,
        mut at: Vec2,
        raid: bool,
        scene: &Scene,
        ground: &mut Ground,
        events: &mut Vec<Event>,
    ) {
        let hero = nearest(scene.heroes, at);
        let mut seek = None;
        if let Some(hero) = hero.filter(|_| kind.seeks() && !raid) {
            at = ground.recheck(at, hero);
            let quiet = scene.scripted || is_quiet(self.day, scene.tonight.relay);
            seek = Some(if quiet { QUIET_SEEK } else { WAVE });
        }
        let mut count = 1;
        let mut pack = 0;
        if kind == Shadow::Swarm {
            let size = kind.spec().pack.unwrap_or(1);
            count = self
                .rng
                .int(size - SWARM_PACK_SPREAD, size + SWARM_PACK_SPREAD);
            self.packs += 1;
            pack = self.packs;
        }
        for _ in 0..count {
            if self.bodies.len() as i32 >= MAX_PHANTOMS {
                break;
            }
            let mut at = at;
            if count > 1 {
                at.x += self.rng.range(-10., 10.);
                at.y += self.rng.range(-8., 4.);
            }
            let near = scene.heroes.first().map(|hero| hero.at);
            let near = near.iter().chain(scene.base);
            let gap = near
                .map(|&place| distance(at, place))
                .fold(f64::INFINITY, f64::min);
            self.bodies.push(Body {
                kind,
                pack,
                gap,
                resting: false,
                on_duty: raid,
                spy: false,
            });
            events.push(Event::Arrival {
                kind,
                at,
                pack,
                seek,
                raid,
            });
        }
    }
}

/// Герой, за которым гонится меньше всего теней. Из равных — дальний от базы.
fn target(scene: &Scene) -> Vec2 {
    let mut best: Option<(&Hero, f64)> = None;
    for hero in scene.heroes {
        let far = distance(hero.at, scene.home);
        let better = best.is_none_or(|(other, distance)| {
            hero.chased < other.chased || hero.chased == other.chased && far > distance
        });
        if better {
            best = Some((hero, far));
        }
    }
    best.map_or(scene.home, |(hero, _)| hero.at)
}

/// Герой, у которого тень вышла.
fn nearest(heroes: &[Hero], at: Vec2) -> Option<Vec2> {
    let gap = |hero: &Hero| {
        let (dx, dy) = (hero.at.x - at.x, hero.at.y - at.y);
        dx * dx + dy * dy
    };
    let mut heroes = heroes.iter();
    let first = heroes.next()?;
    let closest = heroes.fold(
        first,
        |best, hero| if gap(hero) < gap(best) { hero } else { best },
    );
    Some(closest.at)
}
