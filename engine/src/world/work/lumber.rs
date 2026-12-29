//! Пенёк лесоруба (scripts/machines/work_lumber.gd): котик рубит ближнее взрослое дерево, тут же
//! сажает на его месте семечко, а брёвна, лишнее семечко и плоды несёт в сундук рядом. Роща даёт
//! бревно раз в смену с дерева: больше брёвен — больше деревьев, а не лесорубов.

use super::{walk, Duty, GameWorld, Job, Why};
use crate::{
    catalog::{
        balance::{DAY_LENGTH, LUMBER_EVERY, LUMBER_REACH, WORKER_PAY},
        Item,
    },
    inventory::Stack,
    math::floor,
    sound::Sound,
    state::State,
    world::plant::{Breed, Plant},
};
use alloc::vec::Vec;
use core::mem::take;

/// За столько брёвен прилавок даёт рыбку (`Farm.GOODS`).
const LOGS_FOR_FISH: f64 = 8.;
/// Столько секунд качается крона.
const SWAY: f64 = 0.6;

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Lumber {
    /// К какому дереву он идёт и какое нашлось в последний раз.
    plant: usize,
    found: Option<usize>,
    /// Брёвна или шляпки гриба, а за ними семечко и плоды.
    pub cargo: Vec<Stack>,
}

/// То, ради чего дерево рубят. Пусто — его не рубят.
fn trunk(breed: &Breed) -> Item {
    breed.wood.first().map_or(Item::NONE, |&(item, _)| item)
}

/// Рубит ли лесоруб такое дерево, хотя бы и росток. Опоры лиан и гнёзда — нет.
fn falls(plant: &Plant) -> bool {
    let lives = plant.alive && !plant.anchor && !plant.kind.is_fixed();
    lives && trunk(plant.kind.breed()) != Item::NONE
}

/// Сколько брёвен за смену даёт такое дерево: срубленное растёт снова.
fn logs_a_shift(breed: &Breed) -> f64 {
    let logs = breed.wood.iter().filter(|(item, _)| *item == Item::LOG);
    let logs: u32 = logs.map(|&(_, count)| count).sum();
    f64::from(logs) * (DAY_LENGTH / breed.grows.max(1.)).min(1.)
}

impl GameWorld {
    fn lumber(&mut self, i: usize) -> &mut Lumber {
        match &mut self.place_mut(i).job {
            Job::Lumber(lumber) => lumber,
            other => unreachable!("не пенёк: {other:?}"),
        }
    }

    /// Рубит ли такое дерево лесоруб. Сад соседей по ярмарке он не трогает.
    pub(in crate::world) fn can_fell(&self, plant: &Plant) -> bool {
        falls(plant) && self.orchard_of(plant).is_none()
    }

    /// Деревья не дальше восьми клеток, которые лесоруб рубит, хотя бы и ростки: номер и сколько до
    /// них по сторонам.
    pub(super) fn grove(&self, i: usize) -> impl Iterator<Item = (usize, i32, i32)> + '_ {
        let cell = self.buildings[i].cell;
        self.plants
            .iter()
            .enumerate()
            .filter_map(move |(n, plant)| {
                let (x, y) = plant.stands();
                let (dx, dy) = (x - cell.x, y - cell.y);
                let near = dx.abs() <= LUMBER_REACH && dy.abs() <= LUMBER_REACH;
                (near && self.can_fell(plant)).then_some((n, dx, dy))
            })
    }

    /// Ближнее взрослое дерево, но сперва то, чьим брёвнам есть место. Чьи брёвна заказаны и
    /// набраны, то стоит.
    fn grown_tree(&self, i: usize) -> Result<usize, Why> {
        // Что даёт ствол → набран ли заказ на это и есть ли куда положить.
        let mut known: Vec<(Item, bool, bool)> = Vec::new();
        let mut skipped = false;
        let mut best: Option<(bool, i32, usize)> = None;
        for (number, dx, dy) in self.grove(i) {
            let plant = &self.plants[number];
            if !plant.is_grown(self.clock.seconds) {
                continue;
            }
            let item = trunk(plant.kind.breed());
            let seen = known.iter().find(|(other, ..)| *other == item).copied();
            let (_, full, fits) = seen.unwrap_or_else(|| {
                let full = self.order_left(i, item) == Some(0);
                let fits = self.chest_for(i, item).is_some();
                known.push((item, full, fits));
                (item, full, fits)
            });
            if full {
                skipped = true;
                continue;
            }
            let far = dx * dx + dy * dy;
            let better =
                best.is_none_or(|(room, near, _)| fits && !room || fits == room && far < near);
            if better {
                best = Some((fits, far, number));
            }
        }
        match best {
            Some((_, _, number)) => Ok(number),
            None if skipped => Err(Why::Done),
            None => Err(Why::Nothing),
        }
    }

    /// Дело есть, когда рядом сундук с местом под брёвна и взрослое дерево.
    pub(super) fn lumber_why(&mut self, i: usize) -> Option<Why> {
        let found = if self.own_chests(i).is_empty() {
            Err(Why::NoChest)
        } else {
            self.grown_tree(i)
        };
        self.lumber(i).found = found.ok();
        match found {
            Err(why) => Some(why),
            Ok(plant) => {
                let item = trunk(self.plants[plant].kind.breed());
                self.chest_for(i, item).is_none().then_some(Why::ChestFull)
            }
        }
    }

    /// Не заказывал ли рядом никто брёвен дерева, которое нашлось.
    pub(super) fn is_wood_unordered(&self, i: usize, lumber: &Lumber) -> bool {
        lumber.found.is_some_and(|plant| {
            let item = trunk(self.plants[plant].kind.breed());
            self.order_left(i, item).is_none()
        })
    }

    pub(super) fn go_felling(&mut self, i: usize) {
        if let Some(why) = self.lumber_why(i) {
            return self.turn_to(i, Duty::Idle, Some(why));
        }
        let lumber = self.lumber(i);
        let Some(plant) = lumber.found else {
            return;
        };
        lumber.plant = plant;
        lumber.cargo.clear();
        let trip = self.trip_to_plant(i, plant);
        let road = self.set_out(i, trip);
        // В обход стены дольше.
        self.leave(i, (walk(road as i32) * 2.).max(self.long_job(LUMBER_EVERY)));
    }

    /// У дерева: срубить и посадить семечко (`Game.plant_fell`). Дерево успел срубить герой или
    /// оно ещё росток — лесоруб вернётся с пустыми лапами.
    pub(super) fn fell_tree(&mut self, i: usize) {
        let number = self.lumber(i).plant;
        let seconds = self.clock.seconds;
        let plant = self.plants.get(number);
        if !plant.is_some_and(|plant| self.can_fell(plant) && plant.is_grown(seconds)) {
            return;
        }
        self.lumber(i).cargo = self.cut_down(number);
        self.hear_place(i, Sound::Mine, -10., 0.75);
    }

    /// Срубить дерево и тут же посадить на его месте семечко (`Game.plant_fell`). В ответе — что с него упало.
    pub(in crate::world) fn cut_down(&mut self, number: usize) -> Vec<Stack> {
        let plant = &mut self.plants[number];
        let breed = plant.kind.breed();
        let wood = breed.wood.iter();
        let mut cargo: Vec<Stack> = wood.map(|&(item, n)| Stack::new(item, n)).collect();
        if self.rng.chance(breed.spare) {
            cargo.push(Stack::new(breed.seed, 1));
        }
        if plant.fruit > 0 {
            cargo.push(Stack::new(breed.fruit, plant.fruit.into()));
        }
        plant.born = self.clock.seconds;
        (plant.fruit, plant.ripe) = (0, 0.);
        if !self.on_paper {
            plant.shake = SWAY;
        }
        cargo
    }

    /// У пенька: ноша — в сундуки рядом, чему нет места — на землю. В счёт идут брёвна.
    pub(super) fn store_wood(&mut self, i: usize) {
        let cargo = take(&mut self.lumber(i).cargo);
        let logs = cargo.first().map_or(0, |logs| logs.count);
        for parcel in cargo {
            let left = self.stow_into(self.stow_order(i), parcel);
            self.put_out(i, left, false);
        }
        self.count_moved(i, logs);
    }

    /// Пенёк снимают: ноша ждёт хозяина на земле.
    pub(super) fn spill_wood(&mut self, i: usize) {
        for parcel in take(&mut self.lumber(i).cargo) {
            self.put_out(i, parcel, true);
        }
    }

    /// Сколько ещё таких же деревьев посадить, чтобы брёвна окупили рыбку за смену. `None` —
    /// хватает, или деревьев рядом нет вовсе.
    pub(super) fn trees_short(&self, i: usize) -> Option<i32> {
        let logs = self.grove(i);
        let logs: Vec<f64> = logs
            .map(|(n, ..)| logs_a_shift(self.plants[n].kind.breed()))
            .collect();
        let all: f64 = logs.iter().sum();
        let need = f64::from(WORKER_PAY) * LOGS_FOR_FISH - all;
        let short = -floor(-need.max(0.) / (all / logs.len().max(1) as f64));
        (all > 0. && short > 0).then_some(short)
    }
}
