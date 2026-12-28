//! «В счёт идёт первый раз» (scripts/world/fair_first.gd). Одиночная игра хранит несколько прошлых рассветов, и
//! проигранный раунд можно было загрузить и сыграть заново. Поэтому профиль помнит, чем закрылась каждая
//! смена мира, и повторная закрывается теми же очками. Смена, которую не доиграли до рассвета, в память не
//! попала и считается как обычно.

use super::GameWorld;
use crate::{
    fair::{Lane, Shift},
    godot::{Dictionary, Variant},
    state::State,
};
use alloc::{format, string::String, vec::Vec};

/// Больше за смену не бывает: число крупнее — мусор в файле.
const SCORE_MOST: i64 = 99;
/// Сколько последних смен мира и сколько миров помнит профиль.
const DAYS: usize = 40;
const WORLDS: usize = 8;
/// Как в файле пишут двор, который ту смену не закрыл, и смену без бонуса.
const NONE: i64 = -1;
const NO_LANE: i64 = 3;

/// Чем закрылась смена у игрока, Снежка и Ириски. `None` — двор её не закрывал.
pub type FirstRun = [Option<Shift>; 3];

/// Смены всех миров, давние миры первыми.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct FirstRuns {
    worlds: Vec<(String, Vec<(i64, FirstRun)>)>,
    /// Память пополнилась, пора записать профиль.
    pub is_new: bool,
}

fn read_run(row: &Variant) -> Option<FirstRun> {
    let row = <&[Variant; 6]>::try_from(row.as_array()?).ok()?;
    let mut run = [None; 3];
    for (shift, pair) in run.iter_mut().zip(row.chunks(2)) {
        let [Variant::Int(score @ NONE..=SCORE_MOST), Variant::Int(lane @ 0..=NO_LANE)] = *pair
        else {
            return None;
        };
        *shift = (score != NONE).then_some(Shift {
            score: score as i32,
            lane: Lane::ALL.get(lane as usize).copied(),
        });
    }
    run[0].map(|_| run)
}

fn save_run(run: &FirstRun) -> Variant {
    let numbers = run.iter().flat_map(|shift| match shift {
        Some(shift) => [
            i64::from(shift.score),
            shift.lane.map_or(NO_LANE, |lane| lane as i64),
        ],
        None => [NONE, NO_LANE],
    });
    numbers.collect()
}

impl FirstRuns {
    /// Память из профиля: миры и порядок, в котором в них играли. Мира в списке нет — он и есть самый давний.
    pub fn read(worlds: Option<&Variant>, recent: Option<&Variant>) -> Self {
        let recent = recent.and_then(Variant::as_array).unwrap_or_default();
        let place = |key: &str| recent.iter().position(|known| known.as_str() == Some(key));
        let worlds = worlds.and_then(Variant::as_dictionary);
        let worlds = worlds.map_or(&[][..], |worlds| &worlds.0).iter();
        let mut worlds: Vec<_> = worlds
            .filter_map(|(key, days)| {
                let key = key.as_str()?;
                let days = days.as_dictionary()?.0.iter();
                let mut days: Vec<_> = days
                    .filter_map(|(day, run)| match day {
                        Variant::Int(day) => Some((*day, read_run(run)?)),
                        _ => None,
                    })
                    .collect();
                days.sort_unstable_by_key(|&(day, _)| day);
                Some((String::from(key), days))
            })
            .collect();
        worlds.sort_by_key(|(key, _)| place(key));
        Self {
            worlds,
            is_new: false,
        }
    }

    /// Миры и их порядок для профиля.
    pub fn save(&self) -> [Variant; 2] {
        let worlds = self.worlds.iter().map(|(key, days)| {
            let days = days.iter().map(|(day, run)| ((*day).into(), save_run(run)));
            let days = Variant::Dictionary(Dictionary(days.collect()));
            (key.as_str().into(), days)
        });
        let worlds = Variant::Dictionary(Dictionary(worlds.collect()));
        let recent = self.worlds.iter().map(|(key, _)| key.as_str());
        [worlds, recent.collect()]
    }

    fn recall(&self, key: &str, day: i64) -> Option<FirstRun> {
        let (_, days) = self.worlds.iter().find(|(known, _)| known == key)?;
        let (_, run) = days.iter().find(|&&(known, _)| known == day)?;
        Some(*run)
    }

    /// Записать смену. Уже записанная не меняется.
    fn keep(&mut self, key: String, day: i64, run: FirstRun) {
        if self.recall(&key, day).is_some() {
            return;
        }
        let known = self.worlds.iter().position(|(known, _)| *known == key);
        let mut days = known.map_or(Vec::new(), |i| self.worlds.remove(i).1);
        let place = days.partition_point(|&(known, _)| known < day);
        days.insert(place, (day, run));
        days.drain(..days.len().saturating_sub(DAYS));
        self.worlds.push((key, days));
        self.worlds
            .drain(..self.worlds.len().saturating_sub(WORLDS));
        self.is_new = true;
    }
}

impl GameWorld {
    /// Помнит ли профиль смены этого мира. Общий мир хранит его хозяин, а карту из мастерской каждый раз
    /// начинают с первого дня.
    fn remembers_shifts(&self) -> bool {
        !self.is_open_to_friends() && !self.is_workshop() && !self.is_drawn() && !self.on_paper
    }

    /// Один мир — один ключ, как у рыбок: копия файла делит память с оригиналом.
    fn shift_key(&self) -> String {
        let land = &self.land;
        format!("{}_{}_{}", self.run(), land.seed, land.biome.id())
    }

    /// Чем уже закрывалась смена, которая идёт сейчас. `None` — играем её впервые (`first_run`).
    pub fn first_run(&self) -> Option<FirstRun> {
        let is_on = !self.fair.is_empty() && self.has_fair() && self.remembers_shifts();
        let day = self.fair.day + 1;
        is_on.then(|| self.fair.first.recall(&self.shift_key(), day))?
    }

    /// Запомнить, чем закрылась смена на рассвете этого дня. Двор игрока её не закрыл — помнить нечего.
    pub(super) fn keep_first_run(&mut self, day: i64, run: FirstRun) {
        if self.remembers_shifts() && run[0].is_some() {
            let key = self.shift_key();
            self.fair.first.keep(key, day, run);
        }
    }

    /// Мир загружен, а сегодняшнюю смену здесь уже доигрывали: скажем сразу, а не на рассвете
    /// (`tell_first_run`).
    pub fn fair_reminder(&self) -> Option<String> {
        let yard = self.my_yard().filter(|yard| yard.is_ready)?;
        let [own, ..] = self.first_run()?;
        let score = own?.score;
        (!yard.is_neighbor()).then(|| super::words::will_repeat(score))
    }
}
