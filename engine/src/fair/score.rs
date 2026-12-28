//! Очки смены. С каждого дела в зачёт идёт не больше [`INCOME_CAP`] рыбок, из них вычитают зарплаты, а то,
//! что осталось, стоит по три очка за рыбку. Сверху — бонус выбранного дела и автоматики. Цены и выплаты от
//! ярмарки не меняются.

use crate::state::State;
use alloc::vec::Vec;
use core::cmp::Ordering;

/// Место двора — средний счёт за столько смен. Вражда идёт не дольше.
pub const WINDOW: usize = 3;
pub const INCOME_CAP: i32 = 6;
pub const POINTS_PER_FISH: i32 = 3;
/// С такой выручки выбранного дела дают бонус.
pub const FOCUS_MIN: i32 = 3;
pub const FOCUS_POINTS: i32 = 6;
/// Двор работает сам (ADR-036): столько раз за смену датчик или луч отдал ему приказ. Стоит это как одна
/// рыбка: строить схемы приятно, но не обязательно.
pub const LIGHT_NEED: i32 = 2;
pub const LIGHT_POINTS: i32 = 3;
pub const MAX_POINTS: i32 = 3 * INCOME_CAP * POINTS_PER_FISH + FOCUS_POINTS + LIGHT_POINTS;

/// Дело двора.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Lane {
    Pond,
    Stall,
    Mail,
}

/// Какими делами двор может заработать ещё.
pub type Lanes = [bool; 3];
pub const ALL_LANES: Lanes = [true; 3];

impl Lane {
    pub const ALL: [Self; 3] = [Self::Pond, Self::Stall, Self::Mail];

    /// Следующее по кругу.
    fn after(self) -> Self {
        match self {
            Self::Pond => Self::Stall,
            Self::Stall => Self::Mail,
            Self::Mail => Self::Pond,
        }
    }
}

/// Книга смены.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Cash {
    /// Сколько рыбок принесло каждое дело.
    pub income: [i32; 3],
    /// Сколько ушло работникам.
    pub wages: i32,
    /// Сколько раз автоматика сработала сама.
    pub light: i32,
}

/// Смета смены: прогноз в журнале и итог на рассвете считают по ней.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Tally {
    pub gross: i32,
    pub net: i32,
    /// Сколько рыбок пошло в зачёт до зарплат.
    pub counted: i32,
    pub bonus: i32,
    pub light: i32,
    pub score: i32,
    /// Сколько рыбок не хватает до бонуса выбранному делу. `None` — столько оно в зачёт уже не даст:
    /// зарплаты покроет только другое.
    pub more: Option<i32>,
}

/// Закрытая смена: очки и дело, за которое дали бонус.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Shift {
    pub score: i32,
    pub lane: Option<Lane>,
}

/// Сколько рыбок и с каких дел ещё нужно двору.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Plan {
    /// `None` — открытыми делами столько не набрать.
    pub added: Option<[i32; 3]>,
    /// Очков станет поровну, и раунд решит дело.
    pub tie: bool,
    /// Столько рыбок уже привезла ракета, осталось забрать их из ящика.
    pub mail: i32,
}

impl Cash {
    /// Очки за автоматику, если смена выйдет в плюс.
    pub fn light_points(&self) -> i32 {
        if self.light >= LIGHT_NEED {
            LIGHT_POINTS
        } else {
            0
        }
    }

    pub fn tally(&self, focus: Lane) -> Tally {
        let gross: i32 = self.income.iter().sum();
        let counted: i32 = self.income.iter().map(|&fish| fish.min(INCOME_CAP)).sum();
        let left = counted - self.wages;
        let own = self.income[focus as usize];
        let bonus = if left > 0 && own >= FOCUS_MIN {
            FOCUS_POINTS
        } else {
            0
        };
        let light = if left > 0 { self.light_points() } else { 0 };
        let more = (FOCUS_MIN - own).max(1 - left).max(0);
        Tally {
            gross,
            net: gross - self.wages,
            counted,
            bonus,
            light,
            score: left.max(0) * POINTS_PER_FISH + bonus + light,
            more: Some(more).filter(|&more| more <= (INCOME_CAP - own).max(0)),
        }
    }

    pub fn points(&self, focus: Lane) -> i32 {
        self.tally(focus).score
    }

    /// Чем кончилась бы смена, закройся она сейчас.
    pub fn shift(&self, focus: Lane) -> Shift {
        let Tally { score, bonus, .. } = self.tally(focus);
        Shift {
            score,
            lane: Some(focus).filter(|_| bonus > 0),
        }
    }

    fn with(mut self, added: [i32; 3]) -> Self {
        for (income, more) in self.income.iter_mut().zip(added) {
            *income += more;
        }
        self
    }

    /// Наименьшая прибавка, с которой смена наберёт `goal` очков. Зарплаты уже известны, а полученное с
    /// закрытого дела остаётся в зачёте (`catchup_plan`).
    pub fn plan(&self, focus: Lane, goal: i32, open: Lanes) -> Option<[i32; 3]> {
        if self.points(focus) >= goal {
            return Some([0; 3]);
        }
        let counted = self.income.map(|fish| fish.min(INCOME_CAP));
        let room = Lane::ALL.map(|lane| match open[lane as usize] {
            true => INCOME_CAP - counted[lane as usize],
            false => 0,
        });
        let surplus = counted.iter().sum::<i32>() - self.wages;
        // Автоматика очки уже заработала, но дают их, как и бонус дела, только смене в плюсе.
        let need = goal - self.light_points();
        let own = focus as usize;
        let plain = fish_for(need) - surplus;
        let to_bonus = (FOCUS_MIN - self.income[own]).max(0);
        let with_bonus = (fish_for(need - FOCUS_POINTS) - surplus).max(to_bonus);
        let by_bonus = to_bonus <= room[own] && with_bonus <= plain;
        let best = if by_bonus { with_bonus } else { plain };
        if best > room.iter().sum() {
            return None;
        }
        let mut added = [0; 3];
        if by_bonus {
            added[own] = to_bonus;
        }
        // Сначала выбранное дело, за ним то, что уже приносит больше: все цепочки сразу не расширяют.
        let (mut second, mut third) = (focus.after(), focus.after().after());
        if self.income[third as usize] > self.income[second as usize] {
            (second, third) = (third, second);
        }
        let mut left = best - added[own];
        for lane in [focus, second, third].map(|lane| lane as usize) {
            let more = left.min(room[lane] - added[lane]);
            added[lane] += more;
            left -= more;
        }
        Some(added)
    }

    /// Наименьшая прибавка, чтобы взять раунд у прошлой смены соперника. `hold` — хватит и ничьей. Когда
    /// прибавки равны, лучше выиграть по очкам: дело соперник может и сменить (`round_plan`).
    pub fn round_plan(&self, focus: Lane, rival: Shift, open: Lanes, hold: bool) -> Plan {
        let by = |added| Plan {
            added,
            ..Plan::default()
        };
        if hold {
            let Some(added) = self.plan(focus, rival.score, open) else {
                return Plan::default();
            };
            let ours = self.with(added).shift(focus);
            let result = ours.compare(rival);
            if result.is_ge() {
                return Plan {
                    tie: result.is_gt() && ours.score == rival.score,
                    ..by(Some(added))
                };
            }
            // Очков поровну, а дело проигрывает. Следующая рыбка в зачёт уже выигрывает по очкам.
        }
        let strict = self.plan(focus, rival.score + 1, open);
        let even = Shift {
            score: rival.score,
            lane: Some(focus),
        };
        let missing = (FOCUS_MIN - self.income[focus as usize]).max(0);
        if !even.compare(rival).is_gt() || missing > 0 && !open[focus as usize] {
            return by(strict);
        }
        // Чтобы решило дело, нужны и его выручка, и смена в плюсе.
        let mut to_bonus = [0; 3];
        to_bonus[focus as usize] = missing;
        let goal = rival.score.max(FOCUS_POINTS + POINTS_PER_FISH);
        let tie = self.with(to_bonus).plan(focus, goal, open);
        let tie = tie.map(|added| [0, 1, 2].map(|lane| added[lane] + to_bonus[lane]));
        let sum = |added: [i32; 3]| added.iter().sum::<i32>();
        match (tie, strict) {
            (Some(tie), strict) if strict.is_none_or(|strict| sum(tie) < sum(strict)) => Plan {
                tie: true,
                ..by(Some(tie))
            },
            _ => by(strict),
        }
    }

    /// То же, если сначала забрать рыбок, которые уже привезла ракета: столько их ждёт в ящике
    /// (`round_plan_with_mail`).
    pub fn round_plan_with_mail(
        &self,
        focus: Lane,
        rival: Shift,
        open: Lanes,
        hold: bool,
        waiting: i32,
    ) -> Plan {
        let plan = self.round_plan(focus, rival, open, hold);
        let mail = waiting.min((INCOME_CAP - self.income[Lane::Mail as usize]).max(0));
        if mail <= 0 || plan.added == Some([0; 3]) {
            return plan;
        }
        let after = self.with([0, 0, mail]);
        let after = after.round_plan(focus, rival, open, hold);
        let sum = |added: [i32; 3]| added.iter().sum::<i32>();
        let is_better = after.added.is_some_and(|added| {
            let known = plan.added.map(sum);
            known.is_none_or(|known| sum(added) < known)
        });
        if is_better {
            Plan { mail, ..after }
        } else {
            plan
        }
    }
}

impl Shift {
    /// Кто взял раунд. Очков поровну — решают дела: пруд побеждает прилавок, прилавок — почту, почта — пруд.
    /// Пустая смена и смена без бонуса ничего не решают (`compare`).
    pub fn compare(self, rival: Self) -> Ordering {
        let by_lane = || match (self.lane, rival.lane) {
            (Some(ours), Some(theirs)) if self.score != 0 && ours != theirs => {
                if ours.after() == theirs {
                    Ordering::Greater
                } else {
                    Ordering::Less
                }
            }
            _ => Ordering::Equal,
        };
        self.score.cmp(&rival.score).then_with(by_lane)
    }
}

/// Сколько рыбок сверх зарплат дают столько очков. Хотя бы одна: смена без остатка очков не даёт.
fn fish_for(points: i32) -> i32 {
    let fish = (points + POINTS_PER_FISH - 1).div_euclid(POINTS_PER_FISH);
    fish.max(1)
}

/// Средний счёт за последние смены.
pub fn rating(history: &[i32]) -> i32 {
    let count = history.len().max(1) as i32;
    (2 * history.iter().sum::<i32>() + count) / (2 * count)
}

/// Последние смены вместе с этой.
pub fn with_shift(history: &[i32], score: i32) -> Vec<i32> {
    let from = (history.len() + 1).saturating_sub(WINDOW);
    let kept = history[from..].iter().copied();
    kept.chain([score]).collect()
}

/// Сколько очков нужно за эту смену, чтобы обогнать двор с таким средним счётом. Ровно столько же места не
/// поднимет.
pub fn shift_goal(history: &[i32], rival: i32) -> i32 {
    let window = with_shift(history, 0);
    let count = window.len() as i32;
    ((rival + 1) * count - count / 2 - window.iter().sum::<i32>()).max(0)
}

/// Лучшая смена. Ноль — смен ещё не было.
pub fn best_shift(history: &[i32]) -> i32 {
    history.iter().copied().max().unwrap_or(0)
}

/// Была бы вражда с таким соседом тренировкой: двор уже перерос одно дело, и даже лучшая из последних смен
/// соседа меньше трёх четвертей его среднего счёта. По одной-двум сменам о силе не судят (`drill_with`).
pub fn is_drill(ours: &[i32], shifts: usize, best: i32) -> bool {
    /// Одно дело на потолке, с бонусом и без зарплат.
    const GROWN: i32 = INCOME_CAP * POINTS_PER_FISH + FOCUS_POINTS;
    let score = rating(ours);
    ours.len() >= WINDOW && shifts >= WINDOW && score > GROWN && best * 4 < score * 3
}
