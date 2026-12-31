//! Мир дня (scripts/core/daily_world.gd, docs/adr/0023-daily-world.md): сегодня у всех котиков один и тот же мир,
//! а завтра другой. Номер мира — сама дата: 13 декабря 2026 года — мир 20261213, и его можно назвать другу.
//!
//! У каждого дня своё задание, они идут по кругу: назавтра оно всегда другое. А по субботам мир начинается не
//! в Мурграде, а в другом краю. Как задание считают и что о нём говорят — в `world/daily.rs`.

use crate::terrain::Biome;
use alloc::{format, string::String};

// i18n: таблица
const MONTHS: [&str; 12] = [
    "января",
    "февраля",
    "марта",
    "апреля",
    "мая",
    "июня",
    "июля",
    "августа",
    "сентября",
    "октября",
    "ноября",
    "декабря",
];
const MONTH_DAYS: [i64; 12] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
/// Раньше первой версии игры и позже четырёх цифр года мира дня не бывает.
const YEARS: core::ops::RangeInclusive<i64> = 2000..=9999;

/// Что нужно сделать.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Goal {
    Night,
    Ore,
    Quest,
    Seeds,
    Roof,
    Shades,
    Kitten,
    Deep,
    Scope,
    Mur,
    Secret,
    Errand,
}

/// Задание дня.
#[derive(Debug, Eq, PartialEq)]
pub struct Task {
    pub goal: Goal,
    /// Так задание зовётся в файле мира: начатый мир помнит своё, даже если список вырос.
    pub key: &'static str,
    /// Сколько раз это нужно сделать.
    pub need: i64,
    /// Цель словами, как она встаёт после «Задание дня: ».
    pub text: &'static str,
}

const fn task(goal: Goal, key: &'static str, need: i64, text: &'static str) -> Task {
    Task {
        goal,
        key,
        need,
        text,
    }
}

/// Порядок — круг по дням. Последнее задание не в круге: его даёт суббота Города.
// i18n: таблица
pub const TASKS: [Task; 12] = [
    task(Goal::Night, "night", 1, "переживи ночь"),
    task(Goal::Ore, "ore", 10, "добудь десять кусков руды"),
    task(Goal::Quest, "quest", 1, "выполни задание жителя Мурграда"),
    task(Goal::Seeds, "seeds", 3, "посади три семечка"),
    task(Goal::Roof, "roof", 1, "заберись на трубу своего дома"),
    task(Goal::Shades, "shades", 5, "рассей пять теней"),
    task(
        Goal::Kitten,
        "kitten",
        1,
        "сними котёнка с крыши и отнеси домой",
    ),
    task(
        Goal::Deep,
        "deep",
        50,
        "спустись на пятьдесят клеток под землю",
    ),
    task(Goal::Scope, "scope", 1, "загляни в телескоп Звездочёта"),
    task(Goal::Mur, "mur", 1, "найди Большого Мура и погладь его"),
    task(
        Goal::Secret,
        "secret",
        1,
        "найди секретик в домике Мурграда",
    ),
    task(Goal::Errand, "errand", 1, "выполни поручение города"),
];
/// Сколько заданий идёт по кругу и в какой день круг начался: в этот день — первое в списке.
const CIRCLE: usize = TASKS.len() - 1;
const CIRCLE_FROM: Date = Date::new(2026, 12, 15);

/// Первая суббота, в которую мир начался в другом краю, и края по кругу — как их облетает котолёт.
const LANDS_FROM: Date = Date::new(2026, 12, 19);
const LANDS: [Biome; 7] = [
    Biome::Snow,
    Biome::Mushroom,
    Biome::City,
    Biome::Mountains,
    Biome::Hell,
    Biome::Forest,
    Biome::Bones,
];
const SATURDAY: i64 = 6;

impl Task {
    pub fn by_key(key: &str) -> Option<&'static Self> {
        TASKS.iter().find(|task| task.key == key)
    }

    /// Выполнимо ли в любом краю: без Мурграда, Большого Мура, телескопа и котёнка.
    fn is_anywhere(&self) -> bool {
        matches!(
            self.goal,
            Goal::Night | Goal::Ore | Goal::Shades | Goal::Deep
        )
    }
}

/// День по календарю.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Date {
    year: i64,
    month: i64,
    day: i64,
}

impl Date {
    const fn new(year: i64, month: i64, day: i64) -> Self {
        Self { year, month, day }
    }

    /// Какой день, если по местным часам с начала 1970 года прошло столько секунд.
    pub fn of_clock(seconds: i64) -> Self {
        // Год здесь начинается с марта, поэтому 29 февраля — его последний день.
        let days = seconds.div_euclid(86_400) + 719_468;
        let (era, day) = (days.div_euclid(146_097), days.rem_euclid(146_097));
        let year = (day - day / 1460 + day / 36_524 - day / 146_096) / 365;
        let day = day - (365 * year + year / 4 - year / 100);
        let month = (5 * day + 2) / 153;
        Self {
            year: era * 400 + year + i64::from(month > 9),
            month: if month < 10 { month + 3 } else { month - 9 },
            day: day - (153 * month + 2) / 5 + 1,
        }
    }

    /// День, чей это номер мира. `None` — это обычный номер.
    pub fn of_world(number: i64) -> Option<Self> {
        let date = Self::new(number / 10_000, number / 100 % 100, number % 100);
        let is_year = number > 0 && YEARS.contains(&date.year);
        let is_real = is_year && (1..=12).contains(&date.month);
        (is_real && (1..=date.month_days()).contains(&date.day)).then_some(date)
    }

    /// Номер мира этого дня.
    pub fn number(self) -> i64 {
        self.year * 10_000 + self.month * 100 + self.day
    }

    fn month_days(self) -> i64 {
        let is_leap = self.year % 4 == 0 && self.year % 100 != 0 || self.year % 400 == 0;
        if self.month == 2 && is_leap {
            29
        } else {
            MONTH_DAYS[self.month as usize - 1]
        }
    }

    pub fn yesterday(self) -> Self {
        let Self { year, month, day } = self;
        if day > 1 {
            return Self::new(year, month, day - 1);
        }
        let last = if month > 1 {
            Self::new(year, month - 1, 1)
        } else {
            Self::new(year - 1, 12, 1)
        };
        Self {
            day: last.month_days(),
            ..last
        }
    }

    /// Номер дня по порядку (юлианский день): у соседних дней он отличается на единицу.
    fn index(self) -> i64 {
        let early = (14 - self.month) / 12;
        let year = self.year + 4800 - early;
        let month = self.month + 12 * early - 3;
        let leaps = year / 4 - year / 100 + year / 400;
        self.day + (153 * month + 2) / 5 + 365 * year + leaps - 32_045
    }

    /// Край, в котором начинается мир этого дня: в субботу — следующий по кругу, иначе Мурград.
    pub fn land(self) -> Biome {
        let days = self.index() - LANDS_FROM.index();
        if (self.index() + 1) % 7 != SATURDAY || days < 0 {
            return Biome::Meadow;
        }
        LANDS[(days / 7) as usize % LANDS.len()]
    }

    /// Задание этого дня. В Городе это его поручение, в других краях — то, что выполнимо в любом краю: своё по
    /// кругу или ближайшее такое дальше, но не завтрашнее.
    pub fn task(self) -> &'static Task {
        let turn = self.index() - CIRCLE_FROM.index();
        let turn = turn.rem_euclid(CIRCLE as i64) as usize;
        let own = &TASKS[turn];
        match self.land() {
            Biome::City => &TASKS[CIRCLE],
            Biome::Meadow => own,
            _ if own.is_anywhere() => own,
            _ => {
                let mut later = (2..CIRCLE - 1).map(|step| &TASKS[(turn + step) % CIRCLE]);
                later.find(|task| task.is_anywhere()).unwrap_or(&TASKS[0])
            }
        }
    }

    /// Какой Новый год сейчас празднуют: с 31 декабря по 14 января. `None` — обычный день.
    pub fn new_year(self) -> Option<i64> {
        match (self.month, self.day) {
            (12, 31) => Some(self.year + 1),
            (1, ..=14) => Some(self.year),
            _ => None,
        }
    }

    /// «13 декабря».
    pub fn label(self) -> String {
        format!("{} {}", self.day, MONTHS[self.month as usize - 1])
    }

    /// Название сохранения. По нему мир дня узнают и на другом языке, поэтому его не переводят.
    pub fn title(self) -> String {
        let Self { year, month, day } = self;
        format!("Мир дня {day:02}.{month:02}.{year:04}")
    }
}
