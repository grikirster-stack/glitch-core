//! Работа сама находит работника (scripts/world/workers.gd): кто куда уходит, когда на своём месте
//! делать нечего, и как нанимается расколдованный котик.

use super::{
    walk, words, Cell, Duty, GameWorld, Household, Variant, Worker, Workplace, NAMES, SELF,
};
use crate::{
    body::{cell_of, center, TILE},
    catalog::{
        balance::{
            WORKERS_PER_HERO, WORKERS_PER_WORLD, WORKER_FAIR_WAIT, WORKER_HIRE_CELLS, WORKER_PAY,
            WORKER_SKILL_PRICE, WORKER_SWITCH_CELLS, WORKER_WALK_WEIGHT, WORKER_WATCH,
            YARD_FEAST_PRICE,
        },
        Machine as Kind,
    },
    godot::Dictionary,
    math::Vec2,
    sound::Sound,
    world::{Omen, Work},
};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

/// Сколько раз за игру напомнить, что рыбок хватает на учёбу и на праздник двора.
const TIPS: u8 = 3;
/// Не дальше этого места от себя работник не ищет: важнее нехватки дела только расстояние.
const NO_WORK: i32 = 1000;

/// Что хозяйство помнит о работниках без места и о чём уже сказало хозяину.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Crew {
    /// Работники снятых мест, которым некуда было перейти: хозяин и очередь.
    waiting: Vec<(i64, Vec<Worker>)>,
    taught_jobs: bool,
    pub(super) taught_night: bool,
    pub(super) taught_rod: bool,
    /// Прилавок: первый день, зов хозяина и куда продавец кладёт выручку.
    pub(super) taught_stall: bool,
    pub(super) taught_wait: bool,
    pub(super) taught_till: bool,
    school: Tip,
    feast: Tip,
    /// Сколько котиков расколдовано за эту игру.
    pub freed: i64,
}

/// Напоминание: сколько раз прозвучало и в какую смену в последний раз.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Tip {
    said: u8,
    day: Option<i64>,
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

impl Crew {
    /// Очереди из раздела игры. В старых файлах у хозяина одна запись, а не список.
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let rows = saved.as_dictionary().map(|queues| &queues.0[..]);
        let waiting = rows.unwrap_or_default().iter().filter_map(|(uid, queue)| {
            let queue = queue.as_array()?;
            let single = queue.first().is_some_and(|first| first.as_int().is_some());
            let rows = if single {
                vec![queue]
            } else {
                queue.iter().filter_map(Variant::as_array).collect()
            };
            let read = |row: &[Variant]| {
                let number = |i: usize| row.get(i).and_then(Variant::as_int);
                Some(Worker::new(number(0)?, number(1)?, number(2).unwrap_or(0)))
            };
            let workers: Vec<Worker> = rows.into_iter().filter_map(read).collect();
            Some((uid.as_int()?, workers)).filter(|(_, workers)| !workers.is_empty())
        });
        Self {
            waiting: waiting.collect(),
            ..Self::default()
        }
    }

    pub(in crate::world) fn save(&self) -> Variant {
        let row = |worker: &Worker| {
            let stars = (worker.stars > 0).then_some(i64::from(worker.stars));
            let numbers = [i64::from(worker.name), worker.paid]
                .into_iter()
                .chain(stars);
            Variant::from_iter(numbers)
        };
        let queue = |(uid, workers): &(i64, Vec<Worker>)| {
            let rows: Vec<Variant> = workers.iter().map(row).collect();
            ((*uid).into(), rows.into())
        };
        Variant::Dictionary(Dictionary(self.waiting.iter().map(queue).collect()))
    }

    /// Котики без места остались в прежнем краю, а чему хозяина уже научили и скольких он
    /// расколдовал, помнит вся игра.
    pub(in crate::world) fn remember(&mut self, old: &Self) {
        *self = Self {
            waiting: core::mem::take(&mut self.waiting),
            ..old.clone()
        };
    }

    fn queue(&self, owner: i64) -> &[Worker] {
        let found = self.waiting.iter().find(|(uid, _)| *uid == owner);
        found.map_or(&[], |(_, workers)| workers)
    }

    fn push(&mut self, owner: i64, worker: Worker) {
        match self.waiting.iter_mut().find(|(uid, _)| *uid == owner) {
            Some((_, workers)) => workers.push(worker),
            None => self.waiting.push((owner, vec![worker])),
        }
    }

    fn pop(&mut self, owner: i64) -> Option<Worker> {
        let queue = self.waiting.iter().position(|(uid, _)| *uid == owner)?;
        let workers = &mut self.waiting[queue].1;
        let first = (!workers.is_empty()).then(|| workers.remove(0));
        if workers.is_empty() {
            self.waiting.remove(queue);
        }
        first
    }
}

impl GameWorld {
    /// Все рабочие места мира.
    pub(super) fn places(&self) -> impl Iterator<Item = (usize, &Workplace)> {
        let built = self.buildings.iter().enumerate();
        built.filter_map(|(i, building)| match &building.work {
            Work::Place(place) => Some((i, &**place)),
            _ => None,
        })
    }

    pub(super) fn worker_name(&self, i: usize) -> &'static str {
        let name = self.place(i).worker.map_or(0, |worker| worker.name);
        words::NAMES[usize::from(name)]
    }

    /// Ходит ли работник туда, где есть дело. Сторож поста не бросает.
    pub(super) fn joins_pool(&self, i: usize) -> bool {
        self.buildings[i].kind != Kind::Guard
    }

    /// Сколько работников у хозяина ходит за делом.
    pub(super) fn pool_size(&self, owner: Option<i64>) -> i32 {
        let ours = |(i, place): &(usize, &Workplace)| {
            place.worker.is_some() && place.owner == owner && self.joins_pool(*i)
        };
        let count = self.places().filter(ours).count();
        owner.map_or(0, |_| count as i32)
    }

    /// Сколько клеток между местами: по сторонам и по дальней из осей.
    fn gap(&self, a: usize, b: usize) -> (i32, i32) {
        let (a, b) = (self.buildings[a].cell, self.buildings[b].cell);
        let (dx, dy) = ((a.x - b.x).abs(), (a.y - b.y).abs());
        (dx + dy, dx.max(dy))
    }

    fn is_near(&self, a: usize, b: usize) -> bool {
        self.gap(a, b).1 <= WORKER_SWITCH_CELLS
    }

    /// Свободные места того же хозяина, куда может уйти работник: в зоне копилок и не слишком
    /// далеко.
    fn open_places(&self, from: usize) -> Vec<usize> {
        let owner = self.place(from).owner;
        let open = |(i, place): &(usize, &Workplace)| {
            *i != from
                && place.worker.is_none()
                && place.owner == owner
                && self.joins_pool(*i)
                && place.is_hiring()
                && self.is_near(*i, from)
                && !self.is_zoneless(*i)
        };
        self.places().filter(open).map(|(i, _)| i).collect()
    }

    /// Может ли работник этого места куда-нибудь уйти.
    fn is_free_hand(&self, i: usize) -> bool {
        let place = self.place(i);
        place.worker.is_some() && place.owner.is_some() && self.joins_pool(i)
    }

    /// Уйти туда, где дело ждёт дольше. Дорога в счёт: секунда ходу стоит трёх секунд ожидания.
    /// `patience` — столько секунд дело там уже ждёт. Ноль — на своём месте делать нечего.
    pub(super) fn reassign(&mut self, from: usize, patience: f64) -> bool {
        if !self.is_free_hand(from) {
            return false;
        }
        let night = self.clock.is_night();
        let mut best: Option<(f64, usize)> = None;
        for to in self.open_places(from) {
            let want = self.place(to).want;
            // Ночью работают только под белым лучом, в темноте он лёг бы спать.
            if want < patience || self.job_why(to).is_some() || night && !self.told_night(to) {
                continue;
            }
            let score = want - WORKER_WALK_WEIGHT * walk(self.gap(from, to).0);
            if patience > 0. && score <= 0. {
                continue;
            }
            if best.is_none_or(|(other, _)| score > other) {
                best = Some((score, to));
            }
        }
        best.is_some_and(|(_, to)| self.switch(from, to))
    }

    /// Ходка сделана: зовёт срочное место — туда, а отстоял вахту — туда, где дело заждалось.
    pub(super) fn after_trip(&mut self, from: usize) -> bool {
        if self.answer_call(from) {
            return true;
        } else if self.place(from).watch < WORKER_WATCH {
            return false;
        }
        // Зелёный луч держит, пока тут есть дело.
        if self.told_call(from) && self.job_why(from).is_none() {
            return false;
        }
        self.reassign(from, WORKER_FAIR_WAIT)
    }

    /// Срочное место зовёт ближнего работника. `true` — этот и пошёл.
    pub(super) fn answer_call(&mut self, from: usize) -> bool {
        if !self.is_free_hand(from) || self.is_urgent(from) && self.job_why(from).is_none() {
            return false;
        }
        let owner = self.place(from).owner;
        let night = self.clock.is_night();
        let calls: Vec<usize> = {
            let calls = |(i, place): &(usize, &Workplace)| {
                *i != from
                    && place.worker.is_none()
                    && self.is_urgent(*i)
                    && place.owner == owner
                    && place.is_hiring()
                    && (!night || self.told_night(*i))
                    && self.is_near(*i, from)
            };
            self.places().filter(calls).map(|(i, _)| i).collect()
        };
        let mut best: Option<(f64, usize)> = None;
        for to in calls {
            if self.job_why(to).is_some() || self.is_zoneless(to) {
                continue;
            }
            let way = walk(self.gap(from, to).0);
            if best.is_none_or(|(other, _)| way < other) && !self.has_closer_hand(to, from, way) {
                best = Some((way, to));
            }
        }
        best.is_some_and(|(_, to)| self.switch(from, to))
    }

    /// Есть ли у хозяина работник ближе к месту, чем `me`, который тоже может прийти.
    fn has_closer_hand(&mut self, to: usize, me: usize, way: f64) -> bool {
        let owner = self.place(to).owner;
        let hands: Vec<usize> = {
            let hands = |(i, place): &(usize, &Workplace)| {
                *i != me
                    && *i != to
                    && place.worker.is_some()
                    && place.owner == owner
                    && self.joins_pool(*i)
                    && matches!(place.duty, Duty::Idle | Duty::Works)
                    && self.is_near(*i, to)
                    && walk(self.gap(*i, to).0) < way
            };
            self.places().filter(hands).map(|(i, _)| i).collect()
        };
        // Кто занят срочным делом сам, не в счёт.
        hands
            .into_iter()
            .any(|i| !(self.is_urgent(i) && self.job_why(i).is_none()))
    }

    /// Перейти. О первом таком переходе хозяину рассказывают.
    fn switch(&mut self, from: usize, to: usize) -> bool {
        let who = self.worker_name(from);
        self.send_worker(from, to);
        let owner = self.place(to).owner;
        if owner == Some(SELF) && !core::mem::replace(&mut self.crew.taught_jobs, true) {
            let job = words::job(self.buildings[to].kind);
            let words = format!(
                "{who} пошёл туда, где есть дело: теперь {job}. Работники сами меняют место, когда \
                 на своём делать нечего."
            );
            self.tell(owner, words);
        }
        true
    }

    /// Работник уходит на другое место. Оплаченная смена и ночь идут с ним.
    pub(super) fn send_worker(&mut self, from: usize, to: usize) {
        let Some(worker) = self.place(from).worker else {
            return;
        };
        let cell = self.buildings[from].cell;
        self.take_worker(to, worker, cell);
        self.release(from);
    }

    /// Принять работника с места в клетке `from`: он идёт сюда по дороге.
    fn take_worker(&mut self, to: usize, worker: Worker, from: Cell) {
        let Cell { x, y } = self.buildings[to].cell;
        let far = |gap: i32| gap.clamp(-127, 127);
        let trip = (far(from.x - x), far(from.y - y));
        let road = self.set_out(to, trip) as i32;
        let cells = if road > 0 {
            road
        } else {
            trip.0.abs() + trip.1.abs()
        };
        self.show_progress(to, 0.);
        let place = self.place_mut(to);
        place.worker = Some(worker);
        // Рыбку за смену, если её ещё не было, берёт сразу.
        place.pay_wait = 0.;
        (place.idle, place.want, place.watch) = (0., 0., 0.);
        place.span = walk(cells).max(0.8);
        place.timer = place.span;
        place.turned = false;
        self.turn_to(to, Duty::Comes, None);
    }

    /// Место осталось без работника.
    fn release(&mut self, i: usize) {
        self.show_progress(i, 0.);
        let place = self.place_mut(i);
        place.worker = None;
        place.trip = (0, 0);
        (place.idle, place.want, place.watch) = (0., 0., 0.);
        self.turn_to(i, Duty::Vacant, None);
    }

    /// Куда перейти, когда место снимают: туда, где есть дело, иначе — ближе.
    pub(super) fn spare_place(&mut self, from: usize) -> Option<usize> {
        if !self.joins_pool(from) {
            return None;
        }
        let open = self.open_places(from).into_iter();
        let ranked: Vec<_> = open
            .map(|to| {
                let idle = if self.job_why(to).is_none() {
                    0
                } else {
                    NO_WORK
                };
                (self.gap(from, to).0 + idle, to)
            })
            .collect();
        ranked
            .into_iter()
            .min_by_key(|&(far, _)| far)
            .map(|(_, to)| to)
    }

    /// Место снимают: его работник идёт на свободное, а нет такого — ждёт, пока поставят новое.
    pub(in crate::world) fn rehome_worker(&mut self, i: usize) {
        let Workplace { worker, owner, .. } = *self.place(i);
        let (Some(worker), Some(uid)) = (worker, owner) else {
            return;
        };
        let who = self.worker_name(i);
        let worker = Worker {
            night: -1,
            ..worker
        };
        let words = if let Some(to) = self.spare_place(i) {
            let cell = self.buildings[i].cell;
            self.take_worker(to, worker, cell);
            let job = words::job(self.buildings[to].kind);
            format!("{who} перешёл: теперь {job}.")
        } else {
            self.crew.push(uid, worker);
            format!("{who} подождёт: поставь корзину, тележку, удочку или верстак — он переедет.")
        };
        self.tell(owner, words);
        self.place_mut(i).worker = None;
    }

    /// Место только что поставили: работник снятого места переезжает сюда.
    pub(in crate::world) fn settle_waiting(&mut self, i: usize) {
        let owner = self.place(i).owner;
        let Some(worker) = owner.and_then(|uid| self.crew.pop(uid)) else {
            return;
        };
        self.place_mut(i).worker = Some(worker);
        self.settle(i);
        let who = self.worker_name(i);
        let job = words::job(self.buildings[i].kind);
        self.tell(owner, format!("{who} переехал: теперь {job}."));
    }

    // ------------------------------------------------------------------ НАЁМ

    /// Ждёт ли хозяйство первого работника: место свободно, а не нанят ещё никто.
    pub(in crate::world) fn waits_first(&self) -> bool {
        let ours = self.places().map(|(_, place)| place);
        let ours: Vec<_> = ours.filter(|place| place.owner == Some(SELF)).collect();
        self.crew.queue(SELF).is_empty()
            && ours.iter().all(|place| place.worker.is_none())
            && ours.iter().any(|place| place.is_hiring())
    }

    /// Ближайшее к точке свободное место игрока. Место в зоне копилки лучше места вне зон.
    fn free_place(&self, at: Vec2) -> Option<usize> {
        let reach = f64::from(WORKER_HIRE_CELLS) * TILE;
        let mut best: Option<(bool, f64, usize)> = None;
        for (i, place) in self.places() {
            let open = place.worker.is_none() && place.is_hiring();
            let Cell { x, y } = self.buildings[i].cell;
            let far = center((x, y)).distance_to(at);
            if place.owner != Some(SELF) || !open || far > reach {
                continue;
            }
            let zone = !self.is_zoneless(i);
            let better =
                best.is_none_or(|(known, near, _)| zone && !known || zone == known && far <= near);
            if better {
                best = Some((zone, far, i));
            }
        }
        best.map(|(_, _, i)| i)
    }

    /// Котика расколдовали в точке `at`. Есть свободное место — он остаётся работать. Возвращает
    /// место и что сказать герою.
    pub fn hire(&mut self, at: Vec2) -> (Option<usize>, String) {
        let Some(i) = self.free_place(at) else {
            return (None, self.why_no_place());
        };
        let staff = |place: &&Workplace| place.worker.is_some();
        let own = self.places().map(|(_, place)| place).filter(staff);
        let own = own.filter(|place| place.owner == Some(SELF)).count();
        if own + self.crew.queue(SELF).len() >= self.staff_limit() {
            return (None, self.note_limit());
        }
        let all = self.places().map(|(_, place)| place).filter(staff).count();
        if all >= WORKERS_PER_WORLD as usize {
            let words =
                format!("В этом мире уже работают {WORKERS_PER_WORLD} котиков — новым места нет.");
            return (None, words);
        }
        let (x, y) = cell_of(at);
        let seed = i64::from(x) * 31 + i64::from(y) * 17 + self.crew.freed;
        let name = self.free_name(seed);
        self.employ(i, name);
        let who = self.worker_name(i);
        let job = words::job(self.buildings[i].kind);
        let board = if own == 0 {
            " Кто чем занят и где затор — в журнале, вкладка «Хозяйство»."
        } else {
            ""
        };
        let words = format!(
            "{who} остался работать: {job}. Первая смена — даром, дальше — рыбка за смену из \
             копилки.{board}"
        );
        (Some(i), words)
    }

    /// Первая смена — даром: та, в которую он впервые выйдет работать. У сторожа это сегодняшняя ночь.
    fn employ(&mut self, i: usize, name: i64) {
        let sleeps = self.clock.is_night() && self.sleeps(i);
        let paid = self.clock.day + i64::from(sleeps);
        let place = self.place_mut(i);
        place.worker = Some(Worker::new(name, paid, 0));
        place.joy = 1.6;
        place.watch = 0.;
        self.settle(i);
        let Cell { x, y } = self.buildings[i].cell;
        let at = center((x, y));
        self.omens.push(Omen::Puff { at });
        self.hear_place(i, Sound::CatMeow, -8., 1.2);
    }

    /// Имя, которого нет ни у одного работника хозяина. Имя жителя деревни достаётся последним:
    /// по Мурграду ходили бы два Уголька, разведчик и грузчик.
    fn free_name(&self, seed: i64) -> i64 {
        let ours = self.places().filter(|(_, place)| place.owner == Some(SELF));
        let working = ours.filter_map(|(_, place)| place.worker);
        let taken: Vec<u8> = working
            .chain(self.crew.queue(SELF).iter().copied())
            .map(|worker| worker.name)
            .collect();
        let name = |k: i64| (seed + k).rem_euclid(NAMES as i64);
        let free: Vec<i64> = (0..NAMES as i64)
            .map(name)
            .filter(|&name| !taken.contains(&(name as u8)))
            .collect();
        let stranger = free.iter().find(|&&name| !words::is_villager(name));
        stranger.or(free.first()).copied().unwrap_or(name(0))
    }

    /// Сколько работников можно держать: четверых и по одному за каждую звезду прилавка со второй.
    fn staff_limit(&self) -> usize {
        WORKERS_PER_HERO as usize + self.stall_stars(SELF).saturating_sub(1)
    }

    fn note_limit(&self) -> String {
        const STARS: [&str; 5] = ["первая", "вторая", "третья", "четвёртая", "пятая"];
        let limit = self.staff_limit();
        let next = STARS.get(self.stall_stars(SELF).max(1));
        let more = next.map_or(String::new(), |star| {
            format!(" Ещё одного откроет {star} звезда прилавка.")
        });
        let who = words::plural(limit as i64, ["работник", "работника", "работников"]);
        format!("У тебя уже {limit} {who} — больше котиков хозяйству не прокормить.{more}")
    }

    fn why_no_place(&self) -> String {
        let own = self.places().filter(|(_, place)| place.owner == Some(SELF));
        let (busy, free): (Vec<_>, Vec<_>) = own.partition(|(_, place)| place.worker.is_some());
        if busy.is_empty() && free.is_empty() {
            "Поставь корзину, тележку, удочку или верстак — и следующий расколдованный котик \
             останется работать."
                .to_owned()
        } else if !free.is_empty() {
            "Свободное рабочее место слишком далеко — расколдуй котика поближе к нему, и он \
             останется."
                .to_owned()
        } else if busy.len() >= self.staff_limit() {
            self.note_limit()
        } else {
            "Все твои рабочие места заняты — поставь ещё корзину, тележку, удочку или верстак, и \
             следующий котик останется."
                .to_owned()
        }
    }

    // ------------------------------------------------------------------ УЧЁБА И ПРАЗДНИК

    /// Рыбок на рассвете: по одной каждому работнику хозяина, и сторожам тоже.
    fn wages(&self, owner: Option<i64>) -> i32 {
        let hired =
            |(_, place): &(usize, &Workplace)| place.worker.is_some() && place.owner == owner;
        self.places().filter(hired).count() as i32 * WORKER_PAY
    }

    /// Работник взял рыбку, а в копилках ещё много: сказать хозяину, на что их потратить.
    pub(super) fn tip_school(&mut self, i: usize) {
        let owner = self.place(i).owner;
        if owner != Some(SELF) {
            return;
        }
        let day = self.clock.day;
        let ours = self.places().filter(|(_, place)| place.owner == owner);
        let ours: Vec<_> = ours
            .filter_map(|(i, place)| Some((i, place.worker?)))
            .collect();
        let have = self.treasury(owner);
        let spare = self.wages(owner) * 3;
        let taught = ours.iter().any(|(_, worker)| worker.stars > 0);
        let pupil = |&(i, worker): &(usize, Worker)| !worker.is_master() && self.joins_pool(i);
        let ready = ours.iter().any(pupil);
        if taught {
            if self.crew.feast.is_over(day)
                || self.feasts(SELF) > 0
                || have < YARD_FEAST_PRICE + spare
            {
                return;
            }
            self.crew.feast.say(day);
            self.said.push(format!(
                "В копилках накопилось рыбок: {have}. Устрой праздник двора — журнал, вкладка \
                 «Хозяйство»."
            ));
        } else if ready && !self.crew.school.is_over(day) && have >= WORKER_SKILL_PRICE[0] + spare {
            self.crew.school.say(day);
            self.said.push(format!(
                "В копилках накопилось рыбок: {have}. Научи работника — журнал, вкладка \
                 «Хозяйство»."
            ));
        }
    }

    /// Сколько звёзд у прилавка хозяина. Нет хозяйства — одна.
    pub fn stall_stars(&self, owner: i64) -> usize {
        self.household(owner).map_or(1, Household::stars)
    }

    fn feasts(&self, owner: i64) -> i64 {
        self.household(owner).map_or(0, Household::feasts)
    }
}
