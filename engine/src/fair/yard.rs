//! Книга двора: что он заработал, с кем враждует и что в нём случилось ночью. Читают её строго, как в игре:
//! одно кривое поле — и книга негодна (`NeighborFair._valid`).

use super::score::{rating, with_shift, Cash, Lane, Shift, LIGHT_NEED, MAX_POINTS, WINDOW};
use crate::{
    catalog::balance::{HEIST_FISH, HEIST_NEED, HEIST_WISE},
    godot::Variant,
    state::State,
};
use alloc::{string::String, vec::Vec};
use core::ops::RangeInclusive;

/// Номер двора. Соседи узнают друг друга по нему, а не по номеру профиля.
pub type Id = u32;
/// Снежок с прудом и Ириска с лавкой. Игроки идут следом.
pub const ANGLER: Id = 1;
pub const MERCHANT: Id = 2;
/// Мест на ярмарке.
pub const MOST_YARDS: usize = 64;
/// Ник не длиннее стольких букв.
pub const NICK: usize = 16;
/// Больше рыбок за налёт не унести.
pub const RAID_MOST: i32 = 3;
const MOST: i64 = 9999;
/// Столько очков наберёт за вражду самый сильный двор.
const MOST_SUM: i64 = WINDOW as i64 * MAX_POINTS as i64;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, PartialOrd, State)]
pub enum Phase {
    #[default]
    Free,
    /// Вызвал он.
    Sent,
    /// Вызвали его.
    Offer,
    /// Вызов принят, раунд начнётся на рассвете.
    Ready,
    Play,
}

/// Чем кончилась вражда.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Outcome {
    Won,
    Lost,
    Draw,
    Peace,
}

/// Пускает ли двор налётчиков. Включают налёты с рассвета.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum RaidMode {
    #[default]
    Safe,
    Queued,
    On,
}

/// Значок вражды с соседом. Остаётся и после мира, очков и рыбок не даёт (scripts/world/fair_marks.gd).
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Mark {
    /// Поймал лазутчика, всё равно как.
    Catch,
    /// Лазутчика поймал замок, который захлопнулся сам.
    Light,
    /// Обчистил копилку с самым хитрым замком.
    Paws,
    /// Рыбок у соседа снял заводной котик.
    Toy,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Marks(u8);

/// Вражда: до двух побед или трёх смен.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Feud {
    pub phase: Phase,
    /// С кем. Ноль — ни с кем.
    pub rival: Id,
    pub rounds: i32,
    pub wins: i32,
    pub losses: i32,
    /// Очки за все раунды, свои и чужие: при равных победах решают они. Во вражде из старого файла их нет.
    pub sum: Option<[i32; 2]>,
    /// Чем кончилась последняя.
    pub result: Option<Outcome>,
    /// Соперник намного слабее: это тренировка, флажка за неё нет.
    pub is_drill: bool,
    /// Вызвал сосед. Такой вызов ничего не запирает и сгорает на рассвете.
    pub is_called: bool,
    /// В какой день кончилась прошлая или был отказ: сразу после этого соседи не зовут.
    pub calm: Option<i64>,
    /// Сосед, у которого он выиграл последнюю: тот зовёт на реванш.
    pub beaten: Id,
}

/// Ночные дела вражды с соседом.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Night {
    /// В какую ночь приходил лазутчик и сколько их поймано и ушло с рыбкой.
    pub spy_day: i64,
    pub spies: Option<[i32; 2]>,
    /// В какую ночь котик сам ходил к копилке соседа, звали ли его туда и чем кончались вылазки: удалась,
    /// попался.
    pub heist_day: i64,
    pub is_told: bool,
    pub heists: Option<[i32; 2]>,
    /// В какую ночь и сколько раз заводной котик спугнул замок.
    pub reds: (i64, i32),
    /// Чему сосед научился: столько лишних крючков на замке и рыбок за вылазку.
    pub wise: i32,
}

/// Налёты других игроков.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Raided {
    pub mode: RaidMode,
    /// Кто, сколько унёс и когда. Пока `rests` — копилки под защитой.
    pub raider: String,
    pub taken: i32,
    pub day: i64,
    pub rests: bool,
    pub is_news: bool,
    /// Когда сам ходил в налёт.
    pub own: i64,
    /// Кого и когда спугнула ловушка.
    pub trapped: String,
    pub trap_day: i64,
    pub is_trap_news: bool,
}

/// Соперник закончил вражду, пока хозяина не было.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Parting {
    pub nick: String,
    /// Он вышел из ярмарки.
    pub left: bool,
    /// Он сдался, и флажок уже здесь.
    pub is_won: bool,
}

/// Вражду доиграли на рассветах без хозяина.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Over {
    pub result: Outcome,
    pub wins: i32,
    pub losses: i32,
    /// Нули — решили победы, а не очки.
    pub sum: [i32; 2],
    /// Сосед. Ноль — это был игрок, его ник в `nick`.
    pub rival: Id,
    pub nick: String,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Yard {
    pub id: Id,
    pub nick: String,
    /// Дело на сегодня и на завтра.
    pub focus: Lane,
    pub next: Lane,
    /// За какое дело дали бонус в прошлую смену.
    pub last_focus: Option<Lane>,
    /// Смена идёт в счёт. До первого рассвета — разминка.
    pub is_ready: bool,
    pub cash: Cash,
    pub history: Vec<i32>,
    /// Лучший средний счёт за три смены.
    pub best: i32,
    pub flags: i32,
    pub marks: Marks,
    pub feud: Feud,
    pub night: Night,
    pub raid: Raided,
    /// Сосед позади игрока столько смен подряд. Проиграл ему вражду — достроится, не дожидаясь.
    pub behind: i32,
    pub is_beaten: bool,
    /// Когда хозяин ушёл и сколько раундов застал.
    pub gone: Option<i64>,
    pub seen_rounds: Option<i32>,
    pub parting: Option<Parting>,
    pub over: Option<Over>,
}

impl Phase {
    const ALL: [Self; 5] = [Self::Free, Self::Sent, Self::Offer, Self::Ready, Self::Play];
}

impl Outcome {
    /// Как она в файле. Ноль там — вражды ещё не было.
    const ALL: [Option<Self>; 5] = [
        None,
        Some(Self::Won),
        Some(Self::Lost),
        Some(Self::Draw),
        Some(Self::Peace),
    ];

    fn code(result: Option<Self>) -> i64 {
        result.map_or(0, |result| result as i64 + 1)
    }

    /// То же для второй стороны.
    pub fn opposite(self) -> Self {
        match self {
            Self::Won => Self::Lost,
            Self::Lost => Self::Won,
            other => other,
        }
    }
}

impl RaidMode {
    const ALL: [Self; 3] = [Self::Safe, Self::Queued, Self::On];
}

impl Mark {
    /// В этом порядке их открывают.
    pub const ORDER: [Self; 4] = [Self::Catch, Self::Light, Self::Toy, Self::Paws];
}

impl Marks {
    const ALL: i64 = 15;

    pub fn has(self, mark: Mark) -> bool {
        self.0 & 1 << mark as u8 != 0
    }

    /// `true` — такого ещё не было.
    pub fn add(&mut self, mark: Mark) -> bool {
        let is_new = !self.has(mark);
        self.0 |= 1 << mark as u8;
        is_new
    }
}

impl Feud {
    /// Вызвать или ответить на вызов.
    pub(crate) fn with(rival: Id, phase: Phase, old: &Self) -> Self {
        Self {
            phase,
            rival,
            calm: old.calm,
            beaten: old.beaten,
            ..Self::default()
        }
    }

    /// Можно ли его вызвать.
    pub fn is_free(&self) -> bool {
        self.phase == Phase::Free || self.phase == Phase::Offer && self.is_called
    }

    /// Закончить вражду сейчас — значит сдаться: раунд уже сыгран, а двор не впереди. В тренировке флажка
    /// нет, и сдавать нечего.
    pub fn forfeits(&self) -> bool {
        self.phase == Phase::Play && self.rounds > 0 && self.wins <= self.losses && !self.is_drill
    }

    /// Сколько раундов сыграно. Вызов без ответа — ещё не вражда.
    pub fn played(&self) -> i32 {
        match self.phase {
            Phase::Play => self.rounds,
            _ => 0,
        }
    }

    /// На сколько очков за всю вражду он впереди. `None` — счёта нет или он равный.
    pub fn sum_lead(&self) -> Option<i32> {
        let [ours, theirs] = self.sum?;
        Some(ours - theirs).filter(|&lead| lead != 0)
    }
}

impl Night {
    /// Сколько крючков на замке соседа и сколько рыбок за вылазку.
    pub fn hooks(&self) -> i32 {
        HEIST_NEED + self.wise
    }

    pub fn prize(&self) -> i32 {
        HEIST_FISH + self.wise
    }

    /// Новая вражда — новый счёт. Замок соседа помнит, чему научился.
    fn start(&mut self) {
        (self.spies, self.heists, self.is_told) = (None, None, false);
    }
}

impl Raided {
    /// Сходил в налёт — отвечай за него: запретить налёты можно только через рассвет.
    pub fn is_bound(&self, day: i64) -> bool {
        self.own > 0 && day <= self.own + 1
    }
}

/// Поле книги, если его положили туда правильно. Снаружи `None` — поле кривое, внутри — его нет.
type Field<T> = Option<Option<T>>;

#[derive(Clone, Copy)]
struct Page<'a>(&'a Variant);

impl Page<'_> {
    fn int(self, key: &str, range: RangeInclusive<i64>) -> Field<i64> {
        match self.0.get(key) {
            None => Some(None),
            Some(Variant::Int(number)) if range.contains(number) => Some(Some(*number)),
            Some(_) => None,
        }
    }

    /// Число от нуля, а без него — ноль.
    fn count(self, key: &str, most: i64) -> Option<i32> {
        Some(self.int(key, 0..=most)?.unwrap_or(0) as i32)
    }

    fn day(self, key: &str) -> Field<i64> {
        self.int(key, i64::MIN..=i64::MAX)
    }

    fn flag(self, key: &str) -> Field<bool> {
        match self.0.get(key) {
            None => Some(None),
            Some(Variant::Bool(flag)) => Some(Some(*flag)),
            Some(_) => None,
        }
    }

    fn is(self, key: &str) -> Option<bool> {
        Some(self.flag(key)?.unwrap_or(false))
    }

    fn nick(self, key: &str) -> Field<String> {
        match self.0.get(key) {
            None => Some(None),
            Some(Variant::String(nick)) if nick.chars().count() <= NICK => Some(Some(nick.clone())),
            Some(_) => None,
        }
    }

    fn numbers(self, key: &str, most: i64) -> Field<Vec<i64>> {
        let Some(list) = self.0.get(key) else {
            return Some(None);
        };
        let number = |value: &Variant| match value {
            Variant::Int(number) if (0..=most).contains(number) => Some(*number),
            _ => None,
        };
        let list = list.as_array()?.iter().map(number);
        Some(Some(list.collect::<Option<_>>()?))
    }

    fn pair(self, key: &str, most: i64) -> Field<[i32; 2]> {
        let pair = self.numbers(key, most)?;
        let pair = pair.map(|pair| <[i64; 2]>::try_from(pair).ok());
        match pair {
            None => Some(None),
            Some(pair) => Some(Some(pair?.map(|number| number as i32))),
        }
    }

    /// Одно из значений по порядку.
    fn choice<T: Copy>(self, key: &str, all: &[T]) -> Field<T> {
        let number = self.int(key, 0..=all.len() as i64 - 1)?;
        Some(number.map(|number| all[number as usize]))
    }
}

/// Дело в файле — его номер, а три — его нет.
const LAST: [Option<Lane>; 4] = [Some(Lane::Pond), Some(Lane::Stall), Some(Lane::Mail), None];

impl Yard {
    pub fn new(id: Id, nick: &str, focus: Lane) -> Self {
        Self {
            id,
            nick: nick.chars().take(NICK).collect(),
            focus,
            next: focus,
            last_focus: None,
            is_ready: false,
            cash: Cash::default(),
            history: Vec::new(),
            best: 0,
            flags: 0,
            marks: Marks::default(),
            feud: Feud::default(),
            night: Night::default(),
            raid: Raided::default(),
            behind: 0,
            is_beaten: false,
            gone: None,
            seen_rounds: None,
            parting: None,
            over: None,
        }
    }

    pub fn read(saved: &Variant) -> Option<Self> {
        let page = Page(saved);
        let days = i64::MIN..=i64::MAX;
        let id = page.int("id", 1..=i64::from(Id::MAX) - 1)?? as Id;
        let history = page.numbers("history", MAX_POINTS.into())??;
        let cash = page.numbers("cash", MOST)??;
        let feud = Feud::read(page)?;
        let night = Night {
            spy_day: page.int("spy_day", 0..=i64::MAX)?.unwrap_or(0),
            spies: page.pair("spies", MOST)?,
            heist_day: page.int("heist_day", 0..=i64::MAX)?.unwrap_or(0),
            is_told: page.is("heist_told")?,
            heists: page.pair("heists", MOST)?,
            reds: page
                .pair("toy_reds", i32::MAX.into())?
                .map_or((0, 0), |[day, count]| (day.into(), count)),
            wise: page.count("wise", HEIST_WISE.into())?,
        };
        let yard = Self {
            id,
            nick: page.nick("nick")??,
            focus: page.choice("focus", &Lane::ALL)??,
            next: page.choice("next", &Lane::ALL)??,
            last_focus: page.choice("last_focus", &LAST)??,
            is_ready: page.flag("ready")??,
            cash: read_cash(&cash)?,
            history: Some(history)
                .filter(|history| history.len() <= WINDOW)?
                .into_iter()
                .map(|score| score as i32)
                .collect(),
            best: page.count("best", MAX_POINTS.into())?,
            flags: page.int("flags", 0..=MOST)?? as i32,
            marks: Marks(page.count("marks", Marks::ALL)? as u8),
            feud,
            night,
            raid: Raided::read(page)?,
            behind: saved.int("behind", 0) as i32,
            is_beaten: page.is("beaten")?,
            gone: page.int("gone", days)?,
            seen_rounds: page
                .int("gone_rounds", 0..=WINDOW as i64)?
                .map(|rounds| rounds as i32),
            parting: Parting::read(page)?,
            over: Over::read(page)?,
        };
        Some(yard)
    }

    pub fn save(&self) -> Variant {
        let mut file = Variant::Dictionary(Default::default());
        let Self {
            cash,
            feud,
            night,
            raid,
            ..
        } = self;
        file.set("id", i64::from(self.id));
        file.set("nick", self.nick.as_str());
        file.set("focus", self.focus as i64);
        file.set("next", self.next as i64);
        file.set("ready", self.is_ready);
        file.set("last_focus", self.last_focus.map_or(3, |lane| lane as i64));
        let light = Some(cash.light).filter(|&light| light > 0);
        let cash = cash.income.into_iter().chain([cash.wages]).chain(light);
        file.set("cash", cash.map(i64::from).collect::<Variant>());
        file.set(
            "history",
            self.history
                .iter()
                .map(|&score| i64::from(score))
                .collect::<Variant>(),
        );
        file.set("phase", feud.phase as i64);
        file.set("target", i64::from(feud.rival));
        file.set("rounds", feud.rounds);
        file.set("wins", feud.wins);
        file.set("losses", feud.losses);
        file.set("result", Outcome::code(feud.result));
        file.set("flags", self.flags);
        file.set("raider", raid.raider.as_str());
        file.set("taken", raid.taken);
        file.set("raid_day", raid.day);
        file.set("raid_rest", raid.rests);
        file.set("raid_mode", raid.mode as i64);
        // Остальное игра пишет, только когда оно есть.
        let pair = |pair: [i32; 2]| Variant::from_iter(pair.map(i64::from));
        let count = |count: i32| Some(count).filter(|&count| count != 0);
        let day = |day: i64| Some(day).filter(|&day| day != 0);
        let flag = |flag: bool| flag.then_some(true);
        let nick = |nick: &str| {
            Some(nick)
                .filter(|nick| !nick.is_empty())
                .map(Variant::from)
        };
        file.set_or_drop("sum", feud.sum.map(pair));
        file.set_or_drop("drill", flag(feud.is_drill));
        file.set_or_drop("called", flag(feud.is_called));
        file.set_or_drop("calm", feud.calm);
        file.set_or_drop("beat", count(feud.beaten as i32));
        file.set_or_drop("best", count(self.best));
        file.set_or_drop("marks", count(self.marks.0.into()));
        file.set_or_drop("spy_day", day(night.spy_day));
        file.set_or_drop("spies", night.spies.map(pair));
        file.set_or_drop("heist_day", day(night.heist_day));
        file.set_or_drop("heist_told", flag(night.is_told));
        file.set_or_drop("heists", night.heists.map(pair));
        let (reds_day, reds) = night.reds;
        file.set_or_drop(
            "toy_reds",
            (reds > 0).then(|| Variant::from_iter([reds_day, reds.into()])),
        );
        file.set_or_drop("wise", count(night.wise));
        file.set_or_drop("raid_news", flag(raid.is_news));
        file.set_or_drop("raid_own", day(raid.own));
        file.set_or_drop("trapped", nick(&raid.trapped));
        file.set_or_drop("trap_day", day(raid.trap_day));
        file.set_or_drop("trap_news", flag(raid.is_trap_news));
        file.set_or_drop("behind", count(self.behind));
        file.set_or_drop("beaten", flag(self.is_beaten));
        file.set_or_drop("gone", self.gone);
        file.set_or_drop("gone_rounds", self.seen_rounds);
        let parting = self.parting.as_ref();
        file.set_or_drop(
            "peace_news",
            parting.and_then(|parting| nick(&parting.nick)),
        );
        file.set_or_drop("peace_left", parting.and_then(|parting| flag(parting.left)));
        file.set_or_drop(
            "peace_won",
            parting.and_then(|parting| flag(parting.is_won)),
        );
        let over = self.over.as_ref();
        file.set_or_drop(
            "over",
            over.map(|over| {
                let [ours, theirs] = over.sum;
                let numbers = [over.wins, over.losses, ours, theirs].map(i64::from);
                let head = [Outcome::code(Some(over.result))];
                head.into_iter()
                    .chain(numbers)
                    .chain([over.rival.into()])
                    .collect::<Variant>()
            }),
        );
        file.set_or_drop("over_by", over.map(|over| over.nick.as_str()));
        file
    }

    // ------------------------------------------------------------------ СМЕНА

    /// Чем кончилась последняя смена. `None` — смен ещё не было.
    pub fn last(&self) -> Option<Shift> {
        let score = *self.history.last()?;
        Some(Shift {
            score,
            lane: self.last_focus,
        })
    }

    /// Чем кончилась бы сегодняшняя.
    pub fn now(&self) -> Shift {
        self.cash.shift(self.focus)
    }

    pub fn rating(&self) -> i32 {
        rating(&self.history)
    }

    pub(crate) fn close(&mut self, score: i32) {
        self.history = with_shift(&self.history, score);
    }

    /// Не побит ли рекорд. Возвращает прежний, если он был: о первом не объявляют (`_new_record`).
    pub(crate) fn note_record(&mut self) -> Option<i32> {
        let now = self.rating();
        if self.is_neighbor() || self.history.len() < WINDOW || now <= self.best {
            return None;
        }
        let before = core::mem::replace(&mut self.best, now);
        Some(before).filter(|&best| best > 0)
    }

    /// Это двор Снежка или Ириски.
    pub fn is_neighbor(&self) -> bool {
        self.id <= MERCHANT
    }

    // ------------------------------------------------------------------ ВРАЖДА

    pub(crate) fn offer(&mut self, rival: Id, phase: Phase) {
        self.feud = Feud::with(rival, phase, &self.feud);
        self.night.start();
    }

    /// Вражда или вызов кончились. `None` — вражды и не было (`_finish`).
    pub(crate) fn finish(&mut self, result: Option<Outcome>, day: i64) {
        let feud = &mut self.feud;
        if result == Some(Outcome::Won) && !feud.is_drill {
            self.flags = (self.flags + 1).min(MOST as i32);
        }
        let is_played = matches!(result, Some(Outcome::Won | Outcome::Lost | Outcome::Draw));
        if (ANGLER..=MERCHANT).contains(&feud.rival) && is_played {
            feud.beaten = if result == Some(Outcome::Won) {
                feud.rival
            } else {
                0
            };
        }
        (feud.result, feud.calm) = (result, Some(day));
        (feud.is_drill, feud.is_called) = (false, false);
        (feud.phase, feud.rival) = (Phase::Free, 0);
        // Раундов следующей вражды ушедший хозяин не застал ни одного.
        self.seen_rounds = self.seen_rounds.map(|_| 0);
    }

    /// Флажок соседу: он выиграл вражду у игрока.
    pub(crate) fn award(&mut self) {
        self.flags = (self.flags + 1).min(MOST as i32);
    }
}

fn read_cash(numbers: &[i64]) -> Option<Cash> {
    let (&[pond, stall, mail, wages], light) = (numbers.first_chunk()?, &numbers[4..]);
    let light = match *light {
        [] => 0,
        [light] if light <= LIGHT_NEED.into() => light,
        _ => return None,
    };
    let [pond, stall, mail, wages, light] = [pond, stall, mail, wages, light].map(|n| n as i32);
    Some(Cash {
        income: [pond, stall, mail],
        wages,
        light,
    })
}

impl Feud {
    fn read(page: Page) -> Option<Self> {
        let rival = page.int("target", 0..=Id::MAX.into())?? as Id;
        let phase = page.choice("phase", &Phase::ALL)??;
        let is_drill = page.is("drill")?;
        // Тренировка бывает только с соседом.
        if is_drill && !(ANGLER..=MERCHANT).contains(&rival) {
            return None;
        }
        // Вызов соседа живёт, пока на него не ответили.
        let is_called = page.is("called")? && phase == Phase::Offer && rival <= MERCHANT;
        Some(Self {
            phase,
            rival,
            rounds: page.int("rounds", 0..=WINDOW as i64)?? as i32,
            wins: page.int("wins", 0..=2)?? as i32,
            losses: page.int("losses", 0..=2)?? as i32,
            sum: page.pair("sum", MOST_SUM)?,
            result: page.choice("result", &Outcome::ALL)??,
            is_drill,
            is_called,
            calm: page.day("calm")?,
            beaten: page.count("beat", MERCHANT.into())? as Id,
        })
    }
}

impl Raided {
    fn read(page: Page) -> Option<Self> {
        let day = page.day("raid_day")?;
        let raid = Self {
            mode: page
                .choice("raid_mode", &RaidMode::ALL)?
                .unwrap_or_default(),
            raider: page.nick("raider")?.unwrap_or_default(),
            taken: page.count("taken", RAID_MOST.into())?,
            day: day.unwrap_or(0),
            rests: page.is("raid_rest")?,
            is_news: page.is("raid_news")?,
            own: page.day("raid_own")?.unwrap_or(0),
            trapped: page.nick("trapped")?.unwrap_or_default(),
            trap_day: page.day("trap_day")?.unwrap_or(0),
            is_trap_news: page.is("trap_news")?,
        };
        // Передышки без налёта не бывает.
        Some(raid).filter(|raid| !raid.rests || day.is_some() && raid.taken > 0)
    }
}

impl Parting {
    fn read(page: Page) -> Field<Self> {
        let (nick, left, is_won) = (
            page.nick("peace_news")?,
            page.is("peace_left")?,
            page.is("peace_won")?,
        );
        let nick = nick.filter(|nick| !nick.is_empty());
        Some(nick.map(|nick| Self { nick, left, is_won }))
    }
}

impl Over {
    fn read(page: Page) -> Field<Self> {
        let nick = page.nick("over_by")?.unwrap_or_default();
        let Some(numbers) = page.numbers("over", MOST_SUM)? else {
            return Some(None);
        };
        let [result, wins, losses, ours, theirs, rival] = <[i64; 6]>::try_from(numbers).ok()?;
        let [wins, losses, ours, theirs] = [wins, losses, ours, theirs].map(|n| n as i32);
        let result = Outcome::ALL.get(result as usize).copied().flatten();
        Some(result.map(|result| Self {
            result,
            wins,
            losses,
            sum: [ours, theirs],
            rival: rival as Id,
            nick,
        }))
    }
}
