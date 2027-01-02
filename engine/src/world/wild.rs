//! Дикий червь (scripts/entities/giant_worm.gd). Живёт в глубине, слеп и ползёт на шум: грызёт мягкую
//! породу, кусает с замахом, боится света и камня. Каждый третий удар его злит, а побеждённый уползает
//! и оставляет рудный клубок. Кто трижды угостит его лакомством, тому он [друг](tame), а ночью такие же
//! приходят к [ящикам](raid) ручных. Рисует его [`crate::worm`].

mod crawl;
mod raid;
mod reach;
mod tame;

use super::{ninja::touches, Cause, GameWorld, STEP};
use crate::{
    body::{cell_of, center},
    catalog::{balance::*, Item},
    hero::{Hero, Hurt},
    inventory::Stack,
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
    worldgen::Cell,
    worm::{self, Breed, Figure, Mouth},
};
use alloc::{collections::BTreeMap, format, string::String, vec::Vec};
use core::f64::consts::TAU;
use crawl::Route;
use raid::{Meal, Raid};

const LEFT: Vec2 = Vec2 { x: -1.0, y: 0.0 };
const RIGHT: Vec2 = Vec2 { x: 1.0, y: 0.0 };
const DOWN: Vec2 = Vec2 { x: 0.0, y: 1.0 };
/// Тело головы и сколько точек следа приходится на колечко. Точки следа не ближе стольких пикселей.
const SIZE: Vec2 = Vec2 { x: 16.0, y: 16.0 };
const DOTS: usize = 3;
const DOT: f64 = 2.7;
/// Ближе он кусает, а стоит вплотную — ждёт следующего укуса. Спокойный останавливается раньше.
const BITE_REACH: f64 = 18.0;
const CLOSE: f64 = 12.0;
const POLITE: f64 = 30.0;
/// Замах достаёт котика не дальше стольких пикселей.
const BITTEN: f64 = 24.0;
/// Столько секунд помнит, где слышал котика.
const MEMORY: f64 = 4.0;
/// Испугался света — отползает столько секунд, а потом столько же ищет дорогу в обход.
const SCARED: f64 = 1.0;
const SHY: f64 = 12.0;
/// За столько секунд уползает в глубину. Часы тогда идут вдвое быстрее.
const SINK: f64 = 1.2;
/// Сколько секунд светлый после удара.
const FLASH: f64 = 0.25;
/// Раз в столько секунд игра смотрит, не спустился ли кто в глубину. Все поднялись или ушли дальше
/// `LOST` — через `ALONE` секунд уползает и червь.
const WATCH: f64 = 2.0;
const ALONE: f64 = 40.0;
const LOST: f64 = 1400.0;
/// «WORM»: сид его появления не совпадает с сидом мира.
const SALT: i64 = 0x574F_524D;

/// Чем занят червь.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Doing {
    Wanders,
    Hunts,
    /// Замахнулся.
    Bites,
    /// Отползает от удара или от света.
    Recoils,
    /// Уползает в глубину.
    Sinks,
    /// Жуёт угощение.
    Eats,
    /// Жуёт груз из ящика.
    Raids,
}

#[derive(Clone, Debug, State)]
pub struct Wild {
    pub doing: Doing,
    pub position: Vec2,
    /// Куда смотрит голова.
    pub dir: Vec2,
    pub hp: f64,
    /// Уже не противник: побеждён, приручён или уходит от ящика.
    beaten: bool,
    /// Часы рисунка, а при укусе и уходе — сколько он длится.
    clock: f64,
    /// След головы, новые точки в конце: по нему лежат колечки.
    trail: Vec<Vec2>,
    /// Где он слышал котика и сколько ещё это помнит.
    goal: Option<Vec2>,
    heard: f64,
    route: Route,
    /// Сколько секунд он грызёт клетку и сколько зажат со всех сторон.
    gnaws: f64,
    stuck: f64,
    bite_rest: f64,
    /// Через сколько секунд повернёт, а отползая — остановится. И куда отползает.
    pause: f64,
    flee: Vec2,
    /// Сколько ещё ищет дорогу по темноте и какие клетки уже проверил: светло ли там.
    shy: f64,
    lit: BTreeMap<Cell, bool>,
    /// Сколько ударов вытерпел. Пока колечки сжаты, новый не пройдёт.
    blows: i32,
    shield: f64,
    hurt: f64,
    /// Сколько сердечек у того, кто его угощал, и кто это был.
    pub hearts: u8,
    friend: Option<i64>,
    /// Столько секунд не кусает и столько ещё жуёт.
    calm: f64,
    chews: f64,
    /// Сколько уже ждёт угощения. Не дождался — столько секунд не верит лакомству.
    waits: f64,
    offence: f64,
    /// Когда свет снова отнимет сердечко.
    heart_rest: f64,
    /// О чём он уже рассказал: что боится света и что чует лакомство.
    told_light: bool,
    told_smell: bool,
    /// Он пришёл к ящику, и вот что от набега осталось.
    is_raider: bool,
    meal: Option<Meal>,
    /// По номеру его находит клякса.
    pub(super) number: u32,
    rng: Rng,
    gone: bool,
}

/// Что мир помнит о диких червях.
#[derive(Clone, Debug, State)]
pub(super) struct Den {
    /// Через сколько секунд снова посмотреть, кто в глубине, и сколько червь уже без котиков.
    watch: f64,
    alone: f64,
    /// В этот день червя победили: до рассвета новый не придёт.
    rest_day: i64,
    /// К кому он приполз. Уползёт — и котику расскажут, что с ним можно дружить.
    met: Option<i64>,
    /// Сколько раз он пробовал появиться: у каждой попытки свои точки.
    tries: i64,
    /// Чья ночь уже разыграна и какие набеги в пути.
    night: i64,
    raids: Vec<Raid>,
}

impl Default for Den {
    fn default() -> Self {
        Self {
            watch: 0.0,
            alone: 0.0,
            rest_day: -1,
            met: None,
            tries: 0,
            night: -1,
            raids: Vec::new(),
        }
    }
}

impl Den {
    /// Котик улетел в другой край: о тамошних червях ещё ничего не известно, а попытки у игры считаются
    /// подряд.
    pub fn move_on(&self) -> Self {
        Self {
            tries: self.tries,
            ..Self::default()
        }
    }
}

impl Wild {
    /// Червь появился в этой точке, тело тянется в сторону `tail`.
    fn new(number: u32, position: Vec2, tail: Vec2, seed: u32) -> Self {
        let dots = (0..WORM_SEGMENTS as usize * DOTS).rev();
        let dot = |k: usize| position + tail * k as f64 * DOT;
        Self {
            doing: Doing::Wanders,
            position,
            dir: LEFT,
            hp: WORM_HP,
            beaten: false,
            clock: 0.0,
            trail: dots.map(dot).collect(),
            goal: None,
            heard: 0.0,
            route: Route::default(),
            gnaws: 0.0,
            stuck: 0.0,
            bite_rest: 0.0,
            pause: 0.0,
            flee: LEFT,
            shy: 0.0,
            lit: BTreeMap::new(),
            blows: 0,
            shield: 0.0,
            hurt: 0.0,
            hearts: 0,
            friend: None,
            calm: 0.0,
            chews: 0.0,
            waits: 0.0,
            offence: 0.0,
            heart_rest: 0.0,
            told_light: false,
            told_smell: false,
            is_raider: false,
            meal: None,
            number,
            rng: Rng::new(seed.into()),
            gone: false,
        }
    }

    /// Ползёт к котику, кусает или отпрянул после удара.
    pub fn is_hunting(&self) -> bool {
        let hunts = [Doing::Hunts, Doing::Bites, Doing::Recoils];
        !self.beaten && hunts.contains(&self.doing)
    }

    /// Можно ли его ударить или угостить.
    pub(super) fn is_foe(&self) -> bool {
        !self.beaten && self.doing != Doing::Sinks
    }

    /// На сколько он сжался, уползая.
    fn shrink(&self) -> f64 {
        if self.doing == Doing::Sinks {
            (self.clock / SINK).clamp(0.0, 1.0)
        } else {
            0.0
        }
    }

    /// Середины колечек, голова первая.
    pub fn rings(&self) -> Vec<Vec2> {
        worm::rings(self.position, &self.trail)
    }

    /// Ближайшее к точке колечко, если до его края не дальше стольких пикселей.
    pub(super) fn ring_near(&self, at: Vec2, reach: f64) -> Option<Vec2> {
        let mut best: Option<(f64, Vec2)> = None;
        for (k, ring) in self.rings().into_iter().enumerate() {
            let gap = ring.distance_to(at) - worm::radius(k, self.shrink());
            if gap <= reach && best.is_none_or(|(near, _)| gap < near) {
                best = Some((gap, ring));
            }
        }
        best.map(|(_, ring)| ring)
    }

    /// Попал ли взмах в голову или в любое колечко.
    fn is_hit(&self, at: Vec2, reach: f64) -> bool {
        let half = reach * 0.5;
        self.is_foe()
            && (touches((self.position, SIZE), half, at) || self.ring_near(at, half).is_some())
    }

    /// Что у него видно в этом кадре.
    pub fn figure(&self) -> Figure {
        Figure {
            rings: self.rings(),
            dir: self.dir,
            clock: self.clock,
            mouth: match self.doing {
                Doing::Bites => Mouth::Bites,
                Doing::Eats | Doing::Raids => Mouth::Chews,
                _ => Mouth::Shut,
            },
            hurt: self.hurt > 0.0,
            shrink: self.shrink(),
            hearts: self.hearts,
        }
    }

    /// Червь в числах: по ним его сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 27] {
        let goal = self.goal.unwrap_or(Vec2::new(-1.0, -1.0));
        let tail = self.trail.first().copied().unwrap_or_default();
        [
            f64::from(self.doing as u8),
            self.position.x(),
            self.position.y(),
            self.dir.x(),
            self.dir.y(),
            self.hp,
            u8::from(self.beaten).into(),
            self.clock,
            tail.x(),
            tail.y(),
            goal.x(),
            goal.y(),
            self.heard,
            self.route.len() as f64,
            self.gnaws,
            self.stuck,
            self.bite_rest,
            self.pause,
            self.shy,
            self.blows.into(),
            self.shield,
            self.hearts.into(),
            self.calm,
            self.chews,
            self.waits,
            self.offence,
            self.meal.as_ref().map_or(0.0, |meal| meal.left),
        ]
    }

    /// Состояние его случая.
    pub fn rolls(&self) -> i64 {
        self.rng.state()
    }

    fn step(&mut self, world: &mut GameWorld) {
        self.clock += STEP;
        for wait in [
            &mut self.hurt,
            &mut self.bite_rest,
            &mut self.heard,
            &mut self.shield,
            &mut self.calm,
            &mut self.offence,
            &mut self.heart_rest,
            &mut self.shy,
        ] {
            *wait = (*wait - STEP).max(0.0);
        }
        match self.doing {
            Doing::Sinks => {
                self.clock += STEP;
                self.gone = self.clock > SINK;
            }
            Doing::Bites => self.bite(world),
            Doing::Eats => self.chew(world),
            Doing::Raids => self.devour(world),
            Doing::Recoils => {
                self.pause -= STEP;
                if self.pause <= 0.0 {
                    self.doing = Doing::Wanders;
                    // Прежняя дорога начиналась не отсюда.
                    self.route.forget();
                }
                self.crawl(world, self.flee, WORM_SPEED, false);
            }
            Doing::Wanders | Doing::Hunts => self.think(world),
        }
    }

    /// Слушает и решает, куда ползти: на шум котика, а не слышно никого — гуляет.
    fn think(&mut self, world: &mut GameWorld) {
        let breed = Breed::of(world.land.biome);
        let treat = self.smell(world);
        let hero = treat.or_else(|| self.hear(world));
        self.sniff(world, treat, &breed);
        if let Some(who) = hero {
            self.goal = Some(world.cat(who).position);
            self.heard = MEMORY;
            self.doing = Doing::Hunts;
        } else if self.heard <= 0.0 {
            self.doing = Doing::Wanders;
            self.goal = None;
        }
        let at = |who: usize| world.cat(who).position;
        // К котику в свету он не тянется и из темноты.
        let close =
            hero.filter(|&who| treat.is_none() && at(who).distance_to(self.position) < BITE_REACH);
        let is_lit = |at: Vec2| world.scares_worm(cell_of(at));
        if is_lit(self.position) || close.is_some_and(|who| is_lit(at(who))) {
            return self.shy_away(world, hero, &breed);
        }
        let Some(goal) = self.goal.filter(|_| self.doing == Doing::Hunts) else {
            self.pause -= STEP;
            if self.pause <= 0.0 {
                self.pause = self.rng.between(2.0, 4.0);
                self.dir = Vec2::from_angle(f64::from(self.rng.randf()) * TAU);
            }
            return self.crawl(world, self.dir, WORM_WANDER_SPEED, false);
        };
        let to = goal - self.position;
        let far = to.length();
        if self.calm > 0.0 {
            if far < POLITE {
                return;
            }
        } else if hero.is_some() && far < BITE_REACH && self.bite_rest <= 0.0 {
            return self.wind_up(world);
        }
        if far < CLOSE {
            // Вплотную ждёт следующего укуса, а не проскакивает мимо.
            if far > 1.0 {
                self.turn_to(to.normalized());
            }
        } else if !self.follow_route(world, goal) {
            self.crawl(world, to.normalized(), WORM_SPEED, true);
        }
    }

    /// Свет прогоняет его в темноту и отнимает сердечко. Дальше он ищет дорогу в обход.
    fn shy_away(&mut self, world: &mut GameWorld, hero: Option<usize>, breed: &Breed) {
        if let Some(who) = hero.filter(|_| !self.told_light) {
            self.told_light = true;
            let name = breed.name;
            let words = format!("{name} щурится от света и уползает! Фонари его отпугивают.");
            world.tell_cat(who, words);
            // Опасность позади — самое время узнать, что с ним можно дружить.
            world.introduce_worm(who);
        }
        if self.hearts > 0 && self.heart_rest <= 0.0 {
            self.hearts -= 1;
            self.heart_rest = PET_HEART_LOSS_CD;
        }
        self.flee = self.dark_side(world);
        (self.doing, self.pause) = (Doing::Recoils, SCARED);
        self.shy = SHY;
        self.lit.clear();
    }

    /// Кого слышит: ближайшего котика вблизи или шумного подальше. Мышку он не слышит.
    fn hear(&self, world: &GameWorld) -> Option<usize> {
        world.cat_near(self.position, |hero| {
            let far = hero.position.distance_to(self.position);
            let loud = hero.noise >= WORM_HEAR_NOISE && far < WORM_HEAR_FAR;
            hero.is_noticed() && (far < WORM_HEAR_NEAR || loud)
        })
    }

    fn wind_up(&mut self, world: &mut GameWorld) {
        (self.doing, self.clock) = (Doing::Bites, 0.0);
        world.hear_from(self.position, Sound::Power, -6.0, 0.4);
    }

    fn bite(&mut self, world: &mut GameWorld) {
        self.clock += STEP;
        if self.clock < WORM_BITE_WINDUP {
            return;
        }
        if let Some(who) = world.cat_within(self.position, BITTEN) {
            let push = (world.cat(who).position - self.position).normalized() * WORM_BITE_KNOCK;
            let is_shy = world.has_shy_worm();
            let harm = if is_shy {
                WORM_BITE.min(world.cat(who).hp - 1.0).max(0.0)
            } else {
                WORM_BITE
            };
            world.as_cat(who, |world| {
                if world.hero.strike(harm, push, Hurt::Worm) {
                    world.check_life();
                }
            });
            world.hear_from(self.position, Sound::Hit, -4.0, 0.5);
            if (world.cat(who).is_dead() || is_shy) && !world.bell_only {
                return self.settle(world, who);
            }
        }
        self.bite_rest = WORM_BITE_GAP;
        self.doing = Doing::Hunts;
    }

    /// Прогнал котика домой и уполз спать. До рассвета он не вернётся: за мешком спускаются спокойно. В Godot он ждал у
    /// мешка, и новичок погибал там раз за разом. А в первые дни кусает раз — и уползает сам.
    fn settle(&mut self, world: &mut GameWorld, who: usize) {
        // Ночью котик проснётся уже завтра.
        world.den.rest_day = world.clock.day + i64::from(world.clock.is_night());
        let name = Breed::of(world.land.biome).name;
        let words = if world.cat(who).is_dead() {
            "уполз спать до рассвета: за мешком можно идти спокойно."
        } else {
            "куснул и сам испугался! Он слепой и боится света: держи фонарь под лапой."
        };
        let words = format!("{name} {words}");
        world.tell_cat(who, words);
        world.introduce_worm(who);
        self.sink();
    }

    /// Уползает в глубину.
    fn sink(&mut self) {
        (self.beaten, self.meal) = (true, None);
        (self.doing, self.clock) = (Doing::Sinks, 0.0);
    }
}

impl GameWorld {
    /// Сказать котику на этом месте.
    fn tell_cat(&mut self, who: usize, words: String) {
        self.as_cat(who, |world| world.said.push(words));
    }

    pub(super) fn move_wilds(&mut self) {
        let mut wilds = core::mem::take(&mut self.wilds);
        for worm in &mut wilds {
            worm.step(self);
        }
        wilds.retain(|worm| !worm.gone);
        self.wilds = wilds;
    }

    /// Червь, которого заденет взмах или звёздочка.
    pub(super) fn wild_at(&self, at: Vec2, reach: f64) -> bool {
        self.wilds.iter().any(|worm| worm.is_hit(at, reach))
    }

    /// Ударить первого, кого заденет. `false` — такого нет.
    pub(super) fn strike_wild(&mut self, at: Vec2, reach: f64, damage: f64) -> bool {
        self.strike_wilds(damage, |worm| worm.is_hit(at, reach), 1)
    }

    /// Импульс достаёт всех червей вокруг котика.
    pub(super) fn shock_wilds(&mut self, reach: f64, damage: f64) {
        let at = self.hero.position;
        let near = |worm: &Wild| worm.position.distance_to(at) < reach;
        self.strike_wilds(damage, near, usize::MAX);
    }

    fn strike_wilds(&mut self, damage: f64, hit: impl Fn(&Wild) -> bool, most: usize) -> bool {
        let mut wilds = core::mem::take(&mut self.wilds);
        let mut count = 0;
        for worm in wilds.iter_mut().filter(|worm| hit(worm)).take(most) {
            self.hurt_wild(worm, damage);
            count += 1;
        }
        self.wilds = wilds;
        count > 0
    }

    /// Удар котика, чей ход (`GiantWorm.take_damage`).
    fn hurt_wild(&mut self, worm: &mut Wild, damage: f64) {
        if worm.beaten || worm.shield > 0.0 {
            return;
        }
        let (at, from) = (worm.position, self.hero.position);
        worm.hurt = FLASH;
        if worm.doing == Doing::Raids {
            // От ящика его прогонит и один взмах.
            self.hear_from(at, Sound::Hit, -4.0, 0.6);
            self.said
                .push("Дикий червь удирает! Ящик цел. Фонарь у ящика — и он не придёт.".into());
            return worm.sink();
        }
        worm.hp -= damage;
        worm.shield = WORM_HIT_SHIELD;
        worm.hearts = worm.hearts.saturating_sub(1);
        (worm.calm, worm.waits) = (0.0, 0.0);
        worm.flee = (at - from).normalized();
        if worm.flee == Vec2::default() {
            worm.flee = worm.back();
        }
        worm.dir = worm.flee;
        if worm.hp > 0.0 {
            worm.blows += 1;
            if worm.doing == Doing::Bites {
                return; // замах не сбить
            }
            if worm.blows % WORM_SNAP_HITS == 0 {
                return worm.wind_up(self);
            }
            (worm.doing, worm.pause) = (Doing::Recoils, WORM_RECOIL);
            return;
        }
        worm.sink();
        self.hear_from(at, Sound::Power, -4.0, 0.3);
        self.drop_ore_ball(worm);
        self.den.rest_day = self.clock.day;
        let name = Breed::of(self.land.biome).name;
        let words = format!("{name} уполз в глубину и оставил рудный клубок!");
        self.said.push(words);
        self.purse.earn(WORM_FISH, Cause::Worm);
        let who = self.seated();
        self.introduce_worm(who);
    }

    /// Рудный клубок: уголь, медь, железо и иногда кристалл.
    fn drop_ore_ball(&mut self, worm: &mut Wild) {
        let ores = [
            (Item::COAL, 4),
            (Item::COPPER_ORE, 4),
            (Item::IRON_ORE, 3),
            (Item::CRYSTAL, 2),
        ];
        let count = if worm.rng.randf() < 0.5 { 4 } else { 3 };
        for (k, (item, count)) in ores.into_iter().take(count).enumerate() {
            let at = worm.position.offset(k as f64 * 6.0 - 8.0, -4.0);
            self.drops.toss(Stack::new(item, count), at);
        }
    }

    // ------------------------------------------------------------------ ГЛУБИНА

    /// Дикие черви в мире: кто приползёт к котику в глубине и какие набеги будут этой ночью
    /// (`Game._tick_worm` и `WormRaids.tick`).
    pub(super) fn tend_wilds(&mut self) {
        if self.rules().worms {
            self.watch_depths();
            self.run_worm_raids();
        }
    }

    fn watch_depths(&mut self) {
        self.den.watch -= STEP;
        if self.den.watch > 0.0 {
            return;
        }
        self.den.watch = WATCH;
        let deep = self.deep_cat();
        if let Some(i) = self.wilds.iter().position(|worm| !worm.is_raider) {
            let at = self.wilds[i].position;
            if deep.is_some_and(|who| self.cat(who).position.distance_to(at) <= LOST) {
                self.den.alone = 0.0;
                return;
            }
            self.den.alone += WATCH;
            if self.den.alone > ALONE {
                self.wilds.remove(i);
                let met = self.den.met.take().and_then(|uid| self.seat_of(uid));
                if let Some(who) = met {
                    self.introduce_worm(who);
                }
            }
            return;
        }
        self.den.alone = 0.0;
        if let Some(who) = deep.filter(|_| self.clock.day > self.den.rest_day) {
            self.send_wild(who, None);
        }
    }

    /// Первые дни мира: ночи ещё тихие, и червь только пробует котика на зуб. В Godot новичок знакомился с ним на пятой
    /// минуте — и тут же погибал.
    fn has_shy_worm(&self) -> bool {
        !self.bell_only && self.clock.day <= QUIET_NIGHTS.into()
    }

    /// Спит ли червь: до рассвета он не вернётся.
    pub(super) fn worm_rests(&self) -> bool {
        self.clock.day <= self.den.rest_day
    }

    /// Первый котик, который спустился глубже, чем живут черви.
    fn deep_cat(&self) -> Option<usize> {
        let is_deep = |hero: &Hero| {
            let (x, y) = cell_of(hero.position);
            let ground = usize::try_from(x)
                .ok()
                .and_then(|x| self.land.surface.get(x));
            !hero.is_dead() && ground.is_some_and(|&ground| y - i32::from(ground) > WORM_DEPTH)
        };
        self.cats().position(is_deep)
    }

    /// Червь появляется недалеко от котика, лучше всего там, откуда доползёт до него в темноте
    /// (`Game.spawn_worm_near`). `false` — негде.
    pub fn send_wild(&mut self, who: usize, seed: Option<i64>) -> bool {
        self.den.tries += 1;
        let own = (self.land.seed ^ SALT)
            .wrapping_add(self.clock.day.wrapping_mul(613))
            .wrapping_add(self.den.tries.wrapping_mul(7919));
        let mut rng = Rng::new(seed.unwrap_or(own));
        let hero = self.cat(who).position;
        let from = cell_of(hero);
        let places = self.worm_places(Cell {
            x: from.0,
            y: from.1,
        });
        if places.is_empty() {
            return false;
        }
        let Cell { x, y } = places[rng.word() as usize % places.len()];
        let number = self.squad.enroll();
        let mut worm = Wild::new(number, center((x, y)), RIGHT, rng.word());
        let near = |other: usize| self.cat(other).position.distance_to(hero) < WORM_PARTY_RADIUS;
        let others = (0..self.players()).filter(|&other| other != who);
        let party = others.filter(|&other| !self.cat(other).is_dead() && near(other));
        worm.hp = WORM_HP * (1.0 + WORM_PARTY_HP * party.count() as f64);
        self.wilds.push(worm);
        let tip = Breed::of(self.land.biome).tip;
        let side = if x > from.0 {
            "справа"
        } else {
            "слева"
        };
        self.tell_cat(who, format!("{tip} Шуршит {side}."));
        self.den.met = Some(self.uid_of(who));
        true
    }

    /// Боится ли червь света в этой клетке. Огненному свет его лавы не страшен
    /// (`GiantWorm.scary_light`).
    fn scares_worm(&self, cell: (i32, i32)) -> bool {
        self.worm_light(cell) > WORM_LIGHT_FEAR
    }

    fn worm_light(&self, (x, y): (i32, i32)) -> f64 {
        let light = self.lights.at(x, y);
        if Breed::of(self.land.biome).swims {
            light - self.lights.from_tile(x, y, crate::catalog::Tile::LAVA.0)
        } else {
            light
        }
    }

    /// Что мир помнит о диких червях, в числах: по ним его сверяют с игрой.
    pub fn den_numbers(&self) -> Vec<f64> {
        let den = &self.den;
        let mut numbers = alloc::vec![
            den.watch,
            den.alone,
            den.rest_day as f64,
            u8::from(den.met.is_some()).into(),
            den.tries as f64,
            den.night as f64,
            den.raids.len() as f64,
        ];
        numbers.extend(den.raids.iter().flat_map(Raid::numbers));
        numbers
    }

    /// Насколько близко червь, от которого пора спасаться. Кто стоит в свету или держит лакомство, тому он
    /// не опасен, пока не замахнулся (`HUD._worm_threat`).
    pub fn worm_threat(&self) -> Option<f64> {
        if self.hero.is_dead() {
            return None;
        }
        let at = self.hero.position;
        let is_safe = self.holds_bait() || self.scares_worm(cell_of(at));
        let worms = self.wilds.iter().filter(|worm| worm.is_hunting());
        let worms = worms.filter(|worm| worm.doing == Doing::Bites || !is_safe);
        let gaps = worms.map(|worm| worm.position.distance_to(at));
        gaps.min_by(f64::total_cmp)
    }
}
