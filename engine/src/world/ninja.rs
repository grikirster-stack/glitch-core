//! Котики-ниндзя (scripts/entities/cat_mob.gd и ninja_cat.gd). Ночью приходит заколдованный отряд
//! (`Game._tick_mobs`): держится от героя поодаль, бросает звёздочки и уходит дымом. Два удара или
//! одна отбитая звёздочка — и котик расколдован.
//!
//! Есть свободное рабочее место — расколдованный остаётся работать (docs/workers.md). Котолёт и игра
//! по сети придут со своими системами.

mod spot;

use super::{
    clock::STEP,
    mates::pick,
    mob::{sign, Body, Grip},
    Cause, GameWorld, Omen, Star,
};
use crate::{
    body::center,
    catalog::{balance::*, Item},
    hero::{ledges, Ground, Hero, SIZE},
    math::{sin, Vec2},
    ninja::{Clan, Figure, Spell},
    rng::Rng,
    state::State,
    worldgen::Cell,
};
use alloc::{borrow::ToOwned, format};
use spot::Others;

/// Дальше стольких пикселей ниндзя о герое не знает, а ближе уходит от него дымом.
const NOTICE: f64 = 1100.0;
const CLOSE: f64 = 48.0;
/// Лапка, из которой летит звёздочка: сдвиг от середины тела.
const HAND: (f64, f64) = (7.0, -5.0);
/// Синус и косинус угла между звёздочками веера, 0,18.
const FAN: (f32, f32) = (0.179_029_58, 0.983_843_7);
/// С этой смены ниндзя бросает по три звёздочки, а отряд больше на одного.
const SKILLED: i64 = 5;
/// Как часто ниндзя оглядывается на тени и смотрит, видно ли героя, секунды.
const SHADE_LOOK: f64 = 0.25;
const GLANCE: f64 = 0.25;
/// Шагнул туда, откуда видно героя, — бросит не раньше чем через столько секунд.
const SIGHT_PAUSE: f64 = 0.6;
/// Герой выше или ниже на столько — клан Крыш лезет за ним или спрыгивает. Уступ над головой
/// ищет не дальше `ROOF_REACH` и прыгает на него в среднем `ROOF_HOPS` раз в секунду.
const ROOF_NEAR: f64 = 30.0;
const ROOF_REACH: f64 = 62.0;
const ROOF_HOPS: f64 = 3.0;
/// Сколько секунд ниндзя светлый после удара и сколько убегает расколдованным, с какой скоростью.
const FLASH: f64 = 0.25;
const RUN_AWAY: f64 = 1.6;
const FLEE: f64 = 110.0;
/// Ближе стольких пикселей к своему месту нанятый стоит.
const AT_WORK: f64 = 6.0;
/// «Чары треснули» говорим не чаще, секунды.
const TELL_GAP: f64 = 20.0;
/// «NINJ»: сид отряда не совпадает с сидом мира.
const SALT: i64 = 0x4E49_4E4A;

/// Чем ниндзя занят.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Act {
    /// Держится поодаль и пританцовывает.
    Runs,
    /// Замахнулся: на лапке блестит звёздочка.
    Aims,
    /// Расколдован и убегает, а нанятый идёт к своему месту.
    Freed,
}

#[derive(Debug, State)]
pub struct Ninja {
    pub act: Act,
    pub position: Vec2,
    pub velocity: Vec2,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub on_ground: bool,
    pub hp: f64,
    /// Столько секунд ещё светлый после удара.
    hurt: f64,
    /// Часы рисунка и фаза шага.
    breath: f64,
    stride: f64,
    /// Сколько секунд замахивается или убегает.
    time: f64,
    /// По номеру звёздочка находит того, кто её бросил, и у каждого по нему свой танец.
    pub(super) number: u32,
    /// Через сколько секунд бросит звёздочку, шагнёт дымом и оглянется на тени.
    throw: f64,
    smoke: f64,
    shy: f64,
    /// Видно ли героя и когда посмотреть снова.
    seen: bool,
    glance: f64,
    /// Сколько секунд героя не видно, а ниндзя топчется на месте. Где он был в прошлый раз.
    blind: f64,
    last_x: f64,
    /// Нашёл место, откуда видно, и стоит на нём.
    perch: bool,
    /// Клан Крыш: знает уступы домов.
    roofs: bool,
    grip: Grip,
    rng: Rng,
    gone: bool,
    /// Нанялся: номер имени и столбец места, пиксели.
    hired: Option<(u8, f64)>,
    /// Для местного рисунка по пути на работу. В сетевом снимке его нет.
    #[state(skip)]
    pub hire_owner: Option<i64>,
}

/// Память об отрядах.
#[derive(Clone, Copy, Debug, State)]
pub(super) struct Squad {
    /// Ночь какой смены уже разыграна и в какую отряд приходил в последний раз.
    night: i64,
    came: i64,
    /// Номер следующего моба.
    next: u32,
}

impl Default for Squad {
    fn default() -> Self {
        Self {
            night: -1,
            came: -1,
            next: 1,
        }
    }
}

impl Squad {
    /// Номер нового моба. У ниндзя, диких червей, Большого Мура и котёнка нумерация одна, а от номера у ниндзя
    /// свой танец.
    pub fn enroll(&mut self) -> u32 {
        let number = self.next;
        self.next = number % 0xFFFF + 1;
        number
    }

    /// Котик улетел в другой край: отряды туда ещё не приходили, а номера у игры одни на все края.
    pub fn move_on(&self) -> Self {
        Self {
            next: self.next,
            ..Self::default()
        }
    }
}

/// Задевает ли точка тело такого размера с серединой в `at`, раздавшееся во все стороны на столько
/// пикселей.
pub(super) fn touches((at, size): (Vec2, Vec2), margin: f64, Vec2 { x, y }: Vec2) -> bool {
    let corner = at.offset(-size.x() * 0.5, -size.y() * 0.5);
    let Vec2 { x: left, y: top } = corner.offset(-margin, -margin);
    let wider = margin as f32 * 2.0;
    (left..left + (size.x + wider)).contains(&x) && (top..top + (size.y + wider)).contains(&y)
}

impl Ninja {
    fn new(number: u32, seed: u32, roofs: bool) -> Self {
        let mut rng = Rng::new(seed.into());
        Self {
            act: Act::Runs,
            position: Vec2::default(),
            velocity: Vec2::default(),
            facing: 1,
            on_ground: false,
            hp: NINJA_HP,
            hurt: 0.0,
            breath: 0.0,
            stride: 0.0,
            time: 0.0,
            number,
            throw: rng.between(1.0, 2.2),
            smoke: 1.0,
            shy: 0.0,
            seen: false,
            glance: 0.0,
            blind: 0.0,
            last_x: f64::NEG_INFINITY,
            perch: false,
            roofs,
            grip: Grip::new(),
            rng,
            gone: false,
            hired: None,
            hire_owner: None,
        }
    }

    /// Ещё заколдован.
    pub fn is_spelled(&self) -> bool {
        self.act != Act::Freed
    }

    /// Что у него видно в этом кадре.
    pub fn figure(&self) -> Figure {
        // После первого удара одна из двух искорок гаснет.
        let sparks = if self.hp < NINJA_HP { 1 } else { 2 };
        Figure {
            facing: self.facing,
            stride: self.stride,
            breath: self.breath,
            speed: self.velocity.x(),
            on_ground: self.on_ground,
            aims: self.act == Act::Aims,
            hurt: self.hurt > 0.0,
            spell: if self.is_spelled() {
                Spell::Holds(sparks)
            } else {
                Spell::Broken(self.time)
            },
            hired: self.hired.map(|(name, _)| name),
        }
    }

    /// Ниндзя в числах: по ним его сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 18] {
        [
            f64::from(self.act as u8),
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.facing.into(),
            u8::from(self.on_ground).into(),
            self.hp,
            self.hurt,
            self.breath,
            self.stride,
            self.time,
            self.throw,
            self.smoke,
            u8::from(self.seen).into(),
            self.blind,
            u8::from(self.perch).into(),
            u8::from(self.grip.ledge.is_some()).into(),
        ]
    }

    /// Состояние случая этого ниндзя.
    pub fn rolls(&self) -> i64 {
        self.rng.state()
    }

    fn step(&mut self, world: &mut GameWorld, others: Others) {
        self.breath += STEP;
        self.hurt = (self.hurt - STEP).max(0.0);
        self.smoke -= STEP;
        self.throw -= STEP;
        if self.act == Act::Freed {
            self.time += STEP;
            let way = match self.hired {
                // К месту он не добегает: там его уже рисует постройка.
                Some((_, goal)) => {
                    let gap = goal - self.position.x();
                    self.facing = if gap >= 0.0 { 1 } else { -1 };
                    if gap.abs() > AT_WORK {
                        f64::from(self.facing) * FLEE
                    } else {
                        0.0
                    }
                }
                None => f64::from(self.facing) * -FLEE,
            };
            self.walk(world, way);
            if self.time > RUN_AWAY {
                self.vanish(world);
            }
            return;
        }
        if !world.clock.is_night() {
            // Рассвет: отряд уходит.
            return self.vanish(world);
        }
        self.shun_shades(world);
        let near = world.cat_near(self.position, Hero::is_noticed);
        let is_seen = |&who: &usize| {
            let gap = world.cat(who).position.distance_to(self.position);
            gap < NOTICE
        };
        let way = if let Some(who) = near.filter(is_seen) {
            world.as_cat(who, |world| self.duel(world, world.hero.position, others))
        } else {
            self.grip.up = false;
            0.0
        };
        self.walk(world, way);
    }

    /// Слушает песню у ядра: стоит к ней лицом, и ни звёздочек, ни дыма.
    fn heed(&mut self, world: &GameWorld, song: Vec2) {
        self.breath += STEP;
        self.hurt = (self.hurt - STEP).max(0.0);
        (self.act, self.grip.up) = (Act::Runs, false);
        self.facing = if song.x() >= self.position.x() { 1 } else { -1 };
        self.walk(world, 0.0);
    }

    pub(super) fn vanish(&mut self, world: &mut GameWorld) {
        self.gone = true;
        let at = self.position;
        world.omens.push(Omen::Puff { at });
    }

    /// Тени и ниндзя не дружат: от подошедшей вплотную он уходит дымом.
    fn shun_shades(&mut self, world: &mut GameWorld) {
        self.shy -= STEP;
        if self.shy > 0.0 {
            return;
        }
        self.shy = SHADE_LOOK;
        if self.smoke > 0.0 || self.act != Act::Runs {
            return;
        }
        let shades = world.phantoms.iter().filter(|shade| shade.alive);
        let mut near = shades
            .map(|shade| shade.position)
            .filter(|shade| shade.distance_to(self.position) < NINJA_SHADE_SHY);
        if let Some(shade) = near.next() {
            self.smoke_away(world, shade);
        }
    }

    /// Что делать, когда герой рядом. Ход у этого котика. Отвечает, с какой скоростью идти.
    fn duel(&mut self, world: &mut GameWorld, hero: Vec2, others: Others) -> f64 {
        let to = hero - self.position;
        self.facing = if to.x >= 0.0 { 1 } else { -1 };
        if self.act == Act::Aims {
            self.time += STEP;
            if self.time >= NINJA_WINDUP {
                self.throw_stars(world, hero);
                self.act = Act::Runs;
                self.throw = NINJA_THROW_GAP + self.rng.between(-0.4, 0.4);
            }
            return 0.0;
        }
        if self.look(world, hero) && self.step_into_sight(world, hero, others) {
            return 0.0;
        }
        let gap = to.x().abs();
        let mut way = if gap < NINJA_KEEP_MIN {
            if gap < CLOSE && self.smoke <= 0.0 {
                self.smoke_away(world, hero);
            }
            -sign(to.x()) * NINJA_SPEED
        } else if self.perch {
            0.0
        } else if gap > NINJA_KEEP_MAX || !self.seen && gap > NINJA_KEEP_MIN + 20.0 {
            sign(to.x()) * NINJA_SPEED
        } else {
            sin(self.breath * 1.7 + f64::from(self.number)) * NINJA_SPEED * 0.35
        };
        let ready = self.throw <= 0.0 && self.on_ground && self.seen;
        if ready && world.star_aim(self.position, hero).is_some() {
            (self.act, self.time) = (Act::Aims, 0.0);
            let at = self.position;
            world.omens.push(Omen::WindUp { at });
        }
        if self.roofs {
            if self.act == Act::Runs {
                way = self.chase_roofs(world, to, way);
            }
        } else if self.on_ground && to.y() < -40.0 && self.rng.chance(STEP * 2.0) {
            // Герой выше — ниндзя подпрыгивает.
            self.jump();
        }
        way
    }

    /// Клан Крыш: герой выше — ниндзя лезет с уступа на уступ, ниже — спрыгивает сквозь свой.
    fn chase_roofs(&mut self, world: &GameWorld, to: Vec2, way: f64) -> f64 {
        if !self.on_ground {
            // В полёте решение не меняется: из-под уступа, на который прыгнул, ниндзя не уходит.
            return if self.grip.up { 0.0 } else { way };
        }
        self.grip.up = to.y() < -ROOF_NEAR;
        if to.y() > ROOF_NEAR && self.grip.ledge.is_some() {
            self.grip.climber.drop_from(self.position, SIZE);
            (self.on_ground, self.grip.ledge) = (false, None);
        }
        if !self.grip.up {
            return way;
        }
        if ledges::is_above(world.ledges(), self.position, ROOF_REACH) {
            if self.rng.chance(STEP * ROOF_HOPS) {
                self.jump();
            }
            0.0
        } else if to.x().abs() > 12.0 {
            sign(to.x()) * NINJA_SPEED
        } else {
            way
        }
    }

    fn jump(&mut self) {
        self.velocity.y = -NINJA_JUMP as f32;
        self.on_ground = false;
    }

    fn walk(&mut self, world: &GameWorld, way: f64) {
        let mut body = Body {
            position: self.position,
            velocity: self.velocity,
            on_ground: self.on_ground,
            stride: self.stride,
        };
        let grip = self.roofs.then_some(&mut self.grip);
        body.walk(world, SIZE, way, NINJA_JUMP, grip);
        (self.position, self.velocity) = (body.position, body.velocity);
        (self.on_ground, self.stride) = (body.on_ground, body.stride);
    }

    /// Бросает звёздочку в героя, а с пятой смены — веер из трёх.
    fn throw_stars(&mut self, world: &mut GameWorld, hero: Vec2) {
        let (forward, up) = HAND;
        let hand = self.position.offset(f64::from(self.facing) * forward, up);
        let aim = world.star_aim(self.position, hero).unwrap_or(hero);
        let Vec2 { x, y } = (aim - hand).normalized();
        let (sin, cos) = FAN;
        let fan = [(-sin, cos), (0.0, 1.0), (sin, cos)];
        let skilled = world.clock.day >= SKILLED;
        for &(sin, cos) in if skilled { &fan[..] } else { &fan[1..2] } {
            let way = Vec2 {
                x: x * cos - y * sin,
                y: x * sin + y * cos,
            };
            let star = Star::of_ninja(self.number, hand, way * SHURIKEN_SPEED);
            world.stars.push(star);
        }
        let at = self.position;
        world.omens.push(Omen::Threw { at });
    }
}

impl GameWorld {
    /// Живой герой ближе стольких пикселей от точки (`CatMob.nearest_hero`). Того, кто сидит в
    /// комнате, с улицы не видно.
    pub(super) fn hero_near(&self, at: Vec2, limit: f64) -> Option<Vec2> {
        let near = self.cat_within(at, limit)?;
        Some(self.cat(near).position)
    }

    /// То же, а в ответ — его место среди игроков.
    pub(super) fn cat_within(&self, at: Vec2, limit: f64) -> Option<usize> {
        let near = self.cat_near(at, Hero::is_outside)?;
        (self.cat(near).position.distance_to(at) < limit).then_some(near)
    }

    pub(super) fn move_ninjas(&mut self) {
        let mut squad = core::mem::take(&mut self.ninjas);
        for i in 0..squad.len() {
            let (before, rest) = squad.split_at_mut(i);
            let (ninja, after) = rest.split_first_mut().expect("ниндзя на месте");
            match self.song_at().filter(|_| ninja.is_spelled()) {
                Some(song) => ninja.heed(self, song),
                None => ninja.step(self, [before, after]),
            }
        }
        squad.retain(|ninja| !ninja.gone);
        self.ninjas = squad;
    }

    /// Число, от которого у этой ночи зависит отряд.
    fn squad_seed(&self, turn: i64) -> i64 {
        let salted = self.land.seed ^ SALT;
        salted.wrapping_add(self.clock.day.wrapping_mul(turn))
    }

    /// Придёт ли отряд в ночь этой смены. Хозяйство ждёт первого работника, а вчера никто не приходил —
    /// придёт точно (`Game.ninjas_tonight`).
    pub(super) fn awaits_ninjas(&self) -> bool {
        let day = self.clock.day;
        let luck = || Rng::new(self.squad_seed(7919)).chance(NINJA_NIGHT_CHANCE);
        let waits = |&who: &usize| self.waits_first(self.uid_of(who));
        let awaited = || self.squad.came != day - 1 && self.awake().iter().any(waits);
        self.rules().ninjas && day >= NINJA_NIGHT_FROM.into() && (luck() || awaited())
    }

    /// Раз за ночь решает, придёт ли отряд.
    pub(super) fn call_ninjas(&mut self) {
        let day = self.clock.day;
        let is_early = !self.clock.is_night() || self.song_at().is_some();
        if !self.rules().ninjas || is_early || self.squad.night == day {
            return;
        }
        self.squad.night = day;
        if self.awaits_ninjas() {
            self.squad.came = day;
            self.send_squad(self.squad_seed(977));
        }
    }

    /// Отряд встаёт на землю за краем экрана, случай у него свой (`Game.spawn_ninja_squad`).
    pub fn send_squad(&mut self, seed: i64) {
        let mut rng = Rng::new(seed);
        // Чьё-то место ждёт первого работника — отряд идёт к нему. Иначе — к тому, кто тут уже свой.
        let mut awake = self.awake();
        let waits = |&who: &usize| self.waits_first(self.uid_of(who));
        let local = |&who: &usize| self.is_local(who);
        let mates = awake.iter().copied().filter(local).count().max(1) as i32 - 1;
        if awake.iter().any(waits) {
            awake.retain(waits);
        } else if awake.iter().any(local) {
            awake.retain(local);
        }
        let hero = self.cat(pick(&mut rng, &awake)).position;
        let (roofs, open) = (Clan::of(self.land.biome).roofs, self.is_outside(hero));
        let mut side = if rng.chance(0.5) { 1.0 } else { -1.0 };
        let more = i32::from(self.clock.day >= SKILLED);
        let before = self.ninjas.len();
        for i in 0..NINJA_SQUAD_MAX.min(NINJA_SQUAD + mates + more) {
            let mut ninja = self.enlist(rng.word(), roofs);
            for _ in 0..2 {
                let far = 300.0 + f64::from(i) * 36.0 + rng.between(0.0, 50.0);
                let spot = self.stand_at(hero.x() + side * far, hero.y(), roofs, open);
                if let Some(spot) = spot {
                    ninja.position = spot;
                    self.omens.push(Omen::Puff { at: spot });
                    self.ninjas.push(ninja);
                    break;
                }
                side = -side;
            }
        }
        if self.ninjas.len() > before {
            self.omens.push(Omen::Ambush);
        }
    }

    fn enlist(&mut self, seed: u32, roofs: bool) -> Ninja {
        Ninja::new(self.squad.enroll(), seed, roofs)
    }

    /// Ниндзя встаёт на землю в столбце `x` возле высоты `y`, если там есть где встать.
    pub(super) fn post_ninja(&mut self, seed: u32, x: f64, y: f64) {
        let roofs = Clan::of(self.land.biome).roofs;
        let mut ninja = self.enlist(seed, roofs);
        if let Some(spot) = self.stand_at(x, y, roofs, true) {
            ninja.position = spot;
            self.ninjas.push(ninja);
        }
    }

    /// Удар по ниндзя из точки `from`. `by_hero` — его нанёс котик, чей ход, хотя бы и отбитой
    /// звёздочкой.
    pub(super) fn hurt_ninja(&mut self, ninja: &mut Ninja, damage: f64, from: Vec2, by_hero: bool) {
        if !ninja.is_spelled() {
            return;
        }
        ninja.hp -= damage;
        ninja.hurt = FLASH;
        let at = ninja.position;
        if ninja.hp > 0.0 {
            let now = self.clock.seconds;
            let tell = by_hero && !(0.0..TELL_GAP).contains(&(now - self.lessons.cracked));
            if tell {
                self.lessons.cracked = now;
            }
            let tell = tell.then_some(self.seated());
            self.omens.push(Omen::Cracked { at, tell });
            if let Some(hero) = self.hero_near(from, 200.0) {
                ninja.smoke_away(self, hero);
            }
            return;
        }
        ninja.act = Act::Freed;
        (ninja.time, ninja.grip.up) = (0.0, false);
        let credit = if by_hero {
            Some(self.seated())
        } else {
            self.cat_within(from, 300.0)
        };
        self.omens.push(Omen::Puff { at });
        self.omens.push(Omen::Freed { at, credit });
        self.crew.freed += 1;
        if let Some(who) = credit {
            ninja.hired = self.as_cat(who, |world| {
                let job = world.thank_hero(at);
                ninja.hire_owner = job.map(|_| world.uid);
                job
            });
            if let Some((_, goal)) = ninja.hired {
                ninja.facing = if goal >= at.x() { 1 } else { -1 };
            }
        }
    }

    /// Котик, которого расколдовал герой, остаётся работать или убегает. Возвращает номер имени и
    /// столбец места.
    fn thank_hero(&mut self, at: Vec2) -> Option<(u8, f64)> {
        let job = self.offer_job(at, true);
        self.purse.earn(NINJA_FISH, Cause::Ninja);
        job
    }

    /// Ниндзя вспомнил своё имя сам, под песню у ядра. Рыбок за него не дают, а работа найдётся: место ищет ближний
    /// котик.
    pub(super) fn remind_name(&mut self, ninja: &mut Ninja) {
        ninja.act = Act::Freed;
        ninja.time = 0.0;
        let at = ninja.position;
        self.omens.push(Omen::Puff { at });
        self.omens.push(Omen::Freed { at, credit: None });
        self.crew.freed += 1;
        let Some(who) = self.cat_within(at, NOTICE) else {
            return;
        };
        ninja.hired = self.as_cat(who, |world| {
            let job = world.offer_job(at, false);
            ninja.hire_owner = job.map(|_| world.uid);
            job
        });
    }

    /// Место для расколдованного котика: номер его имени и столбец. `is_told` — рассказать, и если места нет. После песни
    /// у ядра об этом молчат: там зовут к роще, а рецепты откроет тот, кого котик расколдует лапой.
    fn offer_job(&mut self, at: Vec2, is_told: bool) -> Option<(u8, f64)> {
        let (place, words) = self.hire(at);
        // Первый расколдованный открывает рецепты корзины и тележки.
        let first = is_told && self.bag.seen.insert(Item::WORK_BASKET);
        if place.is_some() {
            let words = format!("Котик-ниндзя вспомнил своё имя! {words}");
            self.said.push(words);
        } else if first {
            let words =
                "Ниндзя: «Мяу, спасибо! Я вспомнил своё имя!» В рецептах появились корзина и \
                         тележка: поставь — и следующий котик останется работать.";
            self.said.push(words.to_owned());
        } else if is_told {
            let words = format!("Ниндзя: «Мяу, спасибо! Я вспомнил своё имя!» {words}");
            self.said.push(words);
        }
        let i = place?;
        let name = self.workplace(i)?.worker?.name;
        let Cell { x, y } = self.buildings[i].cell;
        Some((name, center((x, y)).x()))
    }
}
