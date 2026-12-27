//! Ручной червь (docs/worms.md): нора, где он живёт (scripts/machines/worm_burrow.gd), и правила, общие для
//! норы, кормушки и ящика (scripts/world/worm_pets.gd).
//!
//! Перед рейсом червь съедает лакомство из кормушки, уходит под землю и приносит в ящик то, что там просят.
//! Нет еды — он спит, ящик полон — ждёт. С рейсами он растёт и носит больше.

mod feeder;
mod home;
mod trips;
mod words;

pub use feeder::Feeder;

use super::{work::owner_of, GameWorld, Work};
use crate::{
    catalog::{
        balance::{PET_DECOR_MAX, PET_LEVEL_TRIPS, PET_LIMITS, PET_PIE_TRIPS, PET_REST, PET_TRIPS},
        Item,
    },
    godot::Variant,
    skills::Skill,
    state::State,
};
use alloc::string::String;

/// Клички. В файле лежит номер, поэтому новые — только в конец.
pub(super) const NAMES: [&str; 16] = [
    "Буся",
    "Шнурок",
    "Бублик",
    "Пончик",
    "Макарон",
    "Шуршик",
    "Копуша",
    "Крендель",
    "Усик",
    "Ириска",
    "Лапша",
    "Жужа",
    "Тянучка",
    "Кексик",
    "Пружинка",
    "Мармелад",
];
/// Лакомства: плоды всех краёв и шишка. Ими и приручают.
pub(super) const TREATS: [Item; 5] = [
    Item::APPLE,
    Item::CHERRY,
    Item::COCONUT,
    Item::MUSHROOM,
    Item::SEED_SPRUCE,
];
/// Имя хозяина в файле не длиннее.
const NICK: usize = 24;
/// Окрасов у котиков столько.
const COATS: i64 = 16;
/// Рейса дольше в файле не бывает.
const LONGEST: f64 = 600.0;
/// Столько секунд видно сердечко, когда червь доволен.
pub(super) const HUG: f64 = 1.6;

/// Чем занят червь.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Mood {
    /// Отдыхает дома.
    Home,
    /// Ушёл в рейс.
    Away,
    /// Голоден и спит.
    Sleeps,
    Waits,
}

/// Чего ему не хватает, чтобы пойти в рейс.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Lack {
    Feeder,
    Food,
    Box,
    /// Места в ящике.
    Room,
    Gear,
    /// Всего хватает: в ящике уже столько, сколько просили держать.
    Nothing,
}

impl Mood {
    const ALL: [Self; 4] = [Self::Home, Self::Away, Self::Sleeps, Self::Waits];
}

impl Lack {
    const ALL: [Self; 6] = [
        Self::Feeder,
        Self::Food,
        Self::Box,
        Self::Room,
        Self::Gear,
        Self::Nothing,
    ];
}

/// Червь, который живёт в норе.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Worm {
    /// Номер клички.
    pub name: u8,
    /// Сколько рейсов он сделал.
    pub trips: i64,
    pub mood: Mood,
    pub lack: Option<Lack>,
    /// Что несёт из рейса.
    pub cargo: Item,
    /// Снаряжение: без него, Каменный зуб или Кристальный бур. Глубже этого слоя он не ходит.
    pub gear: u8,
    /// Столько рейсов ещё действует пирог: груза больше, а ящик он сторожит сам.
    pub boost: u8,
    /// Сколько секунд до конца рейса, а дома — до следующей попытки уйти.
    pub timer: f64,
    /// Ушёл в рейс после пирога.
    rich: bool,
    /// Ящик просил меньше целого груза. Ноль — несёт целый. В файл игра этого не пишет.
    most: u32,
    /// О голоде и о каком снаряжении хозяину уже сказано.
    told_hunger: bool,
    told_gear: u8,
}

/// Нора: дом одного червя. Его рейсы и снаряжение хранит она.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Burrow {
    /// Хозяин. `None` — нора ничья.
    pub owner: Option<i64>,
    pub nick: String,
    /// Окрас хозяина: такого цвета бантик червя и флажок норы.
    pub coat: u8,
    /// Сколько на ней украшений из чешуек.
    pub decor: u8,
    pub worm: Option<Worm>,
    /// Сколько длится нынешний или последний рейс отсюда и в какой он слой.
    span: f64,
    layer: u8,
    /// Столько секунд над норой ещё видно сердечко и «ШШ!».
    pub hug: f64,
    pub hiss: f64,
    /// За столько секунд второе E переселит сюда червя.
    call: f64,
    /// Когда червь снова поищет рядом копателей и когда сможет на них шикнуть.
    look: f64,
    quiet: f64,
}

/// Снаряжение, с которым ходят в этот слой.
pub(super) fn gear_item(layer: u8) -> Item {
    match layer {
        0 => Item::NONE,
        1 => Item::WORM_TOOTH,
        _ => Item::WORM_DRILL,
    }
}

/// Берёт ли это кормушка: плод, шишку или пирог.
pub(super) fn is_feed(item: Item) -> bool {
    item == Item::PIE || TREATS.contains(&item)
}

impl Worm {
    /// Новый жилец норы, `name` — номер клички. Сначала он отдохнёт.
    pub fn new(name: u8) -> Self {
        Self {
            name,
            trips: 0,
            mood: Mood::Home,
            lack: None,
            cargo: Item::NONE,
            gear: 0,
            boost: 0,
            timer: PET_REST,
            rich: false,
            most: 0,
            told_hunger: false,
            told_gear: 0,
        }
    }

    fn read(saved: &Variant, span: f64) -> Self {
        let number = |key, most: i64| saved.int(key, 0).clamp(0, most);
        let mood = Mood::ALL[saved.int("state", 1).clamp(1, 4) as usize - 1];
        let lack = number("why", Lack::ALL.len() as i64) as usize;
        let cargo = Item(saved.int("cargo", 0) as u16);
        Self {
            name: saved.int("name", 0).rem_euclid(NAMES.len() as i64) as u8,
            trips: saved.int("trips", 0).max(0),
            // Такого груза червь не носит: рейс из другой версии игры начнётся заново.
            mood: match mood {
                Mood::Away if super::request::cargo(cargo).is_none() => Mood::Home,
                mood => mood,
            },
            lack: lack.checked_sub(1).map(|lack| Lack::ALL[lack]),
            cargo,
            gear: number("gear", 2) as u8,
            boost: number("boost", PET_PIE_TRIPS.into()) as u8,
            timer: saved.float("timer", 0.0).clamp(0.0, span),
            rich: saved.flag("rich", false),
            most: 0,
            told_hunger: false,
            told_gear: 0,
        }
    }

    fn save(&self, span: f64, layer: u8) -> Variant {
        let mut file = Variant::Dictionary(Default::default());
        let lack = self.lack.map_or(0, |lack| lack as i32 + 1);
        file.set("name", i32::from(self.name));
        file.set("trips", self.trips);
        file.set("state", self.mood as i32 + 1);
        file.set("why", lack);
        file.set("cargo", i32::from(self.cargo.0));
        file.set("timer", self.timer);
        file.set("trip", span);
        file.set("layer", i32::from(layer));
        file.set("gear", i32::from(self.gear));
        file.set("boost", i32::from(self.boost));
        file.set("rich", self.rich);
        file
    }

    /// Кличка под этим номером.
    pub fn name_of(number: u8) -> &'static str {
        NAMES[usize::from(number) % NAMES.len()]
    }

    pub fn nick(&self) -> &'static str {
        Self::name_of(self.name)
    }

    /// Уровень от одного до трёх: по рейсам.
    pub fn level(&self) -> u8 {
        let grown = PET_LEVEL_TRIPS.iter();
        1 + grown.filter(|&&need| self.trips >= need.into()).count() as u8
    }

    /// Сколько рейсов до следующего уровня. `None` — он уже взрослый.
    pub fn grows_in(&self) -> Option<i64> {
        let mut needs = PET_LEVEL_TRIPS.iter().map(|&need| i64::from(need));
        needs
            .find(|&need| self.trips < need)
            .map(|need| need - self.trips)
    }

    /// Сколько секунд он ещё будет в рейсе.
    pub fn returns_in(&self) -> f64 {
        self.timer.max(0.0)
    }

    pub fn is_away(&self) -> bool {
        self.mood == Mood::Away
    }

    /// Пришёл домой и отдыхает.
    fn settle(&mut self) {
        (self.mood, self.lack, self.timer) = (Mood::Home, None, PET_REST);
    }

    /// Ждёт или спит, пока ему чего-то не хватает.
    fn stay(&mut self, mood: Mood, lack: Lack) {
        (self.mood, self.lack) = (mood, Some(lack));
    }
}

impl Burrow {
    pub(super) fn read(saved: &Variant) -> Self {
        let nick = saved.text("owner_nick", "").chars();
        let worm = saved.get("worm");
        let worm = worm.filter(|worm| worm.as_dictionary().is_some());
        let deepest = PET_TRIPS.len() as i64 - 1;
        let (span, layer) = worm.map_or((PET_TRIPS[0], 0), |worm| {
            let span = worm.float("trip", PET_TRIPS[0]).clamp(1.0, LONGEST);
            (span, worm.int("layer", 0).clamp(0, deepest) as u8)
        });
        Self {
            owner: owner_of(saved),
            nick: nick.take(NICK).collect(),
            coat: saved.int("coat", 0).clamp(0, COATS - 1) as u8,
            decor: saved.int("decor", 0).clamp(0, PET_DECOR_MAX.into()) as u8,
            worm: worm.map(|worm| Worm::read(worm, span)),
            span,
            layer,
            hug: 0.0,
            hiss: 0.0,
            call: 0.0,
            look: 0.0,
            quiet: 0.0,
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set_or_drop("owner_uid", self.owner);
        file.set("owner_nick", self.nick.as_str());
        file.set("coat", i32::from(self.coat));
        file.set_or_drop("decor", (self.decor > 0).then_some(i32::from(self.decor)));
        let worm = self.worm.as_ref();
        file.set_or_drop("worm", worm.map(|worm| worm.save(self.span, self.layer)));
    }

    /// Своя ли она котику с этим номером. Ничья — не своя.
    pub fn is_of(&self, uid: i64) -> bool {
        self.owner == Some(uid)
    }

    /// Нора в числах, по ним её сверяют с игрой.
    pub fn numbers(&self) -> [f64; 18] {
        let count = |count: i64| count as f64;
        let mut numbers = [0.0; 18];
        let own = [
            count(self.owner.unwrap_or(-1)),
            self.coat.into(),
            self.decor.into(),
            self.hug,
            self.hiss,
            self.call,
            self.quiet,
        ];
        numbers[..own.len()].copy_from_slice(&own);
        if let Some(worm) = &self.worm {
            let lack = worm.lack.map_or(0, |lack| lack as i64 + 1);
            numbers[own.len()..].copy_from_slice(&[
                count(worm.mood as i64 + 1),
                count(lack),
                worm.name.into(),
                count(worm.trips),
                worm.gear.into(),
                worm.boost.into(),
                worm.cargo.0.into(),
                worm.timer,
                self.span,
                self.layer.into(),
                worm.most.into(),
            ]);
        }
        numbers
    }
}

impl GameWorld {
    pub fn burrow(&self, i: usize) -> Option<&Burrow> {
        match &self.buildings.get(i)?.work {
            Work::Burrow(burrow) => Some(burrow),
            _ => None,
        }
    }

    pub(super) fn burrow_mut(&mut self, i: usize) -> Option<&mut Burrow> {
        match &mut self.buildings[i].work {
            Work::Burrow(burrow) => Some(burrow),
            _ => None,
        }
    }

    fn worm_mut(&mut self, i: usize) -> Option<&mut Worm> {
        self.burrow_mut(i)?.worm.as_mut()
    }

    /// Номер клички червя, который живёт в этой норе.
    pub(super) fn lodger(&self, i: usize) -> Option<u8> {
        Some(self.burrow(i)?.worm.as_ref()?.name)
    }

    /// Норы по порядку стройки.
    pub(super) fn burrows(&self) -> impl Iterator<Item = (usize, &Burrow)> {
        (0..self.buildings.len()).filter_map(|i| Some((i, self.burrow(i)?)))
    }

    /// Норы, где живут черви котика, чей ход.
    pub(super) fn own_worms(&self) -> impl Iterator<Item = (usize, &Worm)> {
        let own = self.burrows().filter(|(_, home)| home.is_of(self.uid));
        own.filter_map(|(i, home)| Some((i, home.worm.as_ref()?)))
    }

    /// Сколько рейсов сделали его черви в этом мире. По ним учат «Мастера червей».
    pub fn worm_trips(&self) -> i64 {
        self.own_worms().map(|(_, worm)| worm.trips).sum()
    }

    /// Сколько червей он может держать: столько разрешает «Мастер червей».
    pub fn worm_limit(&self) -> usize {
        PET_LIMITS[usize::from(self.skills.level(Skill::Worms))] as usize
    }
}
