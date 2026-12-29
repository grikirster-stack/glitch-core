//! На что уходят лишние рыбки из копилок: учёба работников (`Workers.teach` из scripts/world/workers.gd)
//! и праздник двора (scripts/world/yard_feast.gd). Покупают их строкой доски хозяйства.

use super::{board::Deal, Cell, GameWorld, Worker, Workplace};
use crate::{
    body::center,
    catalog::balance::{WORKER_PAY, WORKER_SKILL_PRICE, WORKER_SKILL_SPEED, YARD_FEAST_PRICE},
    math::round,
    sort::sort_custom,
    sound::Sound,
    state::State,
    world::{Memo, STEP},
};
use alloc::{format, string::String, vec::Vec};

/// Сколько раз за игру напомнить, что рыбок хватает на учёбу и на праздник двора.
const TIPS: u8 = 3;
/// Ракет в первом празднике. С каждым следующим на одну больше, до стольких.
const SHOTS: [i64; 2] = [5, 15];
/// Секунд между ракетами.
const GAP: f64 = 0.45;

/// Напоминание: сколько раз прозвучало и в какую смену в последний раз.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Tip {
    said: u8,
    day: Option<i64>,
}

/// Праздник двора, пока он идёт: ракеты взлетают по одной над рабочими местами по кругу.
#[derive(Clone, Debug, PartialEq, State)]
pub(in crate::world) struct Feast {
    places: Vec<Cell>,
    /// Его ведёт первая копилка: снимут её — салют кончится.
    pail: Cell,
    shot: i64,
    shots: i64,
    /// Сколько секунд прошло после прошлой ракеты. `None` — пора пускать следующую.
    rest: Option<f64>,
}

impl Tip {
    fn is_over(&self, day: i64) -> bool {
        self.said >= TIPS || self.day == Some(day)
    }

    fn say(&mut self, day: i64) {
        self.said += 1;
        self.day = Some(day);
    }
}

impl GameWorld {
    /// Рыбок на рассвете: по одной каждому работнику хозяина, и сторожам тоже.
    pub(super) fn wages(&self, owner: Option<i64>) -> i32 {
        let hired =
            |(_, place): &(usize, &Workplace)| place.worker.is_some() && place.owner == owner;
        self.places().filter(hired).count() as i32 * WORKER_PAY
    }

    /// Работники котика и номера их мест.
    fn crew(&self) -> impl Iterator<Item = (usize, Worker)> + '_ {
        let ours = self
            .places()
            .filter(|(_, place)| place.owner == Some(self.uid));
        ours.filter_map(|(i, place)| Some((i, place.worker?)))
    }

    /// Кого учить следующим: у кого звёзд меньше, а при равенстве — чей номер имени меньше. Сторож не
    /// учится: он ходит дозором, а не за грузом.
    pub(super) fn pupil(&self) -> Option<Worker> {
        let learns = |(i, worker): &(usize, Worker)| self.joins_pool(*i) && !worker.is_master();
        let pupils = self.crew().filter(learns).map(|(_, worker)| worker);
        pupils.min_by_key(|worker| (worker.stars, worker.name))
    }

    /// Работник взял рыбку, а в копилках ещё много: сказать хозяину, на что их потратить. Учёба важнее,
    /// праздник — когда звезда есть хоть у одного.
    pub(super) fn tip_school(&mut self, i: usize) {
        if self.place(i).owner != Some(self.uid) {
            return;
        }
        let day = self.clock.day;
        let have = self.treasury(Some(self.uid));
        let spare = have - self.wages(Some(self.uid)) * 3;
        let is_feast = self.has_taught();
        let (is_known, price, what) = if is_feast {
            let is_known = self.feasts() > 0;
            (is_known, YARD_FEAST_PRICE, "Устрой праздник двора")
        } else {
            let is_known = self.pupil().is_none();
            (is_known, WORKER_SKILL_PRICE[0], "Научи работника")
        };
        let tip = if is_feast {
            &mut self.lessons.farm.feast
        } else {
            &mut self.lessons.farm.school
        };
        if is_known || tip.is_over(day) || spare < price {
            return;
        }
        tip.say(day);
        self.said.push(format!(
            "В копилках накопилось рыбок: {have}. {what} — журнал, вкладка «Хозяйство»."
        ));
    }

    /// Учён ли хоть один работник.
    pub(super) fn has_taught(&self) -> bool {
        self.crew().any(|(_, worker)| worker.stars > 0)
    }

    /// Сколько праздников уже было.
    pub(super) fn feasts(&self) -> i64 {
        self.household(self.uid).map_or(0, |farm| farm.feasts)
    }

    /// Был ли праздник сегодня: он раз в смену.
    pub(super) fn has_feasted(&self) -> bool {
        let farm = self.household(self.uid);
        farm.is_some_and(|farm| farm.feast_day == self.clock.day)
    }

    // ------------------------------------------------------------------ ПОКУПКА

    /// Нажали строку-кнопку доски. Возвращает, вышло ли и что сказать: о делах ярмарки, когда всё вышло, говорит
    /// сама доска, только при налёте нужно ещё сказать, сколько ждать. `None` — такого работника уже нет или эта звезда у него есть.
    pub fn make_deal(&mut self, deal: Deal) -> Option<Result<String, String>> {
        match deal {
            Deal::Lesson { name, stars } => self.teach(name, stars),
            Deal::Feast => self.hold_feast(),
            Deal::Fair(act) => {
                let done = self.attend_fair(act).map(String::from);
                Some(done.map_err(Into::into))
            }
        }
    }

    /// Заплатить из копилок хозяина, начиная с полной. На рассвет каждому работнику рыбка остаётся.
    fn pay_all(&mut self, price: i32) -> Result<(), [i32; 2]> {
        let need = price + self.wages(Some(self.uid));
        let have = self.treasury(Some(self.uid));
        if have < need {
            return Err([have, need]);
        }
        let pails = self.pails(Some(self.uid));
        let mut pails: Vec<(i32, usize)> = pails.map(|(n, pail)| (pail.fish, n)).collect();
        sort_custom(&mut pails, |(a, _), (b, _)| a > b);
        let mut left = price;
        for (fish, n) in pails {
            let part = left.min(fish);
            if part > 0 && self.pail_mut(n).is_some_and(|pail| pail.take(part)) {
                left -= part;
            }
        }
        Ok(())
    }

    fn teach(&mut self, name: u8, stars: u8) -> Option<Result<String, String>> {
        let learns = |&(i, worker): &(usize, Worker)| {
            worker.name == name
                && worker.stars + 1 == stars
                && !worker.is_master()
                && self.joins_pool(i)
        };
        let (i, worker) = self.crew().find(learns)?;
        let price = WORKER_SKILL_PRICE[usize::from(worker.stars)];
        if let Err([have, need]) = self.pay_all(price) {
            return Some(Err(format!(
                "На учёбу мало рыбок: в копилках {have}, а нужно {need} — вместе с зарплатой на рассвете."
            )));
        }
        let worker = Worker { stars, ..worker };
        let place = self.place_mut(i);
        (place.worker, place.joy) = (Some(worker), 1.6);
        self.hear_place(i, Sound::Coin, -6., 1.2);
        self.jot(Memo::Taught(name));
        let (who, faster) = (worker.nick(), lesson_gain(stars));
        Some(Ok(if worker.is_master() {
            format!(
                "{who} теперь мастер ★★★: ходка быстрее на {faster} %, а ночью под белым лучом он \
                 работает даром."
            )
        } else {
            let stars = "★".repeat(stars.into());
            format!("{who} выучился {stars}: ходка быстрее на {faster} %.")
        }))
    }

    fn hold_feast(&mut self) -> Option<Result<String, String>> {
        let places = self.crew().map(|(i, _)| self.buildings[i].cell);
        let places: Vec<Cell> = places.collect();
        if places.is_empty() {
            return None;
        } else if self.has_feasted() {
            let words = "Праздник сегодня уже был. Следующий — на рассвете.";
            return Some(Err(words.into()));
        }
        if let Err([have, need]) = self.pay_all(YARD_FEAST_PRICE) {
            return Some(Err(format!(
                "На праздник мало рыбок: в копилках {have}, а нужно {need} — вместе с зарплатой на \
                 рассвете."
            )));
        }
        let day = self.clock.day;
        let held = self.household_mut(self.uid).celebrate(day);
        let [few, many] = SHOTS;
        let pail = self.pails(Some(self.uid)).next();
        self.feast = pail.map(|(n, _)| Feast {
            places,
            pail: self.buildings[n].cell,
            shot: 0,
            shots: (few - 1 + held).clamp(few, many),
            rest: None,
        });
        let nick = self.sower.nick.as_str();
        if !nick.is_empty() {
            self.tell_friends(&format!("Праздник двора у котика {nick} — смотри, салют!"));
        }
        self.jot(Memo::Feast);
        Some(Ok(format!(
            "Праздник двора! Над крышами салют, котики поют. Праздников уже: {held}."
        )))
    }

    // ------------------------------------------------------------------ САЛЮТ

    /// Шаг праздника: пускать ракеты, пока не кончатся.
    pub(in crate::world) fn run_feast(&mut self) {
        let Some(mut feast) = self.feast.take() else {
            return;
        };
        let pail = self.building_at(feast.pail);
        if pail.is_none_or(|n| self.pail(n).is_none()) {
            return;
        }
        let mut left = STEP;
        while left > 0. {
            match feast.rest {
                None if feast.shot >= feast.shots => return,
                None => {
                    self.fire_salute(&feast);
                    (feast.shot, feast.rest) = (feast.shot + 1, Some(0.));
                }
                Some(passed) => {
                    let passed = passed + left;
                    left = passed - GAP;
                    feast.rest = (left < 0.).then_some(passed);
                }
            }
        }
        self.feast = Some(feast);
    }

    /// Ракета над следующим местом. С каждой третьей котики радуются.
    fn fire_salute(&mut self, feast: &Feast) {
        let places = feast
            .places
            .iter()
            .filter_map(|&cell| self.building_at(cell));
        let places: Vec<usize> = places.filter(|&i| self.workplace(i).is_some()).collect();
        if places.is_empty() {
            return;
        }
        let shot = feast.shot;
        let Cell { x, y } = self.buildings[places[shot as usize % places.len()]].cell;
        let look = self.clock.day * 7 + shot * 5;
        self.firework(center((x, y)), look, 0.9 + 0.04 * (shot % 5) as f64);
        if shot % 3 != 0 {
            return;
        }
        for (turn, i) in places.into_iter().enumerate() {
            self.place_mut(i).joy = 1.6;
            if turn < 3 {
                self.hear_place(i, Sound::CatMeow, -10., 1.1 + 0.15 * turn as f64);
            }
        }
    }
}

/// На сколько процентов быстрее ходка с такой звездой.
pub(super) fn lesson_gain(stars: u8) -> i32 {
    round(WORKER_SKILL_SPEED * 100. * f64::from(stars))
}
