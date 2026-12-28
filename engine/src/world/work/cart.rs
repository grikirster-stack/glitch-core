//! Тележка: котик берёт из сундука за её спиной и везёт в первую постройку впереди по прямой, которая
//! это примет (scripts/machines/work_cart.gd). Что нести, решает приёмник: горелка берёт только
//! топливо, печка — припасы, ящик заказа — заказанное.

use super::{Cell, GameWorld, Job, Why};
use crate::{
    beams::STEPS,
    catalog::{
        balance::{CART_BASE, CART_LOAD, CART_PER_CELL, CART_REACH},
        Item, Machine as Kind,
    },
    godot::Variant,
    inventory::Stack,
    sound::Sound,
    state::State,
    world::{worm::is_feed, Building, Work},
};

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Cart {
    /// Возит только эту вещь. [`Item::NONE`] — всё подряд.
    pub only: Item,
    /// Клетка приёмника этой ходки.
    dest: Cell,
    pub cargo: Stack,
}

/// Что и куда повезёт: столько клеток вперёд.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Plan {
    ahead: i32,
    item: Item,
}

impl Cart {
    pub(super) fn read(saved: &Variant) -> Self {
        let known = |id: i64| Some(super::super::item(id)).filter(|&item| item != Item::NONE);
        let cargo = match saved.list("cargo") {
            [item, count] => {
                let count = count.as_int().unwrap_or(0).clamp(0, CART_LOAD.into());
                let item = item.as_int().and_then(known);
                item.map_or(Stack::EMPTY, |item| Stack::new(item, count as u32))
            }
            _ => Stack::EMPTY,
        };
        Self {
            only: known(saved.int("only", 0)).unwrap_or(Item::NONE),
            dest: Cell { x: 0, y: 0 },
            cargo,
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        let only = Some(self.only).filter(|&item| item != Item::NONE);
        file.set_or_drop("only", only.map(|item| item.0));
        let cargo = Some(self.cargo).filter(|cargo| !cargo.is_empty());
        let row =
            cargo.map(|cargo| Variant::from_iter([i64::from(cargo.item.0), cargo.count.into()]));
        file.set_or_drop("cargo", row);
    }

    pub(super) fn takes(&self, item: Item) -> bool {
        self.only == Item::NONE || self.only == item
    }
}

/// Возят ли в эту постройку груз. По этому же списку кладёт его заводной котик.
pub(in crate::world) fn takes_cargo(building: &Building) -> bool {
    building.chest.is_some()
        || matches!(
            building.work,
            Work::Burner(_) | Work::Ember(_) | Work::Press(_) | Work::Oven(_) | Work::Feeder(_)
        )
}

impl GameWorld {
    fn cart(&mut self, i: usize) -> &mut Cart {
        match &mut self.place_mut(i).job {
            Job::Cart(cart) => cart,
            other => unreachable!("не тележка: {other:?}"),
        }
    }

    /// Клетка в стольких клетках перед тележкой. Меньше нуля — за её спиной.
    fn along(&self, i: usize, ahead: i32) -> Cell {
        let Cell { x, y } = self.buildings[i].cell;
        let (dx, dy) = STEPS[usize::from(self.beams.placed()[i].dir & 3)];
        Cell {
            x: x + dx * ahead,
            y: y + dy * ahead,
        }
    }

    /// Сундук за спиной тележки. Ящики червя и заказа — тоже сундуки.
    pub(super) fn cart_source(&self, i: usize) -> Option<usize> {
        let source = self.building_at(self.along(i, -1))?;
        self.buildings[source].chest.is_some().then_some(source)
    }

    /// Возьмёт ли постройка вещь.
    fn takes_in(&self, n: usize, item: Item) -> bool {
        let building = &self.buildings[n];
        match &building.work {
            _ if building.chest.is_some() => self.takes_item(n, item),
            Work::Burner(burner) => burner.burns(item),
            Work::Ember(_) => item == Item::COAL,
            Work::Press(press) => item == Item::SPORE_FIBER && press.room() > 0,
            Work::Oven(oven) => oven.room(item, self.land.biome) > 0,
            Work::Feeder(feeder) => feeder.takes(item),
            _ => false,
        }
    }

    /// Отдаст ли сундук вещи тележке: запас соседа по миру и двор соседа по ярмарке — чужие.
    fn gives_to_cart(&self, source: usize, i: usize) -> bool {
        let building = &self.buildings[source];
        let owner = self.place(i).owner.unwrap_or(self.uid);
        let ours = building
            .chest
            .as_ref()
            .is_some_and(|chest| chest.gives_to(owner));
        ours && (!self.is_neighbors(building) || self.buildings[i].kept)
    }

    /// Встречает ли тележка тут приёмник. Рабочие места и копилки она проезжает, а ящик заказа — нет.
    fn stops_at(building: &Building) -> bool {
        building.chest.is_some() || !matches!(building.work, Work::Place(_) | Work::Pail(_))
    }

    /// Постройка впереди, в которую вообще возят.
    pub(super) fn cart_target(&self, i: usize) -> Option<usize> {
        let ahead = (1..=CART_REACH).filter_map(|k| self.building_at(self.along(i, k)));
        let mut ahead = ahead.filter(|&n| Self::stops_at(&self.buildings[n]));
        ahead.find(|&n| takes_cargo(&self.buildings[n]))
    }

    /// Сундук, который забирает плоды раньше кормушки: тележка везёт в её сторону, но кладёт груз в первую
    /// постройку на пути (`WormFeeder.cart_bypass`). Что лежит в сундуках, не смотрим. Ящик заказа плоды
    /// забирает не навсегда: наберёт своё — и тележка поедет дальше.
    pub(in crate::world) fn cart_bypass(&self, feeder: usize) -> Option<usize> {
        let Cell { x, y } = self.buildings[feeder].cell;
        for (dir, (dx, dy)) in STEPS.into_iter().enumerate() {
            for k in 1..=CART_REACH {
                let from = Cell {
                    x: x - dx * k,
                    y: y - dy * k,
                };
                let Some(i) = self.building_at(from) else {
                    continue;
                };
                let Some(Job::Cart(cart)) = self.workplace(i).map(|place| &place.job) else {
                    continue;
                };
                let turned = usize::from(self.beams.placed()[i].dir & 3) == dir;
                let carries_feed = cart.only == Item::NONE || is_feed(cart.only);
                if !turned || !carries_feed || self.cart_source(i).is_none() {
                    continue;
                }
                let between = (1..k).filter_map(|j| self.building_at(self.along(i, j)));
                let mut chests = between.filter(|&n| {
                    let building = &self.buildings[n];
                    building.chest.is_some() && building.kind != Kind::OrderBox
                });
                if let Some(chest) = chests.next() {
                    return Some(chest);
                }
            }
        }
        None
    }

    /// Что тележка повезёт прямо сейчас или почему везти нечего.
    pub(super) fn cart_plan(&self, i: usize) -> Result<Plan, Why> {
        let Job::Cart(cart) = self.place(i).job else {
            return Err(Why::Nothing);
        };
        let source = self.cart_source(i).ok_or(Why::NoSource)?;
        if !self.gives_to_cart(source, i) {
            return Err(Why::Locked);
        }
        let chest = self.buildings[source].chest.iter();
        let load = || {
            let slots = chest.clone().flat_map(|chest| &chest.slots);
            slots.filter(|slot| !slot.is_empty() && cart.takes(slot.item))
        };
        let (mut any, mut full, mut done) = (false, false, false);
        for ahead in 1..=CART_REACH {
            let Some(n) = self.building_at(self.along(i, ahead)) else {
                continue;
            };
            let building = &self.buildings[n];
            if !Self::stops_at(building) {
                continue;
            }
            any = true;
            if let Some(slot) = load().find(|slot| self.takes_in(n, slot.item)) {
                return Ok(Plan {
                    ahead,
                    item: slot.item,
                });
            }
            if building.kind == Kind::OrderBox {
                // Груз тут заказан и набран. Не заказан вовсе — этому ящику он не нужен.
                done |= load().any(|slot| building.is_ordered(slot.item));
            } else {
                full |= building.chest.is_some() && load().next().is_some();
            }
        }
        Err(match (full, done, any) {
            (true, ..) => Why::ChestFull,
            (_, true, _) => Why::Done,
            (_, _, true) => Why::Nothing,
            _ => Why::NoTarget,
        })
    }

    pub(super) fn go_carting(&mut self, i: usize) {
        self.return_cargo(i); // Груз ходки, которую прервала запись мира.
        let plan = match self.cart_plan(i) {
            Ok(plan) => plan,
            Err(why) => return self.turn_to(i, super::Duty::Idle, Some(why)),
        };
        let dest = self.along(i, plan.ahead);
        let (Some(source), Some(target)) = (self.cart_source(i), self.building_at(dest)) else {
            return;
        };
        // Лишнего в ящик заказа не катаем.
        let most = match &self.buildings[target] {
            building if building.kind == Kind::OrderBox => building.wanted(plan.item),
            _ => u32::MAX,
        };
        let load = Stack::new(plan.item, most.min(CART_LOAD as u32));
        let cargo = self.buildings[source].take_out(load);
        *self.cart(i) = Cart {
            dest,
            cargo,
            ..*self.cart(i)
        };
        let cell = self.buildings[i].cell;
        let road = self.set_out(i, (dest.x - cell.x, dest.y - cell.y));
        let cells = if road > 0 { road as i32 } else { plan.ahead };
        self.leave(i, CART_BASE + CART_PER_CELL * f64::from(cells));
        self.hear_place(i, Sound::Pickup, -14., 0.9);
    }

    /// У приёмника: отдать груз. Чего он не взял, поедет обратно.
    pub(super) fn hand_cargo(&mut self, i: usize) {
        let Cart { dest, cargo, .. } = *self.cart(i);
        let Some(n) = self.building_at(dest) else {
            return;
        };
        let taken = self.receive_cargo(n, cargo);
        let left = Stack::new(cargo.item, cargo.count - taken);
        self.cart(i).cargo = if left.is_empty() { Stack::EMPTY } else { left };
        self.count_moved(i, taken);
        self.hear_place(i, Sound::Place, -14., 1.1);
    }

    /// Сколько штук взяла постройка (`receive_item`).
    pub(in crate::world) fn receive_cargo(&mut self, n: usize, cargo: Stack) -> u32 {
        let biome = self.land.biome;
        let building = &mut self.buildings[n];
        if building.chest.is_some() {
            return cargo.count - building.stow(&self.catalog, cargo).count;
        }
        match &mut building.work {
            Work::Burner(_) => self.feed(n, cargo),
            Work::Ember(_) if cargo.item == Item::COAL => self.feed_ember(n, cargo.count),
            Work::Oven(oven) => oven.add(cargo, biome),
            Work::Press(press) if cargo.item == Item::SPORE_FIBER => {
                let taken = press.deliver(cargo.count);
                building.progress = press.progress();
                taken
            }
            Work::Feeder(feeder) => feeder.receive(cargo),
            _ => 0,
        }
    }

    /// Дома: остаток — обратно в сундук, не влез — на землю.
    pub(super) fn return_cargo(&mut self, i: usize) {
        let cargo = core::mem::replace(&mut self.cart(i).cargo, Stack::EMPTY);
        if cargo.is_empty() {
            return;
        }
        let left = match self.cart_source(i) {
            Some(source) => self.put_back(source, cargo),
            None => cargo,
        };
        self.put_out(i, left, false);
    }
}
