//! Большой Мур (scripts/entities/giant_cat.gd) — кот-великан, вдвое больше котика. Живёт на лугу в стороне
//! от Мурграда: гуляет у дома и спит. Погладят — мурлычет и лечит. Обидели — медленно идёт за обидчиком и
//! бьёт лапой, пока не остынет или пока его не угостят фруктом. Стену на пути он [ломает](wall), а с
//! мячиком [играет в пас](play). Тени от него бегут.
//!
//! В файл мира он не идёт: где у него дом, мир решает заново.

mod play;
mod wall;

use super::{
    clock::STEP,
    mob::{sign, Body},
    ninja::touches,
    touch::BOX,
    GameWorld,
};
use crate::{
    body::{cell_of, center},
    canvas::Rect,
    catalog::{balance::*, Item, Tile},
    daily::Goal,
    giant::Figure,
    hero::Hurt,
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
    terrain::WIDTH,
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use play::Play;
use wall::Wall;

pub(super) const SIZE: Vec2 = Vec2 { x: 22.0, y: 42.0 };
/// С какой силой он прыгает на ступеньку.
const JUMP: f64 = 280.0;
/// Лапа достаёт не выше и не ниже стольких пикселей.
const PAW_TALL: f64 = 44.0;
/// Обидчик дальше `GIANT_GIVE_UP_PX` столько секунд — Мур о нём забывает.
const FORGETS: f64 = 8.0;
/// Как часто он оглядывается на тени и сколько секунд светлый после удара.
const SCARE_LOOK: f64 = 0.3;
const FLASH: f64 = 0.25;
/// Сколько секунд над ним «ШШШ!» и сердечки.
const HISS: f64 = 1.6;
const HEARTS: f64 = 1.2;
/// Ближе стольких пикселей ему говорят, что Мур отгоняет тени, и не чаще, чем раз в столько секунд.
const TELL_NEAR: f64 = 240.0;
const TELL_GAP: f64 = 240.0;
/// Клавиша E достаёт до него отсюда.
pub(super) const REACH: f64 = 44.0;
/// Рамка «на Муре» от его середины: рамка жителя и всё его тело, ноги ниже неё.
pub(super) const FRAME: Rect = Rect { h: 65.0, ..BOX };
/// Взмах достаёт его не дальше стольких пикселей от тела.
const SLASH: f64 = 8.0;
/// Обиженный простит за любой из этих фруктов.
const FOODS: [Item; 4] = [Item::CHERRY, Item::APPLE, Item::COCONUT, Item::MUSHROOM];
/// Дом ищет не ближе и не дальше стольких клеток от Мурграда и не ближе стольких от старта.
const FAR: (i32, i32) = (75, 135);
const START: i32 = 30;

const FED: &str = "Ням-ням! Большой Мур простил тебя. Мур-р-р!";
const SULKS: &str =
    "Большой Мур сердится! Угости его: возьми в руку вишню, яблоко или кокос и нажми E.";
const OFFENDED: &str = "ШШШ! Большой Мур обиделся! Убегай — или угости его фруктом (E с вишней, \
                        яблоком, кокосом).";
const SCARES: &str = "Большой Мур шипит на тени: рядом с ним они не подойдут.";

/// Чем он занят.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Temper {
    Wanders,
    Naps,
    /// Обиделся и идёт за обидчиком.
    Angry,
    GoesHome,
}

#[derive(Clone, Debug, State)]
pub struct Giant {
    pub body: Body,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub temper: Temper,
    home: Vec2,
    /// Куда гуляет и сколько ещё постоит.
    goal: f64,
    idle: f64,
    breath: f64,
    hurt: f64,
    hearts: f64,
    hiss: f64,
    /// Сколько секунд он ещё сердится, на кого и давно ли тот далеко.
    anger: f64,
    offender: Option<i64>,
    far: f64,
    /// Замах лапой и отдых после удара.
    paw: f64,
    paw_rest: f64,
    /// До следующего взгляда на тени и до следующего «ШШШ!».
    look: f64,
    scare: f64,
    wall: Wall,
    play: Play,
    /// Кого он лечил и когда, по часам мира.
    petted: Vec<(i64, f64)>,
    rng: Rng,
}

impl Giant {
    fn new(home: Vec2, seed: i64) -> Self {
        Self {
            body: Body::at(home),
            facing: 1,
            temper: Temper::Wanders,
            home,
            goal: home.x(),
            idle: 0.0,
            breath: 0.0,
            hurt: 0.0,
            hearts: 0.0,
            hiss: 0.0,
            anger: 0.0,
            offender: None,
            far: 0.0,
            paw: 0.0,
            paw_rest: 0.0,
            look: 0.0,
            scare: 0.0,
            wall: Wall::new(),
            play: Play::new(),
            petted: Vec::new(),
            rng: Rng::new(seed),
        }
    }

    pub fn is_angry(&self) -> bool {
        self.temper == Temper::Angry
    }

    /// Пора ли бить его пальцем: сердит и уже отшипел.
    pub(super) fn is_foe(&self) -> bool {
        self.is_angry() && self.hiss <= 0.0
    }

    /// Что у него видно в этом кадре.
    pub fn figure(&self) -> Figure<'_> {
        Figure {
            at: self.body.position,
            facing: self.facing,
            stride: self.body.stride,
            breath: self.breath,
            speed: self.body.velocity.x(),
            naps: self.temper == Temper::Naps,
            is_angry: self.is_angry(),
            aims: self.paw > 0.0 || self.wall.windup > 0.0 || self.play.windup > 0.0,
            hurt: self.hurt > 0.0,
            hisses: self.hiss > 0.0,
            bangs: self.wall.bang > 0.0,
            hearts: (self.hearts > 0.0).then_some(HEARTS - self.hearts),
            cracks: &self.wall.cracks,
        }
    }

    /// Мур в числах: по ним его сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 22] {
        let temper = match self.temper {
            Temper::Wanders => 0.0,
            Temper::Naps => 1.0,
            Temper::Angry => 2.0,
            Temper::GoesHome => 3.0,
        };
        let Body {
            position,
            velocity,
            on_ground,
            stride,
        } = self.body;
        [
            temper,
            position.x(),
            position.y(),
            velocity.x(),
            velocity.y(),
            self.facing.into(),
            u8::from(on_ground).into(),
            stride,
            self.breath,
            self.hurt,
            self.hearts,
            self.hiss,
            self.anger,
            self.goal,
            self.idle,
            self.paw,
            self.paw_rest,
            self.wall.windup,
            self.wall.bang,
            self.play.windup,
            self.play.bored,
            self.play.run.into(),
        ]
    }

    /// Состояние случая Мура.
    pub fn rolls(&self) -> i64 {
        self.rng.state()
    }

    fn hear(&self, world: &mut GameWorld, sound: Sound, volume: f64, pitch: f64) {
        world.hear_from(self.body.position, sound, volume, pitch);
    }

    fn walk(&mut self, world: &GameWorld, way: f64) {
        self.body.walk(world, SIZE, way, JUMP, None);
    }

    fn step(&mut self, world: &mut GameWorld) {
        self.breath += STEP;
        for timer in [
            &mut self.hurt,
            &mut self.hearts,
            &mut self.hiss,
            &mut self.paw_rest,
            &mut self.wall.bang,
            &mut self.scare,
            &mut self.play.rest,
            &mut self.play.bored,
        ] {
            *timer = (*timer - STEP).max(0.0);
        }
        if self.temper != Temper::Wanders {
            self.play.stop();
        }
        self.look -= STEP;
        if self.look <= 0.0 {
            self.look = SCARE_LOOK;
            self.scare_shades(world);
        }
        if self.wall.windup > 0.0 {
            self.wall.windup -= STEP;
            if self.wall.windup <= 0.0 {
                self.smash(world);
            }
            return self.walk(world, 0.0);
        }
        let is_night = world.clock.is_night();
        let way = match self.temper {
            Temper::Wanders => {
                let way = self.play_ball(world).unwrap_or_else(|| self.wander());
                if is_night && self.rng.chance(STEP * 0.2) {
                    self.temper = Temper::Naps;
                }
                way
            }
            Temper::Naps => {
                if !is_night && self.rng.chance(STEP * 0.1) {
                    self.temper = Temper::Wanders;
                }
                0.0
            }
            Temper::Angry => self.chase(world),
            Temper::GoesHome => self.go_home(),
        };
        let from = self.body.position.x();
        self.walk(world, way);
        self.meet_wall(world, way, from);
    }

    /// Прогулка у дома: постоит, пройдёт пару шагов и снова постоит, а то и приляжет.
    fn wander(&mut self) -> f64 {
        if self.idle > 0.0 {
            self.idle -= STEP;
            return 0.0;
        }
        let gap = self.goal - self.body.position.x();
        if gap.abs() < 3.0 {
            self.idle = self.rng.between(2.0, 5.0);
            let aside = GIANT_WANDER as f32;
            self.goal = self.home.x() + self.rng.between(-aside, aside);
            if self.rng.chance(0.15) {
                self.temper = Temper::Naps;
            }
            return 0.0;
        }
        self.facing = if gap > 0.0 { 1 } else { -1 };
        sign(gap) * GIANT_WANDER_SPEED
    }

    fn go_home(&mut self) -> f64 {
        let gap = self.home.x() - self.body.position.x();
        if gap.abs() < 12.0 {
            self.temper = Temper::Wanders;
            return 0.0;
        }
        self.facing = if gap > 0.0 { 1 } else { -1 };
        sign(gap) * GIANT_WANDER_SPEED * 1.5
    }

    /// Идёт за обидчиком, а рядом бьёт лапой с замаха.
    fn chase(&mut self, world: &mut GameWorld) -> f64 {
        self.anger -= STEP;
        let offender = self.offender.and_then(|uid| world.seat_of(uid));
        let offender = offender.filter(|&who| !world.cat(who).is_dead() && self.anger > 0.0);
        let Some(who) = offender else {
            self.calm(false);
            return 0.0;
        };
        let to = world.cat(who).position - self.body.position;
        if to.length() > GIANT_GIVE_UP_PX {
            self.far += STEP;
            if self.far > FORGETS {
                self.calm(false);
                return 0.0;
            }
        } else {
            self.far = 0.0;
        }
        self.facing = if to.x >= 0.0 { 1 } else { -1 };
        let is_near = |reach: f64| to.x().abs() < reach && to.y().abs() < PAW_TALL;
        if self.paw > 0.0 {
            self.paw -= STEP;
            if self.paw <= 0.0 {
                self.paw_rest = GIANT_PAW_GAP;
                if is_near(GIANT_PAW_REACH + 10.0) {
                    let push = Vec2::new(f64::from(self.facing) * GIANT_PAW_KNOCK, -140.0);
                    world.as_cat(who, |world| {
                        if world.hero.strike(GIANT_PAW_DMG, push, Hurt::Giant) {
                            world.check_life();
                        }
                    });
                    self.hear(world, Sound::Hit, -4.0, 0.6);
                }
            }
            return 0.0;
        }
        if is_near(GIANT_PAW_REACH) {
            if self.paw_rest <= 0.0 {
                self.paw = GIANT_PAW_WINDUP;
            }
            return 0.0;
        }
        sign(to.x()) * GIANT_CHASE_SPEED
    }

    fn calm(&mut self, is_fed: bool) {
        self.temper = Temper::GoesHome;
        (self.anger, self.far, self.paw) = (0.0, 0.0, 0.0);
        self.offender = None;
        self.wall.told = false;
        if is_fed {
            self.hearts = HEARTS;
        }
    }

    /// Его задел котик на этом месте. Удар ему не вредит, а только продлевает обиду.
    fn provoke(&mut self, world: &mut GameWorld, who: usize) {
        self.hurt = FLASH;
        let is_first = !self.is_angry();
        let anger = if is_first {
            GIANT_ANGER
        } else {
            self.anger + 10.0
        };
        self.anger = anger.min(GIANT_ANGER_MAX);
        self.offender = Some(world.uid_of(who));
        self.temper = Temper::Angry;
        self.far = 0.0;
        if is_first {
            self.hiss = HISS;
            self.hear(world, Sound::CatMeow, 0.0, 0.55);
            world.as_cat(who, |world| world.said.push(OFFENDED.into()));
        }
    }

    /// Тени рядом бегут от него, как от сирены, а спящий от их шороха просыпается. Налёт и осада идут своим
    /// курсом.
    fn scare_shades(&mut self, world: &mut GameWorld) {
        let at = self.body.position;
        let mut pack = core::mem::take(&mut world.phantoms);
        let mut is_scary = false;
        for shade in &mut pack {
            let is_near = shade.position.distance_to(at) <= GIANT_SCARE_R;
            if shade.alive && !shade.is_raider() && is_near {
                shade.drop_fish(world);
                shade.scare(GIANT_SCARE_TIME, at);
                is_scary = true;
            }
        }
        world.phantoms = pack;
        if !is_scary || self.scare > 0.0 {
            return;
        }
        self.scare = GIANT_SCARE_CD;
        self.hiss = HISS;
        if self.temper == Temper::Naps {
            self.temper = Temper::Wanders;
            (self.idle, self.goal) = (3.0, at.x());
        }
        self.hear(world, Sound::CatMeow, -2.0, 0.5);
        if let Some(who) = world.cat_within(at, TELL_NEAR) {
            world.as_cat(who, |world| {
                let now = world.clock.seconds;
                if !(0.0..TELL_GAP).contains(&(now - world.lessons.scared)) {
                    world.lessons.scared = now;
                    world.said.push(SCARES.into());
                }
            });
        }
    }

    /// Котик, чей ход, погладил его или угостил. Ответ — что об этом сказать.
    fn pet(&mut self, world: &mut GameWorld) -> String {
        if self.is_angry() {
            if !world.holds_treat() {
                return SULKS.into();
            }
            world.bag.remove(world.bag.selected_stack().item, 1);
            self.calm(true);
            self.hear(world, Sound::CatMeow, -4.0, 0.7);
            return FED.into();
        }
        self.hearts = HEARTS;
        self.hear(world, Sound::CatMeow, -8.0, 0.6);
        if !world.bell_only {
            // Мурлычет он и вслух: на телефоне это чувствуют ладони.
            self.hear(world, Sound::KnockPurr, -5.0, 0.6);
        }
        world.note_task(Goal::Mur);
        let (uid, now) = (world.uid, world.clock.seconds);
        let last = self.petted.iter().position(|(cat, _)| *cat == uid);
        if last.is_some_and(|i| now - self.petted[i].1 < GIANT_PET_CD) {
            return "Мур-р… Большой Мур уже доволен. Приходи попозже!".into();
        }
        match last {
            Some(i) => self.petted[i].1 = now,
            None => self.petted.push((uid, now)),
        }
        let hero = &mut world.hero;
        hero.hp = (hero.hp + GIANT_PET_HEAL).min(world.traits.max_hp);
        let purrs = if self.temper == Temper::Naps {
            "Мур-р-р… Большой Мур мурлычет во сне."
        } else {
            "Мур-р-р! Большой Мур доволен."
        };
        format!("{purrs} +{GIANT_PET_HEAL} здоровья")
    }
}

impl GameWorld {
    /// Мур появляется у себя дома, когда мир ожил. Нет в этом мире места для дома — нет и Мура.
    pub(super) fn call_giant(&mut self) {
        if !core::mem::replace(&mut self.is_giant_called, true) {
            let home = self.giant_home().filter(|_| self.rules().giant);
            self.giant = home.map(|home| Giant::new(home, self.land.seed));
            if self.giant.is_some() {
                self.squad.enroll();
            }
        }
    }

    pub(super) fn move_giant(&mut self) {
        if let Some(mut giant) = self.giant.take() {
            giant.step(self);
            self.giant = Some(giant);
        }
    }

    /// Ровный луг с травой в стороне от Мурграда и от старта, где над землёй есть место под великана, и не
    /// на дне моря (`Game.giant_home`).
    pub(super) fn giant_home(&self) -> Option<Vec2> {
        let (start, _) = cell_of(self.spawn);
        let village = self.land.village.as_ref();
        let middle = village.map_or(start, |village| village.cell.x);
        let ground = |x: i32| i32::from(self.land.surface[x as usize]);
        let space = self.space();
        let is_open =
            |x: i32, y: i32| !space.def(x, y).solid && Tile(self.cells.tile(x, y)) != Tile::WATER;
        let fits = |&x: &i32| {
            let flat = |c: i32| (ground(c) - ground(x)).abs() <= 1;
            let roomy = |c: i32| (1..4).all(|up| is_open(c, ground(c) - up));
            (12..=WIDTH as i32 - 12).contains(&x)
                && (x - start).abs() >= START
                && Tile(self.cells.tile(x, ground(x))) == Tile::GRASS
                && (x - 3..=x + 3).all(|c| flat(c) && roomy(c))
        };
        let mut lots = (FAR.0..FAR.1).flat_map(|k| [middle + k, middle - k]);
        let x = lots.find(fits)?;
        let place = Vec2::new(f64::from(x * 16) + 8.0, f64::from(ground(x) * 16) - 21.5);
        Some(place)
    }

    /// До него дотянется клавиша E.
    pub(super) fn giant_at_hand(&self) -> Option<&Giant> {
        let at = self.hero.position;
        let giant = self.giant.as_ref()?;
        (giant.body.position.distance_to(at) < REACH).then_some(giant)
    }

    /// Показали ли на него: клетка под курсором задевает его рамку. А сердитого с фруктом в лапе и искать
    /// курсором не нужно.
    pub(super) fn wants_giant(&self, giant: &Giant, Cell { x, y }: Cell) -> bool {
        let spot = center((x, y)) - giant.body.position;
        FRAME.grow(8.0).contains(spot.x, spot.y) || giant.is_angry() && self.holds_treat()
    }

    /// В лапе фрукт, за который Мур простит обиду.
    pub fn holds_treat(&self) -> bool {
        FOODS.contains(&self.bag.selected_stack().item)
    }

    pub(super) fn pet_giant(&mut self) {
        if let Some(mut giant) = self.giant.take() {
            let words = giant.pet(self);
            self.said.push(words);
            self.giant = Some(giant);
        }
    }

    /// Придётся ли взмах в эту точку по Муру. Спокойного он не заденет, когда котик метит в мячик или в
    /// дерево и когда это нажатие уже копает.
    pub(super) fn is_giant_aimed(&self, at: Vec2) -> bool {
        let is_busy =
            || self.paws.works || self.ball_at_hand(at).is_some() || self.chop_target(at).is_some();
        self.giant.as_ref().is_some_and(|giant| {
            let body = (giant.body.position, SIZE);
            touches(body, SLASH, at) && (giant.is_angry() || !is_busy())
        })
    }

    pub(super) fn is_giant_near(&self, at: Vec2, radius: f64) -> bool {
        let mut giant = self.giant.iter();
        giant.any(|giant| giant.body.position.distance_to(at) < radius)
    }

    /// Где стоит Мур, если он сердит.
    pub(super) fn angry_giant(&self) -> Option<Vec2> {
        let giant = self.giant.as_ref().filter(|giant| giant.is_angry())?;
        Some(giant.body.position)
    }

    /// Котик, чей ход, задел Мура лапой или импульсом.
    pub(super) fn provoke_giant(&mut self) {
        if let Some(mut giant) = self.giant.take() {
            giant.provoke(self, self.seated());
            self.giant = Some(giant);
        }
    }
}
