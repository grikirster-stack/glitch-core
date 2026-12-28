//! Ящик заказа (scripts/machines/order_box.gd): сундук с числами. Хозяин пишет, что и сколько в нём
//! держать, работники рядом несут и делают ровно столько и встают. При ящике стоит носильщик
//! (scripts/machines/work_carrier.gd): недостающее он носит из сундуков всей зоны копилки.
//!
//! Нехватка мастера — тоже заказ: не хватает ему припаса — ящик сам дописывает строку на припас, а
//! набрали заказ — стирает её.

use super::{super::power::tick, Cell, Duty, GameWorld, Job, Variant, Why, Work};
use crate::{
    catalog::{
        balance::{CARRIER_BASE, CARRIER_LOAD, CARRIER_PER_CELL, WORK_CHEST_CELLS},
        Item, Machine as Kind,
    },
    inventory::Stack,
    sound::Sound,
    state::State,
    world::Building,
};
use alloc::{format, string::String, vec::Vec};
use core::mem::take;

/// Числа, по которым шагают «−» и «+».
const STEPS: [u32; 18] = [
    1,
    2,
    3,
    4,
    5,
    6,
    8,
    10,
    12,
    15,
    20,
    25,
    30,
    40,
    50,
    60,
    80,
    Orders::MOST,
];
/// Раз в столько секунд ящик считает, чего не хватает мастерам рядом.
const DERIVE: f64 = 1.;
/// Звеньев цепочки назад: припас мастера и припас того, кто этот припас делает.
const LINKS: usize = 2;
const NO_ORDER: &str = "Такую вещь заказать нельзя.";

/// Строка заказа: что держать и сколько.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Order {
    pub item: Item,
    pub count: u32,
    /// Дописал сам ящик: это припас для мастера рядом.
    pub auto: bool,
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Orders {
    pub rows: [Option<Order>; Self::ROWS],
    /// Что для ящика уже делают и несут. В файл не идёт.
    promised: Vec<Stack>,
    derive_wait: f64,
    /// Из какого сундука носильщик несёт, что и сколько обещал и что уже у него в лапах.
    source: Option<Cell>,
    pub errand: Stack,
    pub(super) cargo: Stack,
}

/// Держат ли такое в ящике: вещь настоящая, не снятая и не прокатная.
pub(in crate::world) fn can_order(item: Item) -> bool {
    item != Item::NONE && !item.is_legacy() && !item.is_rented()
}

impl Orders {
    /// Сколько вещей помнит ящик.
    pub const ROWS: usize = 4;
    /// Число нового заказа и самое большое.
    pub const USUAL: u32 = 10;
    pub const MOST: u32 = 99;

    pub(super) fn read(saved: &Variant) -> Self {
        let mut orders = Self::default();
        for row in saved.list("orders") {
            let Some([row, item, count, ..]) = row.as_array() else {
                continue;
            };
            let number = |value: &Variant| value.as_int().unwrap_or(-1);
            let item = super::super::item(number(item));
            let place = usize::try_from(number(row)).ok();
            let is_new = can_order(item) && orders.row_of(item).is_none();
            let place = place.filter(|_| is_new);
            if let Some(slot) = place.and_then(|row| orders.rows.get_mut(row)) {
                *slot = Some(Order {
                    item,
                    count: number(count).clamp(1, Self::MOST.into()) as u32,
                    auto: false,
                });
            }
        }
        orders
    }

    /// Строк, которые дописал ящик, в файле нет: он допишет их снова.
    pub(super) fn save(&self, file: &mut Variant) {
        let own = self.rows.iter().zip(0_i64..).filter_map(|(row, place)| {
            let Order { item, count, .. } = row.filter(|row| !row.auto)?;
            Some(Variant::from_iter([place, item.0.into(), count.into()]))
        });
        let own: Vec<Variant> = own.collect();
        file.set_or_drop("orders", (!own.is_empty()).then_some(own));
    }

    /// Ящик в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> Vec<i64> {
        let rows = self.rows.iter().flat_map(|row| {
            row.map_or([0; 3], |row| {
                [row.item.0.into(), row.count.into(), row.auto.into()]
            })
        });
        let promised = self.promised.iter().map(|parcel| i64::from(parcel.count));
        rows.chain([promised.sum(), self.errand.count.into()])
            .collect()
    }

    pub fn row_of(&self, item: Item) -> Option<usize> {
        let orders = |row: &Option<Order>| row.is_some_and(|row| row.item == item);
        self.rows.iter().position(orders)
    }

    /// Сколько такой вещи держать.
    fn target(&self, item: Item) -> u32 {
        let row = self.rows.iter().flatten().find(|row| row.item == item);
        row.map_or(0, |row| row.count)
    }

    pub fn is_empty(&self) -> bool {
        self.rows.iter().all(Option::is_none)
    }

    /// Строки хозяина и их места в ряду. Дописанные ящиком — помощь мастеру, а не заказ.
    fn own(&self) -> impl Iterator<Item = (usize, Order)> + '_ {
        let rows = self.rows.iter().enumerate();
        rows.filter_map(|(place, row)| Some((place, row.filter(|row| !row.auto)?)))
    }

    fn is_own(&self, item: Item) -> bool {
        self.own().any(|(_, row)| row.item == item)
    }

    pub(super) fn promised(&self, item: Item) -> u32 {
        let parcel = self.promised.iter().find(|parcel| parcel.item == item);
        parcel.map_or(0, |parcel| parcel.count)
    }

    /// Вещь для ящика уже делают или несут: второй за неё не возьмётся.
    pub(super) fn promise(&mut self, parcel: Stack) {
        let mut known = self.promised.iter_mut();
        match known.find(|known| known.item == parcel.item) {
            Some(known) => known.count += parcel.count,
            None if parcel.count > 0 => self.promised.push(parcel),
            None => {}
        }
    }

    pub(super) fn unpromise(&mut self, parcel: Stack) {
        for known in &mut self.promised {
            if known.item == parcel.item {
                known.count = known.count.saturating_sub(parcel.count);
            }
        }
        self.promised.retain(|known| known.count > 0);
    }

    /// Носильщик больше ничего не обещает. За чем он ходил, доска хозяйства говорит, пока он не принесёт
    /// хоть что-то.
    fn close_errand(&mut self) {
        self.unpromise(self.errand);
        self.errand.count = 0;
    }

    /// Дописанные строки — как в `need`: лишние уходят, новые встают в свободные ячейки.
    fn place_auto(&mut self, mut need: Vec<(Item, u32)>) {
        for row in &mut self.rows {
            let Some(order) = row.filter(|row| row.auto) else {
                continue;
            };
            let known = need.iter().position(|&(item, _)| item == order.item);
            *row = known.map(|known| Order {
                count: need.remove(known).1,
                ..order
            });
        }
        let free = self.rows.iter_mut().filter(|row| row.is_none());
        for (row, (item, count)) in free.zip(need) {
            *row = Some(Order {
                item,
                count,
                auto: true,
            });
        }
    }
}

impl Building {
    pub fn orders(&self) -> Option<&Orders> {
        match &self.work {
            Work::Place(place) => match &place.job {
                Job::Box(orders) => Some(orders),
                _ => None,
            },
            _ => None,
        }
    }

    /// Сколько таких вещей лежит внутри.
    pub fn count_of(&self, item: Item) -> u32 {
        let slots = self.chest.iter().flat_map(|chest| &chest.slots);
        let same = slots.filter(|slot| slot.item == item);
        same.map(|slot| slot.count).sum()
    }

    pub(in crate::world) fn is_ordered(&self, item: Item) -> bool {
        self.orders()
            .is_some_and(|orders| orders.row_of(item).is_some())
    }

    /// Сколько ещё можно положить по заказу (`OrderBox.room`).
    pub(in crate::world) fn ordered(&self, item: Item) -> u32 {
        let target = self.orders().map_or(0, |orders| orders.target(item));
        target.saturating_sub(self.count_of(item))
    }

    /// Сколько ещё нужно сделать или принести: без того, что уже делают и несут (`OrderBox.wants`).
    pub(super) fn wanted(&self, item: Item) -> u32 {
        let promised = self.orders().map_or(0, |orders| orders.promised(item));
        self.ordered(item).saturating_sub(promised)
    }

    /// Взять столько штук, сколько есть.
    pub(in crate::world) fn take_out(&mut self, parcel: Stack) -> Stack {
        let mut left = parcel.count;
        let slots = self.chest.iter_mut().flat_map(|chest| &mut chest.slots);
        for slot in slots.filter(|slot| slot.item == parcel.item) {
            left -= slot.take(left).count;
        }
        Stack::new(parcel.item, parcel.count - left)
    }

    /// Первая строка хозяина, которой ещё не хватает.
    fn open_row(&self) -> Option<usize> {
        let mut own = self.orders()?.own();
        let short = own.find(|(_, row)| self.count_of(row.item) < row.count);
        short.map(|(place, _)| place)
    }

    /// Строка на табличке: чего не хватает, а набрано всё — первая.
    pub fn shown_row(&self) -> Option<usize> {
        let first = || Some(self.orders()?.own().next()?.0);
        self.open_row().or_else(first)
    }

    /// Все заказы хозяина набраны, и хоть один есть.
    pub fn is_filled(&self) -> bool {
        self.shown_row().is_some() && self.open_row().is_none()
    }

    /// Заказ хозяина есть, но не набран.
    pub(in crate::world) fn is_short(&self) -> bool {
        self.open_row().is_some()
    }
}

impl GameWorld {
    pub(super) fn orders_mut(&mut self, i: usize) -> &mut Orders {
        match &mut self.place_mut(i).job {
            Job::Box(orders) => orders,
            other => unreachable!("не ящик заказа: {other:?}"),
        }
    }

    /// Обещать ящику вещь или снять обещание. Ящик могли снять.
    pub(super) fn with_orders(&mut self, cell: Cell, change: impl FnOnce(&mut Orders)) {
        let found = self.building_at(cell);
        let found = found.filter(|&n| self.buildings[n].orders().is_some());
        if let Some(n) = found {
            change(self.orders_mut(n));
        }
    }

    // ------------------------------------------------------------------ НЕХВАТКА МАСТЕРА

    /// Раз в секунду ящик дописывает строки на припасы, которых не хватает мастерам рядом.
    pub(super) fn run_box(&mut self, i: usize) {
        if tick(&mut self.orders_mut(i).derive_wait, DERIVE) {
            self.derive_box(i);
        }
    }

    fn derive_box(&mut self, i: usize) {
        let need = self.derive_orders(i);
        self.orders_mut(i).place_auto(need);
    }

    /// То же все ящики разом: хозяйство на бумаге спрашивает их перед каждым своим шагом.
    pub(super) fn derive_boxes(&mut self) {
        for i in 0..self.buildings.len() {
            if self.buildings[i].orders().is_some() {
                self.derive_box(i);
            }
        }
    }

    /// Верстаки, которые берут припасы и из этого ящика, ряд за рядом.
    fn benches_near(&self, i: usize) -> Vec<usize> {
        let from = self.buildings[i].cell;
        let works = |(n, building): (usize, &Building)| {
            let cell = building.cell;
            let near = super::gap(cell, from) <= WORK_CHEST_CELLS;
            let has_queue = |n| self.bench(n).is_some_and(|bench| !bench.queue.is_empty());
            let works = near && has_queue(n) && self.own_chests(n).contains(&i);
            works.then_some((cell.y, cell.x, n))
        };
        let mut found: Vec<_> = self
            .buildings
            .iter()
            .enumerate()
            .filter_map(works)
            .collect();
        found.sort_unstable();
        found.into_iter().map(|(.., n)| n).collect()
    }

    /// Каких припасов не хватает на заказы хозяина и сколько держать в ящике. Сначала припасы
    /// мастеров, потом припасы тех, кто эти припасы делает.
    fn derive_orders(&self, i: usize) -> Vec<(Item, u32)> {
        let holds = &self.buildings[i];
        let Some(orders) = holds.orders() else {
            return Vec::new();
        };
        let benches = self.benches_near(i);
        let mut need: Vec<(Item, u32)> = Vec::new();
        let count = |need: &[(Item, u32)], item| {
            let known = need.iter().find(|&&(other, _)| other == item);
            known.map_or(0, |&(_, count)| count)
        };
        let mut asked: Vec<Item> = orders.own().map(|(_, row)| row.item).collect();
        for link in 0..LINKS {
            let mut found = Vec::new();
            for &n in &benches {
                let queue = self.bench(n).map_or(&[][..], |bench| &bench.queue);
                for &item in queue.iter().filter(|item| asked.contains(item)) {
                    // Заказ хозяина мастер выполняет для ближнего ящика, ему и заказывать припас.
                    if link == 0 && self.order_boxes(n, item).first() != Some(&i) {
                        continue;
                    }
                    let Some(recipe) = self.sample_recipe(item) else {
                        continue;
                    };
                    let left = if link == 0 {
                        holds.wanted(item)
                    } else {
                        let ready = holds.count_of(item) + orders.promised(item);
                        count(&need, item).saturating_sub(ready)
                    };
                    let times = left.div_ceil(u32::from(recipe.amount).max(1));
                    for &(part, each) in recipe.inputs() {
                        if part == item || orders.is_own(part) || !can_order(part) {
                            continue;
                        }
                        let near = self.supply_near(n, part);
                        let elsewhere = near.saturating_sub(holds.count_of(part));
                        let short = (times * u32::from(each)).saturating_sub(elsewhere);
                        if short == 0 {
                            continue;
                        }
                        let total = (count(&need, part) + short).min(Orders::MOST);
                        match need.iter_mut().find(|(other, _)| *other == part) {
                            Some((_, count)) => *count = total,
                            None => need.push((part, total)),
                        }
                        found.push(part);
                    }
                }
            }
            asked = found;
        }
        need
    }

    // ------------------------------------------------------------------ НОСИЛЬЩИК

    /// Сундуки и ящики червя зоны, откуда носильщик берёт: свои и ничьи, ближние по шагам первыми.
    /// Замочек, запас соседа и чужие заказы он не трогает.
    pub(super) fn sources(&self, i: usize, pail: usize) -> Vec<usize> {
        let owner = self.place(i).owner;
        let zone = self.pail_zone(pail);
        let near = |(n, building): (usize, &Building)| {
            let chest = building.chest.as_ref()?;
            let lends = building.kind != Kind::OrderBox
                && !chest.locked
                && !self.is_neighbors(building)
                && (chest.owner.is_none() || chest.owner == owner);
            let Cell { x, y } = building.cell;
            let steps = zone.steps(building.cell).filter(|_| lends)?;
            Some((steps, x, y, n))
        };
        let built = self.buildings.iter().enumerate();
        let mut found: Vec<_> = built.filter_map(near).collect();
        found.sort_unstable();
        found.into_iter().map(|(.., n)| n).collect()
    }

    /// Что и откуда нести: недостающее по порядку строк, из ближнего сундука, где оно есть.
    pub(super) fn find_errand(&self, i: usize) -> Result<(Cell, Stack), Why> {
        let holds = &self.buildings[i];
        let orders = holds.orders().filter(|_| self.is_hiring(i));
        let (Some(orders), Some(pail)) = (orders, self.linked_pail(i)) else {
            return Err(Why::Nothing);
        };
        let mut sources = None;
        for &Order { item, .. } in orders.rows.iter().flatten() {
            let need = holds.wanted(item).min(CARRIER_LOAD as u32);
            if need == 0 {
                continue;
            }
            let sources = sources.get_or_insert_with(|| self.sources(i, pail));
            for &n in sources.iter() {
                let have = self.buildings[n].count_of(item);
                if have > 0 {
                    return Ok((self.buildings[n].cell, Stack::new(item, need.min(have))));
                }
            }
        }
        Err(match sources {
            Some(_) => Why::Nothing,
            None => Why::Done,
        })
    }

    pub(super) fn go_fetching(&mut self, i: usize) {
        let (from, errand) = match self.find_errand(i) {
            Ok(found) => found,
            Err(why) => return self.turn_to(i, Duty::Idle, Some(why)),
        };
        let orders = self.orders_mut(i);
        orders.promise(errand);
        (orders.source, orders.errand) = (Some(from), errand);
        orders.cargo = Stack::EMPTY;
        let cell = self.buildings[i].cell;
        let trip = (from.x - cell.x, from.y - cell.y);
        let road = self.set_out(i, trip) as i32;
        let cells = if road > 0 {
            road
        } else {
            trip.0.abs() + trip.1.abs()
        };
        self.leave(i, CARRIER_BASE + CARRIER_PER_CELL * f64::from(cells));
    }

    /// У сундука: взять обещанное или сколько там осталось.
    pub(super) fn take_errand(&mut self, i: usize) {
        let Orders { source, errand, .. } = *self.orders_mut(i);
        let found = source.and_then(|cell| self.building_at(cell));
        let cargo = found.map_or(Stack::EMPTY, |n| self.buildings[n].take_out(errand));
        if !cargo.is_empty() {
            self.hear_place(i, Sound::Pickup, -14., 0.95);
        }
        let orders = self.orders_mut(i);
        orders.unpromise(Stack::new(errand.item, errand.count - cargo.count));
        (orders.errand.count, orders.cargo) = (cargo.count, cargo);
    }

    /// Дома: в ящик — сколько он ещё ждёт, лишнее — в сундуки рядом или на землю.
    pub(super) fn deliver(&mut self, i: usize) {
        let orders = self.orders_mut(i);
        let cargo = take(&mut orders.cargo);
        orders.close_errand();
        if cargo.is_empty() {
            return;
        }
        orders.errand = Stack::EMPTY;
        let left = self.buildings[i].stow(&self.catalog, cargo);
        self.count_moved(i, cargo.count - left.count);
        let left = self.stow_into(self.stow_order(i), left);
        self.put_out(i, left, false);
        self.hear_place(i, Sound::Place, -14., 1.1);
    }

    /// Ходку прервали: обещание снято, а то, что в лапах, — на землю у ящика.
    pub(super) fn drop_errand(&mut self, i: usize, removed: bool) {
        let orders = self.orders_mut(i);
        let cargo = take(&mut orders.cargo);
        orders.close_errand();
        self.put_out(i, cargo, removed);
    }

    // ------------------------------------------------------------------ ОКНО

    /// Что игрок может заказать в этой строке: то, что держал в лапах, что умеет делать и что лежит
    /// в самом ящике. Первой в занятой строке идёт [`Item::NONE`] — «убрать заказ».
    pub fn order_choices(&self, i: usize, row: usize) -> Vec<Item> {
        let holds = &self.buildings[i];
        let known = self.known();
        let recipes = self.catalog.recipes().iter();
        let made = recipes.filter(|recipe| self.catalog.unlocked(recipe, &known));
        let slots = holds.chest.iter().flat_map(|chest| &chest.slots);
        let lying = slots.filter(|slot| !slot.is_empty()).map(|slot| slot.item);
        let made = made.map(|recipe| recipe.out);
        let now = holds
            .orders()
            .and_then(|orders| orders.rows.get(row)?.as_ref());
        // Нынешняя вещь остаётся в списке, даже если игрок её не знает.
        let now = now.map(|order| order.item);
        let known = self.bag.seen.iter().chain(made).chain(lying);
        let mut items: Vec<Item> = known.filter(|&item| can_order(item)).chain(now).collect();
        items.sort_unstable_by_key(|item| item.0);
        items.dedup();
        if now.is_some() {
            items.insert(0, Item::NONE);
        }
        items
    }

    /// Выбрать вещь для строки. [`Item::NONE`] — убрать заказ. Ответ — слова для окна.
    pub fn choose_order(&mut self, i: usize, row: usize, item: Item) -> String {
        if item == Item::NONE {
            let gone = self.orders_mut(i).rows[row].take();
            return gone.map_or(String::new(), |gone| {
                let name = self.catalog.item_name(gone.item).to_lowercase();
                format!("Заказ снят: {name}.")
            });
        }
        if !can_order(item) {
            return NO_ORDER.into();
        }
        let name = self.catalog.item_name(item).to_lowercase();
        let orders = self.orders_mut(i);
        if let Some(other) = orders.row_of(item).filter(|&other| other != row) {
            if orders.is_own(item) {
                return format!("Вещь «{name}» уже заказана в соседней ячейке: число меняй там.");
            }
            // Ту же вещь ящик заказал сам, теперь её заказывает хозяин.
            orders.rows[other] = None;
        }
        let same = orders.rows[row].filter(|order| order.item == item && !order.auto);
        let order = same.unwrap_or(Order {
            item,
            count: Orders::USUAL,
            auto: false,
        });
        orders.rows[row] = Some(order);
        let count = order.count;
        // Обещать «несут и делают» можно, только если есть кому.
        let short = self.buildings[i].count_of(item) < count;
        let trouble = short.then(|| self.order_trouble(i, item)).flatten();
        match trouble {
            Some(why) => format!("Заказ: {name} × {count}. Пока не несут: {why}."),
            None => format!(
                "Заказ: {name} × {count}. Работники рядом несут и делают, пока не станет столько."
            ),
        }
    }

    /// Больше или меньше: число шагает по лесенке, «меньше» на единице снимает заказ. Строка,
    /// которую дописал ящик, становится хозяйской.
    pub fn step_order(&mut self, i: usize, row: usize, more: bool) -> String {
        let Some(order) = self.orders_mut(i).rows[row] else {
            return "Сначала положи в ячейку ряда вещь из рюкзака: это образец заказа.".into();
        };
        let name = self.catalog.item_name(order.item).to_lowercase();
        let next = if more {
            STEPS.into_iter().find(|&step| step > order.count)
        } else {
            STEPS.into_iter().rev().find(|&step| step < order.count)
        };
        let is_last = more && next.is_none();
        let row = &mut self.orders_mut(i).rows[row];
        *row = next.or(is_last.then_some(order.count)).map(|count| Order {
            count,
            auto: false,
            ..order
        });
        match next {
            Some(count) => format!("Заказ: {name} × {count}."),
            None if more => format!("Больше {} в один ящик не заказать.", Orders::MOST),
            None => format!("Заказ снят: {name}."),
        }
    }
}
