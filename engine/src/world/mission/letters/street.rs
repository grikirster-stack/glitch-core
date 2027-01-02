//! Письмо из Города котиков: «Я построил домик тому, кто стучит. Не пришёл! Построил второй, третий… Так и вышел целый Город
//! котиков». Домики сменяются на участке, как картинки; ударил молотком — этот и строится. А гость ищет дверь со своим именем.

use super::{super::Mission, Role};
use crate::{
    campaign::Station::{self, *},
    knock::UNDER,
    math::{move_toward, Vec2},
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
};
use alloc::vec::Vec;

/// Сколько раз стучат молотком, чтобы домик встал, и сколько домиков на выбор.
pub(crate) const HITS: u8 = 3;
pub(crate) const SHAPES: u8 = 4;
/// Участки по порядку.
const PLOTS: [Station; 3] = [HouseOne, HouseTwo, HouseThree];
/// Молотком машут не чаще, а домики на пустом участке сменяются раз в столько секунд.
const SWING: f64 = 0.4;
const TURN: f64 = 1.2;
/// Доля суток на каждом этапе: строят с утра и до первых огней.
const HOURS: [f64; 3] = [0.34, 0.5, 0.625];
const PACE: f64 = 0.03;
/// Письмо начинается со стука, а потом стучат снизу каждый раз, как домик встал. Через столько секунд.
const FIRST: f64 = 1.4;
const KNOCKS: f64 = 1.1;
const LISTEN: f64 = 6.5;
const BLANK: &str = "А что написать? Имени-то я не знаю!";

/// Улица мастера.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Street {
    /// Какой домик на каком участке.
    houses: [u8; PLOTS.len()],
}

impl Default for Street {
    /// Письмо прервали и вошли снова: какие домики стояли, уже не узнать, но они разные.
    fn default() -> Self {
        Self { houses: [0, 1, 2] }
    }
}

/// Домик на участке, каким его видно сейчас.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct House {
    pub station: Station,
    pub shape: u8,
    /// Сколько раз по нему уже ударили и сколько секунд назад. Ноль — его ещё только выбирают.
    pub hits: u8,
    pub age: f64,
}

impl Street {
    /// Какой домик показать на пустом участке. Те, что уже стоят, не повторяются.
    fn offer(&self, plot: usize, time: f64) -> u8 {
        let built = &self.houses[..plot];
        let left: Vec<u8> = (0..SHAPES).filter(|shape| !built.contains(shape)).collect();
        left[(time / TURN) as usize % left.len()]
    }
}

impl Mission {
    /// Домики, которые сейчас видно: построенные, тот, что строят, и тот, который выбирают.
    pub fn houses(&self) -> Vec<House> {
        let (act, street) = (&self.act, &self.act.street);
        let plots = PLOTS.iter().enumerate();
        let houses = plots.filter_map(|(plot, &station)| {
            let is_last = self.found.last() == Some(&station);
            let (shape, hits, age) = if self.has(station) || !self.is_running() {
                let age = if is_last { act.time } else { f64::MAX };
                (street.houses[plot], HITS, age)
            } else if !self.is_open(station) {
                return None;
            } else if act.count > 0 {
                (street.houses[plot], act.count, act.time)
            } else {
                (street.offer(plot, act.time), 0, act.time)
            };
            Some(House {
                station,
                shape,
                hits,
                age,
            })
        });
        houses.collect()
    }

    /// Стучат под тем домиком, который только что построили: гость пришёл, а двери своей не нашёл.
    pub(super) fn street_source(&self) -> Option<Vec2> {
        let built = PLOTS.into_iter().rfind(|&station| self.has(station));
        let at = self.place(built.unwrap_or(HouseOne))?;
        Some(at.offset(0.0, 16.0 * f64::from(UNDER)))
    }

    /// Доля суток на этом этапе.
    pub(in crate::world::mission) fn street_hour(&self) -> f64 {
        HOURS[self.stage.min(HOURS.len() - 1)]
    }
}

impl GameWorld {
    /// Удар молотком: домик подрастает, а с третьего раза стоит целиком.
    pub(super) fn hammer(&mut self, station: Station) {
        let Some(plot) = PLOTS.iter().position(|&own| own == station) else {
            return;
        };
        let Some(mission) = &mut self.mission else {
            return;
        };
        let act = &mut mission.act;
        if act.count > 0 && act.time < SWING {
            return;
        } else if act.count == 0 {
            act.street.houses[plot] = act.street.offer(plot, act.time);
        }
        act.count += 1;
        act.time = 0.0;
        let (count, at) = (act.count, mission.place(station));
        let (sound, pitch) = if count < HITS {
            (Sound::Place, 0.9 + 0.1 * f64::from(count))
        } else {
            (Sound::PlaceMachine, 1.1)
        };
        if let Some(at) = at {
            self.hear_from(at, sound, -4.0, pitch);
        }
        if count >= HITS {
            self.complete(station);
            self.wait_for_knock(KNOCKS);
        }
    }

    pub(super) fn hang_plate(&mut self) {
        self.hear(Sound::Place, -4.0, 1.4);
        self.complete(Plate);
        self.wait_for_knock(KNOCKS);
        if let Some(mission) = &mut self.mission {
            mission.act.say(Role::Author, BLANK, 0.8);
        }
    }

    pub(super) fn tend_street(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let (hour, act) = (mission.street_hour(), &mission.act);
        let is_over = mission.is_open(Hush) && act.is_silent() && act.time >= LISTEN;
        let has_begun = mission.stage > 0 || mission.has(HouseOne) || act.since > FIRST + STEP;
        let starts = !has_begun && act.since > FIRST;
        let time = &mut self.clock.time;
        *time = move_toward(*time, hour, PACE * STEP);
        self.light_stage([]);
        if starts {
            self.knock_from_below();
        } else if is_over {
            self.complete(Hush);
        }
    }
}
