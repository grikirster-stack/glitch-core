//! Корзина: котик обходит деревья и кусты не дальше восьми клеток, трясёт их и несёт плоды в сундук
//! рядом (scripts/machines/work_basket.gd).

use super::{walk, GameWorld, Job, Why};
use crate::{
    catalog::{
        balance::{BASKET_EVERY, BASKET_REACH},
        Item,
    },
    inventory::Stack,
    sound::Sound,
    state::State,
    world::{plant::Plant, Bot},
    worldgen::PlantKind,
};
use alloc::vec::Vec;

/// Столько плодов даёт дерево за раз. Куст и грядка отдают всё.
const SHAKEN: u8 = 2;
/// Столько секунд качается крона.
const SWAY: f64 = 0.6;

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Basket {
    /// К какому растению котик идёт и какое нашлось в последний раз.
    plant: usize,
    pub(super) found: Option<usize>,
    pub cargo: Stack,
}

impl GameWorld {
    /// Спелое растение, до которого дотянется корзина: ближайшее, но сперва то, чьему плоду есть
    /// место. `Err` — его нет, и вот почему.
    fn ripe_plant(&self, i: usize) -> Result<usize, Why> {
        let (x, y) = {
            let cell = self.buildings[i].cell;
            (cell.x, cell.y)
        };
        // Плод → хватает ли его в ящике заказа и есть ли куда положить.
        let mut known: Vec<(Item, bool, bool)> = Vec::new();
        let mut skipped = false;
        let mut best: Option<(bool, i32, usize)> = None;
        for (number, plant) in self.plants.iter().enumerate() {
            if plant.fruit == 0 || !plant.is_grown(self.clock.seconds) || !self.tends(i, plant) {
                continue;
            }
            let (px, py) = plant.stands();
            let (dx, dy) = (px - x, py - y);
            if dx.abs() > BASKET_REACH || dy.abs() > BASKET_REACH {
                continue;
            }
            let item = plant.kind.breed().fruit;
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

    /// Растения, до которых дотянется корзина, даже срубленные.
    pub(super) fn plants_near(&self, i: usize) -> impl Iterator<Item = &Plant> {
        let cell = self.buildings[i].cell;
        self.plants.iter().filter(move |plant| {
            let (x, y) = plant.stands();
            let is_near = (x - cell.x).abs() <= BASKET_REACH && (y - cell.y).abs() <= BASKET_REACH;
            is_near && self.tends(i, plant)
        })
    }

    /// Свой ли это сад: у соседей по ярмарке деревья только их.
    fn tends(&self, i: usize, plant: &Plant) -> bool {
        self.orchard_of(plant) == self.place(i).owner.and_then(Bot::of_owner)
    }

    /// Есть ли в досягаемости растение, хотя бы и пенёк: плоды на нём могут ещё зреть.
    pub(super) fn has_grove(&self, i: usize) -> bool {
        self.plants_near(i).next().is_some()
    }

    /// Дело есть, когда рядом сундук с местом под плод и дерево или куст с плодами.
    pub(super) fn basket_why(&mut self, i: usize) -> Option<Why> {
        let found = if self.own_chests(i).is_empty() {
            Err(Why::NoChest)
        } else {
            self.ripe_plant(i)
        };
        self.basket(i).found = found.ok();
        match found {
            Err(why) => Some(why),
            Ok(plant) => {
                let fruit = self.plants[plant].kind.breed().fruit;
                self.chest_for(i, fruit).is_none().then_some(Why::ChestFull)
            }
        }
    }

    fn basket(&mut self, i: usize) -> &mut Basket {
        match &mut self.place_mut(i).job {
            Job::Basket(basket) => basket,
            other => unreachable!("не корзина: {other:?}"),
        }
    }

    pub(super) fn go_picking(&mut self, i: usize) {
        if let Some(why) = self.basket_why(i) {
            return self.turn_to(i, super::Duty::Idle, Some(why));
        }
        let Some(plant) = self.basket(i).found else {
            return;
        };
        *self.basket(i) = Basket {
            plant,
            found: Some(plant),
            cargo: Stack::EMPTY,
        };
        let trip = self.trip_to_plant(i, plant);
        let road = self.set_out(i, trip);
        // В обход стены дольше.
        self.leave(i, (walk(road as i32) * 2.).max(BASKET_EVERY));
    }

    /// Сколько клеток от места до ствола. Корень — в твёрдой клетке земли, а идёт котик к той, что
    /// над ней.
    pub(super) fn trip_to_plant(&self, i: usize, plant: usize) -> (i32, i32) {
        let (x, mut y) = self.plants[plant].stands();
        if self.cells.solid(self.cells.tile(x, y)) {
            y -= 1;
        }
        let cell = self.buildings[i].cell;
        (x - cell.x, y - cell.y)
    }

    /// У дерева: потрясти и взять плоды прямо в лапы (`Game.plant_take`).
    pub(super) fn pick_fruit(&mut self, i: usize) {
        let plant = self.basket(i).plant;
        let cargo = self.shake_down(plant);
        if !cargo.is_empty() {
            self.basket(i).cargo = cargo;
            self.hear_place(i, Sound::Pickup, -14., 1.3);
        }
    }

    /// Снять плоды с растения под этим номером: дерево отдаёт по два, куст и грядка — все.
    pub(in crate::world) fn shake_down(&mut self, number: usize) -> Stack {
        let Some(plant) = self.plants.get_mut(number) else {
            return Stack::EMPTY;
        };
        let whole = !plant.kind.is_tree() || plant.kind == PlantKind::Rubber;
        let count = if whole {
            plant.fruit
        } else {
            plant.fruit.min(SHAKEN)
        };
        if count == 0 {
            return Stack::EMPTY;
        }
        plant.fruit -= count;
        if !self.on_paper {
            plant.shake = SWAY;
        }
        Stack::new(plant.kind.breed().fruit, count.into())
    }

    /// У корзины: плоды — в сундуки рядом, чему нет места — на землю.
    pub(super) fn store_fruit(&mut self, i: usize, removed: bool) {
        let cargo = core::mem::replace(&mut self.basket(i).cargo, Stack::EMPTY);
        if cargo.is_empty() {
            return;
        }
        let left = self.stow_into(self.stow_order(i), cargo);
        self.put_out(i, left, removed);
        self.count_moved(i, cargo.count);
    }
}
