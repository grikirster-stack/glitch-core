//! Итоги одной смены. Снимок счётчиков делаем при входе и на рассвете,
//! саму карточку и исходные значения в мир не записываем.
use alloc::{format, string::String, vec::Vec};

#[derive(Default, Debug, Clone, Copy, PartialEq, Eq)]
pub struct Marks {
    pub mined: i64,
    pub ore: i64,
    pub crafted: i64,
    pub kills: i64,
    pub explored: i64,
    /// Эти два счётчика живут только до конца смены.
    pub placed: i64,
    pub fish: i64,
}

#[derive(Default, Debug)]
pub struct Shift {
    start: Marks,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Report {
    pub day: i64,
    pub counts: Marks,
    pub bonus: i64,
}

impl Shift {
    pub fn reset(&mut self, marks: Marks) {
        self.start = marks;
    }

    pub fn counts(&self, now: Marks) -> Marks {
        let start = self.start;
        let delta = |n: i64, old| n.saturating_sub(old).max(0);
        Marks {
            mined: delta(now.mined, start.mined),
            ore: delta(now.ore, start.ore),
            crafted: delta(now.crafted, start.crafted),
            kills: delta(now.kills, start.kills),
            explored: delta(now.explored, start.explored),
            placed: now.placed.max(0),
            fish: now.fish.max(0),
        }
    }

    /// Отчёт бывает и за тихую смену. В мастерской и главе просто начинаем новый счёт.
    pub fn finish(&mut self, day: i64, now: Marks, bonus: i64, enabled: bool) -> Option<Report> {
        let counts = self.counts(now);
        self.reset(now);
        enabled.then_some(Report { day, counts, bonus })
    }
}

impl Report {
    pub fn title(&self) -> String {
        format!("День {} завершён", self.day)
    }

    pub fn reward(&self, net: i64) -> String {
        let mut words = Vec::new();
        if self.bonus > 0 {
            words.push(format!("За пережитую ночь +{} рыбки", self.bonus));
        }
        if net != 0 {
            words.push(format!("Хозяйство {net:+}"));
        }
        words.join("   ·   ")
    }

    fn work(&self) -> Vec<String> {
        let c = self.counts;
        [
            ("выкопано", c.mined),
            ("руды", c.ore),
            ("открыто клеток", c.explored),
            ("поставлено", c.placed),
            ("сделано", c.crafted),
            ("теней", c.kills),
        ]
        .into_iter()
        .filter(|&(_, n)| n > 0)
        .map(|(what, n)| format!("{what} {n}"))
        .collect()
    }

    /// В ленте пишем и награду за рассвет, если за день сделано что-то ещё.
    pub fn line(&self) -> String {
        let mut words = self.work();
        let fish = self.counts.fish;
        if words.is_empty() && fish <= self.bonus {
            return String::new();
        }
        if fish > 0 {
            words.insert(0, format!("рыбок +{fish}"));
        }
        format!("За день: {}.", words.join(" · "))
    }

    /// Карточка показывает бонус отдельно. Остальные факты убираем с конца,
    /// если экран невысокий. Лента при этом остаётся полной.
    pub fn facts(&self) -> Vec<String> {
        let mut words = self.work();
        if self.counts.fish > self.bonus {
            words.insert(0, format!("Рыбок за день +{}", self.counts.fish));
        }
        words
    }
}

pub fn goal(text: &str, have: i64, need: i64) -> String {
    if need > 1 && have < need {
        format!("Сегодня — {text}  {have}/{need}")
    } else if text.is_empty() {
        String::new()
    } else {
        format!("Сегодня — {text}")
    }
}

use super::GameWorld;
use alloc::collections::BTreeMap;

#[derive(Default)]
struct Income {
    // Кошелёк накапливает заработок до начала следующего шага. В день,
    // когда прозвучал рассвет, часть этого шага уже вошла во вчерашний итог.
    sum: i64,
    counted: i64,
    bonus: i64,
    report: Option<Report>,
}

#[derive(Default)]
pub(super) struct Log {
    shift: Shift,
    pub(super) placed: i64,
    income: BTreeMap<i64, Income>,
}

impl Log {
    /// Кошелёк со снимка или от прежнего мира ещё помнит доход прошлого хода.
    pub(super) fn start_income(&mut self, uid: i64, earned: i64) {
        if earned > 0 {
            self.income.entry(uid).or_default().counted = earned;
        }
    }

    pub(super) fn bonus(&mut self, uid: i64, amount: i32) {
        self.income.entry(uid).or_default().bonus = i64::from(amount);
    }

    pub(super) fn collect(&mut self, uid: i64, earned: i64) {
        if earned > 0 {
            let fish = self.income.entry(uid).or_default();
            fish.sum += (earned - fish.counted).max(0);
            fish.counted = 0;
        }
    }
}

impl GameWorld {
    fn marks(&self) -> Marks {
        Marks {
            mined: self.tally("stats_mined"),
            ore: self.tally("stats_ore"),
            crafted: self.tally("stats_crafted"),
            kills: self.tally("stats_kills"),
            explored: self.explored.iter().filter(|&&c| c == 1).count() as i64,
            placed: self.recap.placed,
            fish: 0,
        }
    }

    pub(super) fn start_day_recap(&mut self) {
        self.recap = Log::default();
        self.recap.shift.reset(self.marks());
        self.each_cat(|world| world.recap.start_income(world.uid, world.purse.earned));
    }

    pub(super) fn close_shift(&mut self) {
        let enabled = !self.is_workshop() && !self.is_story();
        let marks = if enabled {
            self.marks()
        } else {
            Marks::default()
        };
        let day = self.clock.day - 1;
        self.recap.placed = 0;
        let Some(common) = self.recap.shift.finish(day, marks, 0, enabled) else {
            self.recap.income.clear();
            return;
        };
        let mut previous = core::mem::take(&mut self.recap.income);
        self.each_cat(|world| {
            let earned = world.purse.earned;
            let old = previous.remove(&world.uid).unwrap_or_default();
            let fish = old.sum + (earned - old.counted).max(0);
            let report = Report {
                day,
                counts: Marks {
                    fish,
                    ..common.counts
                },
                bonus: old.bonus,
            };
            world.recap.income.insert(
                world.uid,
                Income {
                    counted: earned,
                    report: Some(report),
                    ..Income::default()
                },
            );
        });
    }

    /// Отчёт для того, чей сейчас ход. Награду уже выдал кошелёк.
    pub fn day_report(&self) -> Option<Report> {
        self.recap.income.get(&self.uid)?.report
    }
}
