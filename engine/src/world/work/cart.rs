//! Тележка: котик берёт из сундука за её спиной и везёт в первую постройку впереди по прямой, которая
//! это примет (scripts/machines/work_cart.gd). Что нести, решает приёмник: горелка берёт только
//! топливо, печка — припасы, ящик заказа — заказанное.

use super::{Cell, GameWorld, Job, Why, Workplace};
use crate::{
    beams::STEPS,
    catalog::{
        balance::{CART_BASE, CART_LOAD, CART_PER_CELL, CART_REACH, PET_FEEDER_CAP},
        Item, Machine as Kind,
    },
    godot::Variant,
    inventory::Stack,
    sound::Sound,
    world::{Building, Work},
};
use alloc::{format, string::String, vec, vec::Vec};

/// Чем кормят ручного червя (`WormPets.is_feed`).
const FEED: [Item; 6] = [
    Item::APPLE,
    Item::CHERRY,
    Item::COCONUT,
    Item::MUSHROOM,
    Item::SEED_SPRUCE,
    Item::PIE,
];

#[derive(Clone, Copy, Debug, PartialEq)]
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

    fn takes(&self, item: Item) -> bool {
        self.only == Item::NONE || self.only == item
    }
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
            _ if building.kind == Kind::WormFeeder => {
                FEED.contains(&item)
                    && building.record.list("stock").len() < PET_FEEDER_CAP as usize
            }
            _ => false,
        }
    }

    /// Отдаст ли сундук вещи тележке: запас соседа по миру и двор соседа по ярмарке — чужие.
    fn gives_to_cart(&self, source: usize, i: usize) -> bool {
        let building = &self.buildings[source];
        let owner = self.place(i).owner.unwrap_or(super::SELF);
        let ours = building
            .chest
            .as_ref()
            .is_some_and(|chest| chest.gives_to(owner));
        ours && (!self.is_neighbors(building) || self.buildings[i].kept)
    }

    /// Встречает ли тележка тут приёмник. Рабочие места и копилки она проезжает.
    fn stops_at(building: &Building) -> bool {
        !matches!(building.work, Work::Place(_) | Work::Pail(_))
    }

    /// Постройка впереди, в которую вообще возят.
    pub(super) fn cart_target(&self, i: usize) -> Option<usize> {
        let ahead = (1..=CART_REACH).filter_map(|k| self.building_at(self.along(i, k)));
        let mut ahead = ahead.filter(|&n| Self::stops_at(&self.buildings[n]));
        ahead.find(|&n| {
            let building = &self.buildings[n];
            let works = matches!(
                building.work,
                Work::Burner(_) | Work::Ember(_) | Work::Press(_) | Work::Oven(_)
            );
            works || building.chest.is_some() || building.kind == Kind::WormFeeder
        })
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
            building if building.kind == Kind::OrderBox => building.ordered(plan.item),
            _ => u32::MAX,
        };
        let mut cargo = Stack::EMPTY;
        if let Some(chest) = &mut self.buildings[source].chest {
            let mut left = most.min(CART_LOAD as u32);
            for slot in chest.slots.iter_mut().filter(|slot| slot.item == plan.item) {
                let taken = slot.take(left);
                left -= taken.count;
                cargo = Stack::new(plan.item, cargo.count + taken.count);
            }
        }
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
    fn receive_cargo(&mut self, n: usize, cargo: Stack) -> u32 {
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
            _ if building.kind == Kind::WormFeeder && FEED.contains(&cargo.item) => {
                let mut stock = building.record.list("stock").to_vec();
                let room = (PET_FEEDER_CAP as usize).saturating_sub(stock.len());
                let taken = room.min(cargo.count as usize);
                stock.resize(stock.len() + taken, cargo.item.0.into());
                building.record.set("stock", stock);
                taken as u32
            }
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

    /// Годится ли вещь в образец груза: такая лежит в сундуке за тележкой — или она уже образец,
    /// и её показывают, чтобы снять.
    pub fn samples(&self, i: usize, item: Item) -> bool {
        let Some(Workplace {
            job: Job::Cart(cart),
            ..
        }) = self.workplace(i)
        else {
            return false;
        };
        let lies = |n: usize| {
            let chest = self.buildings[n].chest.iter();
            chest
                .flat_map(|chest| &chest.slots)
                .any(|slot| slot.item == item && !slot.is_empty())
        };
        item != Item::NONE && (item == cart.only || self.cart_source(i).is_some_and(lies))
    }

    /// Откроет ли E окно образца: тележка своя или ничья, а в лапе не то, что она повезёт сразу.
    pub fn asks_sample(&self, i: usize) -> bool {
        let Some(place) = self.workplace(i) else {
            return false;
        };
        let held = self.bag.selected_stack().item;
        matches!(place.job, Job::Cart(_)) && place.is_ours() && !self.samples(i, held)
    }

    /// Что показать в окне образца: «всё подряд», вещи из сундука за тележкой, нынешний образец и
    /// вещи из рюкзака, каждая один раз.
    pub fn sample_choices(&self, i: usize) -> Vec<Item> {
        let mut choices = vec![Item::NONE];
        let source = self
            .cart_source(i)
            .and_then(|n| self.buildings[n].chest.as_ref());
        let only = match self.workplace(i) {
            Some(place) => match place.job {
                Job::Cart(cart) => cart.only,
                _ => Item::NONE,
            },
            None => Item::NONE,
        };
        let stacks = |slots: &[Stack]| -> Vec<Item> {
            let full = slots.iter().filter(|slot| !slot.is_empty());
            full.map(|slot| slot.item).collect()
        };
        let stored = source.map_or(Vec::new(), |chest| stacks(&chest.slots));
        for item in [stored, vec![only], stacks(&self.bag.slots)].concat() {
            if !choices.contains(&item) {
                choices.push(item);
            }
        }
        choices
    }

    /// Выбор в окне образца. [`Item::NONE`] — возить всё подряд. Возвращает, что ответить.
    pub fn choose_sample(&mut self, i: usize, item: Item) -> String {
        let place = self.place(i);
        let Job::Cart(Cart { only, .. }) = place.job else {
            return String::new();
        };
        if !place.is_ours() {
            let nick = match place.nick.as_str() {
                "" => "другой игрок",
                nick => nick,
            };
            return format!("Груз выбирает хозяин тележки — {nick}.");
        }
        let name = self.catalog.item_name(item).to_lowercase();
        if item == only {
            return match item {
                Item::NONE => "Тележка и так возит всё подряд.".into(),
                _ => format!("Тележка и так возит только: {name}."),
            };
        }
        self.choose_cargo(i, item);
        match item {
            Item::NONE => "Тележка снова возит всё подряд.".into(),
            _ => format!("Тележка возит только: {name}."),
        }
    }

    /// Возить только эту вещь, а показали её снова — всё подряд.
    pub(super) fn choose_cargo(&mut self, i: usize, item: Item) {
        let cart = self.cart(i);
        cart.only = if cart.only == item { Item::NONE } else { item };
        let place = self.place_mut(i);
        if place.duty == super::Duty::Idle {
            place.timer = place.timer.min(0.2);
        }
        self.hear_place(i, Sound::Pickup, -10., 1.2);
    }
}
