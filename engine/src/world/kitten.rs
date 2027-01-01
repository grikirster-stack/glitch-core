//! Котёнок на крыше (scripts/entities/kitten.gd, docs/adr/0027-roof-kitten.md). Малыш жителя Мурграда
//! забрался на крышу своего дома и боится слезть. Котик дошёл до него — малыш прыгает ему на спину, донёс
//! до хозяина — убегает домой. Не успел до ночи — малыш слезет сам. Наград за него нет.
//!
//! Чей малыш полезет и полезет ли, решают номер мира и смена, а где он сядет — [`roof`]. В файл идут счёт
//! спасённых и то, что событие этой смены уже было.

mod roof;

use super::{
    clock::STEP,
    mob::{sign, Body, Grip},
    GameWorld, Omen, Villager, NPCS,
};
use crate::{
    cat::Look,
    catalog::balance::*,
    daily::Goal,
    godot::Variant,
    hero::Hero,
    kitten::{Figure, MEOWS},
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
};
use alloc::{format, string::String, vec::Vec};

pub(super) const SIZE: Vec2 = Vec2 { x: 8.0, y: 9.0 };
/// Где он сидит на котике: за спиной, выглядывает из-за плеча.
const BACK: (f64, f64) = (-11.0, -9.0);
/// Ближе этого он поворачивается к котику.
const NOTICE: f64 = 260.0;
/// Раз в столько секунд смотрит, кто его слышит.
const CALLS: f64 = 0.5;
/// Вслух — каждое третье «мяу» и только тому, кто ближе.
const LOUD: i64 = 3;
const MEOW_NEAR: f64 = 320.0;
/// Оставили у двери — он ждёт на столько пикселей выше неё.
const DROPPED: f64 = -6.0;
/// До хозяина донесли, когда котик не выше и не ниже его места, чем на столько.
const HOME_TALL: f64 = 30.0;
/// Лапы малыша у лап котика, когда он на столько ниже середины его тела.
const FEET: f64 = 6.0;
/// С какой скоростью бежит к двери и с какой силой прыгает на ступеньку.
const RUN: f64 = 70.0;
const JUMP: f64 = 220.0;
/// Хозяин просит о помощи не чаще раза в столько секунд.
const ASKS: f64 = 25.0;
/// «KITT»: случай малышей не совпадает со случаем мира.
const SALT: i64 = 0x4B49_5454;

/// Малыш и его хозяин.
struct Pet {
    /// Номер жителя.
    owner: usize,
    name: &'static str,
    host: &'static str,
    help: &'static str,
    thanks: &'static str,
}

/// У норы разведчика крыши нет, поэтому и малыша у него нет.
const PETS: [Pet; 5] = [
    Pet {
        owner: 0,
        name: "Вареник",
        host: "Бабушка Мурлыка",
        help: "Ох, внучек! Вареник залез на крышу и боится слезть. Сними его, а?",
        thanks: "Вареник дома! Спасибо, внучек, ты настоящий верхолаз.",
    },
    Pet {
        owner: 1,
        name: "Шурупчик",
        host: "Рыжик",
        help: "Клац! Шурупчик опять на крыше — и ни туда ни сюда. Снимешь его?",
        thanks: "Вот он, Шурупчик! Спасибо. Крепкие у тебя лапы!",
    },
    Pet {
        owner: 3,
        name: "Лютик",
        host: "Мятка",
        help: "Мяу! Лютик полез за бабочкой и сидит на крыше. Помоги ему слезть!",
        thanks: "Лютик! Спасибо тебе. Больше за бабочками — ни-ни.",
    },
    Pet {
        owner: 4,
        name: "Пылинка",
        host: "Звёздочка",
        help: "Мур! Пылинка залезла на обсерваторию к звёздам и боится слезть. У стены лестница — снимешь её?",
        thanks: "Пылинка дома! Мур-спасибо: звёзды тобой гордятся.",
    },
    Pet {
        owner: 5,
        name: "Бипик",
        host: "Зелёнчик",
        help: "Бип-мяу! Бипик на крыше капсулы и боится слезть! По лестнице у стены можно подняться.",
        thanks: "Бип-бип! Бипик дома! Спасибо, друг!",
    },
];

impl Pet {
    /// Дом его хозяина. В редком мире его нет.
    fn house(&self, world: &GameWorld) -> Option<usize> {
        let mut lots = world.land.houses.iter();
        lots.position(|lot| lot.house.kind.owner() == Some(self.owner))
    }

    fn calls(&self) -> String {
        let Self { name, host, .. } = self;
        format!("Мяу-мяу! {name} залез на крышу и боится слезть. {host} зовёт на помощь!")
    }

    fn rides(&self) -> String {
        let Self { name, host, .. } = self;
        format!("{name} прыгнул к тебе на спину! Отнеси его домой: {host} ждёт внизу.")
    }
}

/// Что с малышом.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Trouble {
    /// Сидит на крыше и боится слезть.
    Stuck,
    /// Едет на спине у котика с этим номером профиля.
    Rides(i64),
    /// Ждёт там, где его оставили.
    Waits,
    /// Дома: столько секунд бежит к двери.
    Home(f64),
}

#[derive(Clone, Debug, State)]
pub struct Kitten {
    pub body: Body,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub trouble: Trouble,
    /// Место в списке [`PETS`].
    pet: usize,
    grip: Grip,
    breath: f64,
    /// Через сколько секунд снова посмотрит, кто его слышит, и кому из котиков уже сказано.
    call: f64,
    heard: Vec<i64>,
    /// Хозяин уже сказал спасибо.
    is_thanked: bool,
}

impl Kitten {
    fn new(pet: usize, at: Vec2) -> Self {
        Self {
            body: Body::at(at),
            facing: 1,
            trouble: Trouble::Stuck,
            pet,
            grip: Grip::new(),
            breath: 0.0,
            call: 0.0,
            heard: Vec::new(),
            is_thanked: false,
        }
    }

    fn pet(&self) -> &'static Pet {
        &PETS[self.pet]
    }

    pub fn name(&self) -> &'static str {
        self.pet().name
    }

    /// Ждёт помощи и зовёт: сидит на крыше или там, где его оставили.
    fn calls(&self) -> bool {
        matches!(self.trouble, Trouble::Stuck | Trouble::Waits)
    }

    /// Что у него видно в этом кадре.
    pub fn figure(&self) -> Figure {
        Figure {
            at: self.body.position,
            look: Look(NPCS[self.pet().owner].look),
            facing: self.facing,
            breath: self.breath,
            calls: self.calls(),
            rides: matches!(self.trouble, Trouble::Rides(_)),
            home: match self.trouble {
                Trouble::Home(time) => Some(time),
                _ => None,
            },
        }
    }

    /// Котёнок в числах: по ним его сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 11] {
        let (state, time) = match self.trouble {
            Trouble::Stuck => (0.0, 0.0),
            Trouble::Rides(_) => (1.0, 0.0),
            Trouble::Waits => (2.0, 0.0),
            Trouble::Home(time) => (3.0, time),
        };
        let Body {
            position,
            velocity,
            on_ground,
            ..
        } = self.body;
        [
            self.pet().owner as f64,
            state,
            position.x(),
            position.y(),
            velocity.x(),
            velocity.y(),
            self.facing.into(),
            u8::from(on_ground).into(),
            u8::from(self.grip.ledge.is_some()).into(),
            self.breath,
            time,
        ]
    }

    /// Шаг малыша. `false` — его здесь больше нет.
    fn step(&mut self, world: &mut GameWorld) -> bool {
        self.meow(world);
        if self.calls() && world.clock.is_night() {
            // Пришла ночь — слезает сам, без упрёков.
            world.kitten_day = Some(world.clock.day);
            let at = self.body.position;
            world.omens.push(Omen::Puff { at });
            return false;
        }
        match self.trouble {
            Trouble::Stuck => {
                self.look(world);
                self.call_out(world);
                self.hop_on(world);
            }
            Trouble::Waits => {
                self.walk(world, 0.0);
                self.look(world);
                self.hop_on(world);
            }
            Trouble::Rides(uid) => self.ride(world, uid),
            Trouble::Home(time) => return self.run_home(world, time + STEP),
        }
        true
    }

    fn walk(&mut self, world: &GameWorld, way: f64) {
        self.body.walk(world, SIZE, way, JUMP, Some(&mut self.grip));
    }

    /// Новое «мяу». Его слышит каждый сам, когда малыш рядом.
    fn meow(&mut self, world: &mut GameWorld) {
        let turn = |breath: f64| (breath / MEOWS) as i64;
        let is_first = self.breath == 0.0;
        let last = turn(self.breath);
        self.breath += STEP;
        let now = turn(self.breath);
        if !is_first && now == last || !self.calls() || now % LOUD != 0 {
            return;
        }
        let at = self.body.position;
        world.each_cat(|world| {
            if world.hero.position.distance_to(at) <= MEOW_NEAR {
                world.overhear(at, Sound::CatMeow, -15.0, 1.8);
            }
        });
    }

    fn look(&mut self, world: &GameWorld) {
        let at = self.body.position;
        if let Some(hero) = world.hero_near(at, NOTICE) {
            self.facing = if hero.x >= at.x { 1 } else { -1 };
        }
    }

    /// Каждому, кто подошёл и слышит малыша, один раз сказано, кто зовёт на помощь.
    fn call_out(&mut self, world: &mut GameWorld) {
        self.call -= STEP;
        if self.call > 0.0 {
            return;
        }
        self.call = CALLS;
        let at = self.body.position;
        for who in 0..world.players() {
            let (cat, uid) = (world.cat(who), world.uid_of(who));
            let hears = cat.is_outside() && cat.position.distance_to(at) <= KITTEN_HEAR;
            if hears && !self.heard.contains(&uid) {
                self.heard.push(uid);
                let words = self.pet().calls();
                world.as_cat(who, |world| world.recite(words));
            }
        }
    }

    /// Котик дошёл до малыша — тот прыгает ему на спину.
    fn hop_on(&mut self, world: &mut GameWorld) {
        let at = self.body.position;
        let is_here = |cat: &Hero| {
            let gap = cat.position - at;
            let is_level = gap.y().abs() <= KITTEN_PICK + 8.0;
            cat.is_outside() && gap.x().abs() <= KITTEN_PICK && is_level
        };
        let Some(who) = world.cats().position(is_here) else {
            return;
        };
        self.fall_to(Trouble::Rides(world.uid_of(who)));
        world.hear_from(at, Sound::CatMeow, -8.0, 1.7);
        let words = self.pet().rides();
        world.as_cat(who, |world| world.recite(words));
    }

    /// Стоял, а теперь с ним другое: лапы забыли, где были.
    fn fall_to(&mut self, trouble: Trouble) {
        self.trouble = trouble;
        self.body.velocity = Vec2::default();
        self.body.on_ground = false;
        self.grip = Grip::new();
    }

    /// Едет на спине. Котик погиб, вышел из игры или зашёл в домик — малыш остаётся ждать у двери или там,
    /// где был. Донёс до места хозяина — дома.
    fn ride(&mut self, world: &mut GameWorld, uid: i64) {
        let seat = world.seat_of(uid);
        let Some(who) = seat.filter(|&who| world.cat(who).is_outside()) else {
            if let Some(who) = seat {
                self.body.position = world.street_of(who).offset(0.0, DROPPED);
            }
            return self.fall_to(Trouble::Waits);
        };
        let cat = world.cat(who);
        let (behind, up) = BACK;
        let back = Vec2::new(behind * f64::from(cat.facing), up);
        self.facing = cat.facing;
        self.body.position = cat.position + back;
        let host = world.villagers.get(self.pet().owner);
        let is_home = host.is_some_and(|host| {
            let (at, home) = (cat.position, host.home);
            let is_level = (at.y() - home.y()).abs() <= HOME_TALL;
            cat.on_ground && (at.x() - home.x()).abs() <= KITTEN_HOME && is_level
        });
        if is_home {
            // С плеч — на землю, к лапам котика.
            self.body.position = cat.position.offset(0.0, FEET);
            self.fall_to(Trouble::Home(0.0));
            let at = self.body.position;
            world.hear_from(at, Sound::CatMeow, -6.0, 1.9);
            world.as_cat(who, |world| world.save_kitten(self.pet()));
        }
    }

    /// Спасён: бежит к двери своего дома и скрывается за ней.
    fn run_home(&mut self, world: &GameWorld, time: f64) -> bool {
        self.trouble = Trouble::Home(time);
        let x = self.body.position.x();
        let house = self.pet().house(world);
        let door = house.map_or(x, |house| world.land.houses[house].door().x());
        let gap = door - x;
        self.facing = if gap >= 0.0 { 1 } else { -1 };
        let is_far = gap.abs() > 4.0;
        self.walk(world, if is_far { sign(gap) * RUN } else { 0.0 });
        time < KITTEN_BYE
    }
}

impl GameWorld {
    /// Раз в смену решает, чей малыш сегодня на крыше (`Game._tick_kitten`). Днём, со второй смены, а когда его ждёт
    /// задание дня — с первой: в Godot малыша искали весь день, а он был дома.
    pub(super) fn call_kitten(&mut self) {
        let day = self.clock.day;
        if self.kitten.is_some() || self.kitten_day == Some(day) || self.clock.is_night() {
            return;
        }
        let is_early = day < KITTEN_FROM_DAY.into();
        let is_wanted = !self.bell_only && self.awaits(Goal::Kitten);
        if is_early && !is_wanted || self.is_workshop() || self.is_hosted() {
            return;
        }
        self.kitten = self.pick_kitten();
        if self.kitten.is_some() {
            self.squad.enroll();
        } else {
            // Сегодня котята дома, или лезть им некуда.
            self.kitten_day = Some(day);
        }
    }

    /// Малыш этой смены на своём месте. Не залез один — пробует следующий, по кругу. Пока его ждёт задание
    /// дня, кто-нибудь лезет в каждую смену.
    fn pick_kitten(&self) -> Option<Kitten> {
        let turn = self.clock.day.wrapping_mul(6151);
        let mut dice = Rng::new((self.land.seed ^ SALT).wrapping_add(turn));
        if !dice.chance(KITTEN_CHANCE) && !self.awaits(Goal::Kitten) {
            return None;
        }
        let first = dice.int(0, PETS.len() as i32 - 1) as usize;
        let mut pets = (0..PETS.len()).map(|i| (first + i) % PETS.len());
        pets.find_map(|pet| {
            let seat = self.seat_of_pet(pet)?;
            Some(Kitten::new(pet, seat.offset(0.0, -SIZE.y() * 0.5 - 0.01)))
        })
    }

    /// Где на крыше сидел бы этот малыш. `None` — хозяина или дома нет либо залезть туда с земли нельзя.
    fn seat_of_pet(&self, pet: usize) -> Option<Vec2> {
        let house = PETS[pet].house(self)?;
        self.villagers.get(PETS[pet].owner)?;
        self.kitten_seat(house)
    }

    /// Есть ли в этом мире крыша, на которую залез бы хоть чей-то малыш.
    pub(super) fn has_kitten_roof(&self) -> bool {
        (0..PETS.len()).any(|pet| self.seat_of_pet(pet).is_some())
    }

    pub(super) fn move_kitten(&mut self) {
        let kitten = self.kitten.take();
        self.kitten = kitten.and_then(|mut kitten| kitten.step(self).then_some(kitten));
    }

    /// Где хозяин ждёт малыша этой смены.
    pub(super) fn kitten_home(&self) -> Option<Vec2> {
        let owner = self.kitten.as_ref()?.pet().owner;
        Some(self.villagers.get(owner)?.home)
    }

    /// Котик, чей ход, донёс малыша до хозяина. Наград нет, остаются счёт и строка в хронике.
    fn save_kitten(&mut self, Pet { name, .. }: &Pet) {
        self.count("kittens_saved", 1);
        self.kitten_day = Some(self.clock.day);
        self.note_task(Goal::Kitten);
        let nick = self.sower.nick.clone();
        self.note_thing(["kitten", &nick, name], 1);
        let saved = self.kittens_saved();
        self.said
            .push(format!("{name} дома! Котят спасено: {saved}."));
        self.hero.feats.cheered = true;
    }

    /// Сколько котят спасено за игру.
    pub(super) fn kittens_saved(&self) -> i64 {
        let game = self.rest.get("game");
        game.map_or(0, |game| game.int("kittens_saved", 0))
    }

    /// Хозяин просит котика рядом снять малыша, а за спасённого благодарит (`VillageCat._kitten_talk`).
    pub(super) fn mind_kitten(&mut self, npc: usize, villager: &mut Villager, is_near: bool) {
        let kitten = self.kitten.as_mut();
        let Some(kitten) = kitten.filter(|kitten| kitten.pet().owner == npc) else {
            return;
        };
        let pet = kitten.pet();
        match kitten.trouble {
            Trouble::Stuck if is_near => villager.ask(pet.help, ASKS),
            Trouble::Home(_) if !core::mem::replace(&mut kitten.is_thanked, true) => {
                villager.say(pet.thanks.into());
            }
            _ => {}
        }
    }

    /// Строка карточки мира, пока малыш ждёт помощи.
    pub(super) fn kitten_card(&self) -> Option<String> {
        let kitten = self.kitten.as_ref()?;
        let Pet { name, host, .. } = kitten.pet();
        match kitten.trouble {
            Trouble::Home(_) => None,
            Trouble::Stuck => Some(format!("{name} сидит на крыше — {host} просит его снять")),
            _ => Some(format!(
                "{name} хочет домой — {host} ждёт его у своего дома"
            )),
        }
    }

    /// Где котик стоит на улице. Из домика он выйдет к двери.
    fn street_of(&self, who: usize) -> Vec2 {
        let visit = self.visit_of(who);
        let visit = visit.filter(|visit| visit.house().is_some());
        let porch = visit.and_then(|visit| self.porch_of(visit));
        porch.unwrap_or(self.cat(who).position)
    }

    pub(super) fn save_kitten_day(&self, game: &mut Variant) {
        if let Some(day) = self.kitten_day {
            let key = format!("{}:{day}", self.land.seed);
            game.set("kitten_key", Variant::String(key));
        }
    }
}

/// В какую смену этого мира событие уже было. Файл помнит его как «номер мира:смена».
pub(super) fn read_day(game: &Variant, seed: i64) -> Option<i64> {
    let key = game.text("kitten_key", "");
    let day = key.strip_prefix(&format!("{seed}:"))?;
    day.parse().ok()
}
