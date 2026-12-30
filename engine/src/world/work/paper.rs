//! Хозяйство на бумаге (scripts/core/away_farm.gd): пока игрока нет, котики работают. За каждую полную
//! смену отдыха они делают те же ходки, что и при нём, только разом, без рисунка и звука. Рыбку за смену
//! берёт тот, кому есть что делать. Кончились рыбки, место в сундуке или припасы — он стоит и ждёт хозяина.
//!
//! Сторож, продавец и носильщик отдыхают: без игрока нет ни теней, ни покупателей. С места на место никто
//! не уходит, книга хозяйства и счёт «за смену» стоят.

use super::{Duty, GameWorld, Job, Rod, Why};
use crate::{
    catalog::{
        balance::{BASKET_REACH, LUMBER_REACH, PET_REST, WORKER_PAY},
        Item,
    },
    math::floor,
    world::{building::is_fair_neighbor, plant::Plant, worm::Lack, Worm},
};
use alloc::{collections::BTreeMap, vec::Vec};
use core::mem::take;

/// Шаг светлой части смены, секунд.
pub(in crate::world) const TURN: f64 = 6.;
/// Больше ходок за шаг место не начинает.
const TRIPS: usize = 4;
/// Столько раз за проход червь может уйти и вернуться.
const COMINGS: usize = 64;

/// Что хозяйство успело без игрока. Снежок и Ириска, соседи по ярмарке, работают тоже, но о них здесь ни
/// слова.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Yield {
    /// Улов и зарплаты по хозяевам: по ним ярмарка закрывает смены, которые прошли без них.
    pub shares: Vec<Share>,
    /// Сколько котиков работало, сколько смен они отработали и сколько простояли без рыбки.
    pub crew: i32,
    pub shifts: i32,
    pub idle: i32,
    /// Сколько рыбок принесли рыбаки и сколько ушло на зарплату.
    pub caught: i32,
    pub pay: i32,
    /// Чего и насколько прибавилось в сундуках.
    pub goods: Vec<(Item, i64)>,
    /// На чём хозяйство встало: полны сундуки, полны копилки, набраны заказы, мастеру не хватает припаса.
    pub is_full: bool,
    pub is_pail_full: bool,
    pub is_done: bool,
    pub short: Item,
    /// Сколько рейсов сделали черви и как справился каждый.
    pub worm_trips: i32,
    pub worms: Vec<Outing>,
}

/// Сколько рыбок двор поймал и сколько отдал работникам.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Share {
    pub owner: i64,
    pub caught: i32,
    pub pay: i32,
}

/// Как червь жил без хозяина.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Outing {
    pub name: &'static str,
    pub trips: i64,
    /// Подрос ли он.
    pub grew: bool,
    /// На чём он встал. `None` — в рейсе или отдыхает.
    pub lack: Option<Lack>,
}

/// Место с работником, по которому ведут счёт.
#[derive(Clone, Copy)]
struct Hand {
    place: usize,
    /// Копилка, в зоне которой оно стоит.
    pail: Option<usize>,
    /// Место соседа по ярмарке.
    is_neighbor: bool,
    /// Счёт «за смену» до отдыха.
    moved: i64,
    /// На какой секунде смены котик освободится.
    ready: f32,
    is_paid: bool,
    /// Рыбки за смену не нашлось. Тут — сколько их к тому времени поймали.
    hungry: Option<i32>,
    /// Стоял без дела: следующая ходка начнётся в том шаге, в котором дело нашлось.
    waited: bool,
    /// Ждёт чужой ходки. Тут — сколько дел к тому времени сделали в хозяйстве.
    stuck: Option<i32>,
}

/// Червь, по которому ведут счёт.
#[derive(Clone, Copy)]
struct Pet {
    home: usize,
    /// На какой секунде отдыха он вернётся или снова захочет уйти.
    ready: f32,
    /// Уйти было не за чем: следующий рейс начнётся с проходом, в котором дело нашлось.
    waited: bool,
    /// Стоит. Тут — сколько дел к тому времени сделали в хозяйстве, его собственные тоже.
    stuck: Option<i32>,
    /// Сколько рейсов он сделал до отдыха и до какого уровня дорос.
    trips: i64,
    level: u8,
}

/// Счёт хозяйства за время отдыха.
pub(in crate::world) struct Paper {
    crew: Vec<Hand>,
    /// Растения, до которых дотянутся корзины и пеньки. Плоды на них зреют шаг за шагом: их собирают.
    grove: Vec<usize>,
    /// Что лежало в сундуках.
    before: BTreeMap<u16, i64>,
    /// Дела всех работников, и соседских тоже: ходки, рыбки на зарплату и улов.
    trips: i32,
    pay: i32,
    caught: i32,
    pets: Vec<Pet>,
    /// Сколько секунд отдыха черви уже прожили: они не спят и ночью.
    lived: f64,
    result: Yield,
}

impl Paper {
    /// Кто работает и что лежит в сундуках.
    pub fn open(world: &mut GameWorld) -> Self {
        let places = world.paper_places().into_iter();
        let enlist = |place| {
            if world.bench(place).is_some() {
                // Припасы работы, которую прервала запись мира.
                world.return_parts(place);
            }
            world.settle(place);
            let pail = world.linked_pail(place);
            let post = world.place_mut(place);
            Hand {
                place,
                pail,
                is_neighbor: post.owner.is_some_and(is_fair_neighbor),
                moved: take(&mut post.moved),
                ready: 0.,
                is_paid: false,
                hungry: None,
                waited: false,
                stuck: None,
            }
        };
        let crew: Vec<Hand> = places.map(enlist).collect();
        let pets = world.worm_homes().into_iter().filter_map(|home| {
            let worm = world.burrow(home)?.worm.as_ref()?;
            Some(Pet {
                home,
                // Рейс, который начали при хозяине, доходит и без него.
                ready: if worm.is_away() {
                    worm.returns_in() as f32
                } else {
                    0.
                },
                waited: false,
                stuck: None,
                trips: worm.trips,
                level: worm.level(),
            })
        });
        let mut paper = Self {
            pets: pets.collect(),
            lived: 0.,
            before: world.count_stores(),
            crew,
            grove: Vec::new(),
            trips: 0,
            pay: 0,
            caught: 0,
            result: Yield::default(),
        };
        paper.adopt(world, 0);
        paper
    }

    /// Работать по сменам некому. Черви смен не знают.
    pub fn is_idle(&self) -> bool {
        self.crew.is_empty()
    }

    /// Зреют ли плоды этого растения вместе с хозяйством.
    pub fn tends(&self, plant: usize) -> bool {
        self.grove.binary_search(&plant).is_ok()
    }

    /// Растения с этого номера: взошло у корзины на рассвете — тоже под лапой.
    pub fn adopt(&mut self, world: &GameWorld, from: usize) {
        let reach = |hand: &Hand| {
            let reach = match world.place(hand.place).job {
                Job::Basket(_) => BASKET_REACH,
                Job::Lumber(_) => LUMBER_REACH,
                _ => return None,
            };
            Some((world.buildings[hand.place].cell, reach))
        };
        let spots: Vec<_> = self.crew.iter().filter_map(reach).collect();
        let plants = world.plants.iter().enumerate().skip(from);
        let near = plants.filter(|(_, plant)| {
            let (x, y) = plant.stands();
            let near = |(cell, reach): &(super::Cell, i32)| {
                (x - cell.x).abs() <= *reach && (y - cell.y).abs() <= *reach
            };
            spots.iter().any(near)
        });
        self.grove.extend(near.map(|(i, _)| i));
    }

    /// Прошло столько секунд: у корзин и пеньков зреют плоды.
    pub fn ripen(&self, world: &mut GameWorld, seconds: f64) {
        let now = world.clock.seconds;
        for &i in &self.grove {
            let plant = &mut world.plants[i];
            let breed = plant.kind.breed();
            let ripens = breed.ripens / world.rules.regrow;
            let room = i32::from(breed.full) - i32::from(plant.fruit);
            if room <= 0 || !plant.is_grown(now) {
                continue;
            }
            let ripe = f64::from(plant.ripe) + seconds;
            let count = floor(ripe / ripens).min(room);
            plant.fruit += count as u8;
            plant.ripe = if count >= room {
                0.
            } else {
                (ripe - f64::from(count) * ripens) as f32
            };
        }
    }

    /// Рассвет: за новую смену ещё никто не получил, и все свободны.
    pub fn dawn(&mut self) {
        for hand in &mut self.crew {
            (hand.ready, hand.is_paid, hand.waited) = (0., false, false);
            (hand.hungry, hand.stuck) = (None, None);
        }
    }

    /// Прошло столько секунд отдыха: черви ходят в рейсы, как при хозяине. Кому не за чем или нечего есть,
    /// тот ждёт чужих дел (`AwayFarm.pets_pass`).
    pub fn send_worms(&mut self, world: &mut GameWorld, seconds: f64) {
        let until = self.lived + seconds;
        for j in 0..self.pets.len() {
            for _ in 0..COMINGS {
                let Pet { home, ready, .. } = self.pets[j];
                if f64::from(ready) > until {
                    break;
                }
                let is_away = |world: &GameWorld| {
                    let worm = world.burrow(home).and_then(|home| home.worm.as_ref());
                    worm.is_some_and(Worm::is_away)
                };
                if is_away(world) {
                    world.end_trip(home);
                    self.result.worm_trips += 1;
                    self.pets[j].ready = (f64::from(ready) + PET_REST) as f32;
                    continue;
                }
                let deeds = self.deeds() + self.result.worm_trips;
                if self.pets[j].stuck == Some(deeds) {
                    break;
                }
                world.cater(home);
                world.send_worm(home);
                let pet = &mut self.pets[j];
                if !is_away(world) {
                    (pet.waited, pet.stuck) = (true, Some(deeds));
                    break;
                }
                let from = if take(&mut pet.waited) {
                    self.lived
                } else {
                    ready.into()
                };
                pet.stuck = None;
                pet.ready = (from + world.trip_span(home)) as f32;
            }
        }
        self.lived = until;
    }

    /// Сколько дел сделано. Пока это число прежнее, прежние и сундуки, и заказы.
    fn deeds(&self) -> i32 {
        self.trips + self.pay
    }

    /// Светлая часть смены дошла до секунды `now`: кто свободен, берётся за следующее дело.
    pub fn work(&mut self, world: &mut GameWorld, now: f64) {
        world.derive_boxes();
        for j in 0..self.crew.len() {
            let hand = &self.crew[j];
            let is_busy = f64::from(hand.ready) > now || hand.stuck == Some(self.deeds());
            // Вне зон копилок рыбку взять негде: такое место стоит и при хозяине.
            if !is_busy && hand.pail.is_some() && self.take_pay(world, j, now) {
                self.haul(world, j, now);
            }
        }
    }

    /// Рыбка за смену: её берут, когда есть что делать. `false` — рыбки или дела нет.
    fn take_pay(&mut self, world: &mut GameWorld, j: usize, now: f64) -> bool {
        let hand = self.crew[j];
        if hand.is_paid {
            return true;
        } else if hand.hungry == Some(self.caught) {
            return false; // Улова с тех пор не прибавилось.
        }
        if let Some(why) = world.paper_why(hand.place) {
            self.wait(world, j, why, now);
            return false;
        }
        let owner = world.place(hand.place).owner;
        let is_paid = hand
            .pail
            .is_some_and(|pail| world.pay(pail, owner, WORKER_PAY));
        let hand = &mut self.crew[j];
        if !is_paid {
            hand.hungry = Some(self.caught);
            return false;
        }
        (hand.is_paid, hand.hungry) = (true, None);
        hand.ready = f64::from(hand.ready).max(now - TURN) as f32;
        self.pay += WORKER_PAY;
        if !hand.is_neighbor {
            self.result.pay += WORKER_PAY;
        }
        if let Some(share) = self.share(owner) {
            share.pay += WORKER_PAY;
        }
        true
    }

    /// Доля этого хозяина в общем счёте.
    fn share(&mut self, owner: Option<i64>) -> Option<&mut Share> {
        let owner = owner?;
        let shares = &mut self.result.shares;
        let known = shares.iter().position(|share| share.owner == owner);
        let known = known.unwrap_or(shares.len());
        if known == shares.len() {
            shares.push(Share {
                owner,
                ..Share::default()
            });
        }
        shares.get_mut(known)
    }

    /// Ходки, на которые хватило времени. Каждая делается разом, а место занято, пока она шла бы в игре, и
    /// ещё секунду.
    fn haul(&mut self, world: &mut GameWorld, j: usize, now: f64) {
        for _ in 0..TRIPS {
            let Hand { place, ready, .. } = self.crew[j];
            if f64::from(ready) > now {
                return;
            }
            let before = world.place(place).moved;
            let why = if world.rests_on_paper(place) {
                Some(Why::Stop)
            } else {
                world.start_trip(place);
                let post = world.place(place);
                post.why.filter(|_| post.duty != Duty::Works)
            };
            if let Some(why) = why {
                return self.wait(world, j, why, now);
            }
            world.arrive(place);
            world.bring_home(place);
            world.turn_to(place, Duty::Idle, None);
            self.trips += 1;
            let post = world.place(place);
            if matches!(post.job, Job::Rod(_)) {
                let caught = (post.moved - before).max(0) as i32;
                self.caught += caught;
                if !self.crew[j].is_neighbor {
                    self.result.caught += caught;
                }
                if let Some(share) = self.share(post.owner) {
                    share.caught += caught;
                }
            }
            let hand = &mut self.crew[j];
            let from = if take(&mut hand.waited) {
                now
            } else {
                hand.ready.into()
            };
            hand.ready = (from + post.span + 1.) as f32;
        }
    }

    /// Дела нет. Плоды, деревья и рыба приходят со временем, и место спросят, когда оно выйдет. Остальное
    /// меняют только чужие ходки: до них его не тревожат.
    fn wait(&mut self, world: &GameWorld, j: usize, why: Why, now: f64) {
        let deeds = self.deeds();
        let hand = &mut self.crew[j];
        let is_later = match world.place(hand.place).job {
            Job::Rod(_) => matches!(why, Why::Nothing | Why::Stop),
            Job::Basket(_) | Job::Lumber(_) => why == Why::Nothing,
            _ => false,
        };
        hand.waited = true;
        hand.stuck = (!is_later).then_some(deeds);
        if is_later {
            let soon = now + world.ripens_in(hand.place) - 0.01;
            hand.ready = f64::from(hand.ready).max(soon) as f32;
        }
    }

    /// Закат: кто отработал смену, а кто простоял её без рыбки.
    pub fn dusk(&mut self) {
        for hand in self.crew.iter().filter(|hand| !hand.is_neighbor) {
            self.result.shifts += i32::from(hand.is_paid);
            self.result.idle += i32::from(!hand.is_paid && hand.hungry.is_some());
        }
    }

    /// Счёт окончен: места стоят, как после загрузки. `None` — нет ни работников, ни червей.
    pub fn close(&self, world: &mut GameWorld) -> Option<Yield> {
        if self.is_idle() && self.pets.is_empty() {
            return None;
        }
        let mut result = self.result.clone();
        for pet in &self.pets {
            world.resume_worm(pet.home, f64::from(pet.ready) - self.lived);
            let worm = world.burrow(pet.home).and_then(|home| home.worm.as_ref());
            result.worms.extend(worm.map(|worm| Outing {
                name: worm.nick(),
                trips: worm.trips - pet.trips,
                grew: worm.level() > pet.level,
                lack: worm.lack.filter(|_| !worm.is_away()),
            }));
        }
        for hand in &self.crew {
            let i = hand.place;
            // На чём место встало, тем оно хозяина и зовёт.
            let why = if hand.is_neighbor {
                None
            } else {
                result.crew += 1;
                world.paper_why(i)
            };
            match why {
                Some(Why::ChestFull) if world.rod(i).is_some() => result.is_pail_full = true,
                Some(Why::ChestFull) => result.is_full = true,
                Some(Why::Done) => result.is_done = true,
                Some(Why::Nothing) if result.short == Item::NONE => {
                    result.short = world.bench(i).map_or(Item::NONE, |bench| bench.missing);
                }
                _ => {}
            }
            world.place_mut(i).moved = hand.moved;
            world.settle(i);
        }
        let more = world.count_stores().into_iter().map(|(item, count)| {
            let before = self.before.get(&item).copied().unwrap_or(0);
            (Item(item), count - before)
        });
        result.goods = more.filter(|&(_, more)| more > 0).collect();
        Some(result)
    }
}

impl GameWorld {
    /// Места, где котики работают и без игрока: удочки первыми, их улов кормит остальных, дальше слева
    /// направо и сверху вниз.
    pub(in crate::world) fn paper_places(&self) -> Vec<usize> {
        let works = |(i, place): (usize, &super::Workplace)| {
            let rests = matches!(place.job, Job::Guard(_) | Job::Stall(_) | Job::Box(_));
            let is_rod = matches!(place.job, Job::Rod(_));
            let super::Cell { x, y } = self.buildings[i].cell;
            (place.worker.is_some() && !rests).then_some((!is_rod, x, y, i))
        };
        let mut places: Vec<_> = self.places().filter_map(works).collect();
        places.sort_unstable();
        places.into_iter().map(|(.., i)| i).collect()
    }

    /// Место соседа по ярмарке: Снежок и Ириска работают сами на себя.
    pub(in crate::world) fn is_neighbors_place(&self, i: usize) -> bool {
        self.place(i).owner.is_some_and(is_fair_neighbor)
    }

    /// Сколько чего лежит во всех сундуках и ящиках, кроме дворов соседей по ярмарке.
    fn count_stores(&self) -> BTreeMap<u16, i64> {
        let mut all = BTreeMap::new();
        let chests = self.buildings.iter().filter_map(|b| b.chest.as_ref());
        let ours = chests.filter(|chest| !chest.owner.is_some_and(is_fair_neighbor));
        for slot in ours.flat_map(|chest| &chest.slots) {
            if !slot.is_empty() {
                *all.entry(slot.item.0).or_insert(0) += i64::from(slot.count);
            }
        }
        all
    }

    /// Велит ли свет стоять. Лучей на бумаге не считают, и приказ тот, что был при хозяине. Только датчик
    /// «ПУСТО» следит за своим прудом и без него.
    fn rests_on_paper(&mut self, i: usize) -> bool {
        let told = self.told_stop(i);
        let sensor = self.rod(i).and_then(|_| self.low_sensor(i));
        if sensor.is_none_or(|n| self.gate(n) != told) {
            return told;
        }
        self.look_at_water(i);
        self.rod(i).is_some_and(Rod::is_low)
    }

    /// Почему прямо сейчас тут нечего делать, если смотреть и на свет.
    fn paper_why(&mut self, i: usize) -> Option<Why> {
        if self.rests_on_paper(i) {
            Some(Why::Stop)
        } else {
            self.work_why(i)
        }
    }

    /// Через сколько секунд у места может найтись дело, не раньше.
    fn ripens_in(&self, i: usize) -> f64 {
        let now = self.clock.seconds;
        let grows = |plant: &Plant| {
            let left = plant.born + plant.kind.breed().grows - now;
            if plant.born < 0. {
                0.
            } else {
                left.max(0.)
            }
        };
        match self.place(i).job {
            Job::Basket(_) => {
                let alive = self.plants_near(i).filter(|plant| plant.alive);
                let ripens = |plant: &Plant| {
                    let ripens = plant.kind.breed().ripens / self.rules.regrow;
                    let left = ripens - f64::from(plant.ripe);
                    grows(plant) + left.max(0.)
                };
                alive.map(ripens).fold(f64::INFINITY, f64::min)
            }
            Job::Lumber(_) => {
                let trees = self.grove(i).map(|(n, ..)| grows(&self.plants[n]));
                trees.fold(f64::INFINITY, f64::min)
            }
            _ => 0.,
        }
    }
}
