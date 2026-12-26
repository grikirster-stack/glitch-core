//! Верстак (scripts/machines/work_bench.gd): мастер делает то же, что герой лапками, из припасов
//! сундуков рядом и кладёт готовое туда же. Что делать, говорит очередь образцов: заказанное и ещё не
//! набранное — раньше, остальное — по кругу, по одной вещи.
//!
//! Дальний заказ: сундук у верстака стоит и у опоры канатки, а вещь ждёт ящик другой станции. Мастер
//! делает её, пока гондоле есть что везти, и кладёт в этот сундук.

use super::{freight::Far, Cell, Duty, GameWorld, Job, Variant, Why, SELF};
use crate::{
    catalog::{balance::BENCH_EVERY, Item, Machine as Kind, Recipe},
    godot::Dictionary,
    inventory::Stack,
    sound::Sound,
};
use alloc::vec::Vec;
use core::mem::take;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Bench {
    /// Образцы, по порядку и без повторов.
    pub queue: Vec<Item>,
    /// Что мастер делает сейчас, а стоит — о чём его забота.
    pub sample: Item,
    /// Чего сейчас не хватает в сундуках.
    pub missing: Item,
    /// Нынешний образец заказан.
    is_ordered: bool,
    /// Что он делал про запас в прошлый раз: такие образцы идут по кругу.
    turn: Item,
    /// Вещь в работе и припасы, которые на неё взяты.
    pub(super) making: Stack,
    taken: Vec<Stack>,
    /// Ящик, которому она обещана, и сундук у опоры, куда ляжет для дальнего заказа.
    promised: Option<Cell>,
    far: Option<Cell>,
}

impl Bench {
    /// Сколько образцов помнит верстак.
    pub const QUEUE: usize = 4;

    pub(super) fn read(saved: &Variant) -> Self {
        let item = |id: &Variant| super::super::item(id.as_int().unwrap_or(0));
        let sample = super::super::item(saved.int("sample", 0));
        let queue = match saved.get("queue").and_then(Variant::as_array) {
            Some(queue) => queue.iter().map(item).collect(),
            None => [sample].into(),
        };
        let mut bench = Self::default();
        bench.set_queue(queue);
        if bench.queue.contains(&sample) {
            bench.sample = sample;
        }
        // Работу прервал выход из игры: припасы вернутся в сундук на первом же шаге.
        let taken = saved.get("taken").and_then(Variant::as_dictionary);
        let taken = taken.map_or(&[][..], |taken| &taken.0);
        let taken = taken.iter().map(|(id, count)| {
            let count = count.as_int().unwrap_or(0).clamp(1, 99);
            Stack::new(item(id), count as u32)
        });
        bench.taken = taken.filter(|part| part.item != Item::NONE).collect();
        bench
    }

    pub(super) fn save(&self, file: &mut Variant) {
        let sample = Some(self.sample).filter(|&item| item != Item::NONE);
        file.set_or_drop("sample", sample.map(|item| item.0));
        let queue = || self.queue.iter().map(|item| item.0).collect::<Variant>();
        file.set_or_drop("queue", (self.queue.len() > 1).then(queue));
        let part = |part: &Stack| (part.item.0.into(), part.count.into());
        let taken = || Variant::Dictionary(Dictionary(self.taken.iter().map(part).collect()));
        file.set_or_drop("taken", (!self.making.is_empty()).then(taken));
    }

    /// Верстак в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> Vec<i64> {
        let id = |item: &Item| i64::from(item.0);
        let mut queue = [Item::NONE; Self::QUEUE];
        for (slot, item) in queue.iter_mut().zip(&self.queue) {
            *slot = *item;
        }
        let parts = self.taken.iter().map(|part| i64::from(part.count));
        let now = [
            id(&self.missing),
            self.making.count.into(),
            id(&self.turn),
            parts.sum(),
        ];
        queue.iter().map(id).chain(now).collect()
    }

    /// Нынешний образец остаётся, если он есть и в новой очереди.
    fn set_queue(&mut self, items: Vec<Item>) {
        self.queue.clear();
        for item in items {
            if item.is_made() && self.queue.len() < Self::QUEUE && !self.queue.contains(&item) {
                self.queue.push(item);
            }
        }
        if !self.queue.contains(&self.sample) {
            self.sample = self.queue.first().copied().unwrap_or(Item::NONE);
            self.missing = Item::NONE;
        }
    }

    /// Пока вещь в работе, образец не меняется.
    fn pick(&mut self, item: Item, is_ordered: bool) {
        if self.making.is_empty() {
            (self.sample, self.is_ordered) = (item, is_ordered);
        }
    }

    /// Следующий за тем, что мастер делал про запас в прошлый раз.
    fn next_free(&self, free: &[Item]) -> Item {
        let last = self.queue.iter().position(|&item| item == self.turn);
        let from = last.map_or(0, |last| last + 1);
        let circle = self.queue.iter().cycle().skip(from);
        let mut circle = circle.take(self.queue.len());
        let next = circle.find(|item| free.contains(item));
        next.copied().unwrap_or(Item::NONE)
    }
}

impl GameWorld {
    pub fn bench(&self, i: usize) -> Option<&Bench> {
        match &self.workplace(i)?.job {
            Job::Bench(bench) => Some(bench),
            _ => None,
        }
    }

    fn bench_mut(&mut self, i: usize) -> &mut Bench {
        match &mut self.place_mut(i).job {
            Job::Bench(bench) => bench,
            other => unreachable!("не верстак: {other:?}"),
        }
    }

    /// Рецепт, по которому мастер сделает вещь.
    pub fn sample_recipe(&self, item: Item) -> Option<&Recipe> {
        self.catalog.recipe_of(item, &self.known())
    }

    /// Хранилища, откуда мастер берёт припасы: сундуки рядом, ящики заказа и ящики червя.
    fn stores(&self, i: usize) -> impl Iterator<Item = usize> + '_ {
        let owner = self.place(i).owner.unwrap_or(SELF);
        let near = self.stores_near(self.buildings[i].cell).into_iter();
        near.filter(move |&n| {
            let building = &self.buildings[n];
            let chest = building.chest.as_ref();
            !self.is_neighbors(building) && chest.is_some_and(|chest| chest.gives_to(owner))
        })
    }

    /// Сколько такого припаса у мастера под рукой.
    pub(super) fn supply_near(&self, i: usize, item: Item) -> u32 {
        let near = self.stores(i);
        near.map(|n| self.buildings[n].count_of(item)).sum()
    }

    /// Дело есть, когда в очереди есть образец, на который хватает припасов, а готовому есть место.
    /// Заказанное мастер делает, пока его меньше, чем просили.
    pub(super) fn bench_why(&mut self, i: usize) -> Option<Why> {
        self.bench_mut(i).missing = Item::NONE;
        let queue = self.bench_mut(i).queue.clone();
        let Some(&first) = queue.first() else {
            self.bench_mut(i).pick(Item::NONE, false);
            return Some(Why::NoTarget);
        };
        if self.own_chests(i).is_empty() {
            self.bench_mut(i).pick(first, false);
            return Some(Why::NoChest);
        }
        let mut free = Vec::new();
        // Первый образец, который стоит не из-за набранного заказа: о нём мастер и скажет.
        let mut stuck = None;
        for item in queue {
            match self.sample_why(i, item) {
                Ok(true) => {
                    self.bench_mut(i).pick(item, true);
                    return None;
                }
                Ok(false) => free.push(item),
                Err((Why::Done, _)) => {}
                Err((why, lack)) => _ = stuck.get_or_insert((item, why, lack)),
            }
        }
        let bench = self.bench_mut(i);
        if !free.is_empty() {
            bench.pick(bench.next_free(&free), false);
            return None;
        }
        let Some((item, why, lack)) = stuck else {
            bench.pick(first, false);
            return Some(Why::Done);
        };
        bench.pick(item, false);
        bench.missing = lack;
        Some(why)
    }

    /// Стоит ли мастер потому, что в сундуках кончились припасы.
    pub(in crate::world) fn is_bench_idle(&mut self, i: usize) -> bool {
        self.bench_why(i) == Some(Why::Nothing)
    }

    /// Можно ли делать образец прямо сейчас: `true` — его ждёт заказ. `Err` — почему нельзя и чего
    /// не хватает.
    fn sample_why(&self, i: usize, item: Item) -> Result<bool, (Why, Item)> {
        let stop = |why| Err((why, Item::NONE));
        let Some(recipe) = self.sample_recipe(item) else {
            return stop(Why::NoTarget);
        };
        let left = self.orders_left(i, item);
        if left == Some(0) {
            return stop(Why::Done);
        }
        let lacks = |&&(part, need): &&(Item, u16)| self.supply_near(i, part) < need.into();
        if let Some(&(part, _)) = recipe.inputs().iter().find(lacks) {
            return Err((Why::Nothing, part));
        }
        let fits = if left.is_some() {
            self.wanting_box(i, item).is_some() || self.far_spot(i, item).is_some()
        } else {
            self.chest_for(i, item).is_some()
        };
        if fits {
            Ok(left.is_some())
        } else {
            stop(Why::ChestFull)
        }
    }

    /// Сколько вещи ещё ждут заказы, которые видит мастер: рядом и дальний. `None` — её никто не
    /// заказывал.
    pub(super) fn orders_left(&self, i: usize, item: Item) -> Option<u32> {
        let near = self.order_left(i, item);
        match self.far_order(i, item) {
            Some(far) => Some(near.unwrap_or(0) + far.left),
            None => near,
        }
    }

    /// Ближний ящик, где вещь ждут и где ей есть место.
    fn wanting_box(&self, i: usize, item: Item) -> Option<usize> {
        let mut boxes = self.order_boxes(i, item).into_iter();
        boxes.find(|&n| self.takes_item(n, item))
    }

    /// Куда класть вещь по дальнему заказу и какому ящику её обещать.
    fn far_spot(&self, i: usize, item: Item) -> Option<(Cell, usize)> {
        let Far { spot, boxes, left } = self.far_order(i, item)?;
        let spot = spot.filter(|_| left > 0)?;
        let mut boxes = boxes.into_iter();
        let to = boxes.find(|&n| self.buildings[n].wanted(item) > 0)?;
        Some((self.buildings[spot].cell, to))
    }

    pub(super) fn go_crafting(&mut self, i: usize) {
        if let Some(why) = self.bench_why(i) {
            return self.turn_to(i, Duty::Idle, Some(why));
        }
        let bench = self.bench_mut(i);
        let item = bench.sample;
        if !bench.is_ordered {
            bench.turn = item;
        }
        let Some(&recipe) = self.sample_recipe(item) else {
            return;
        };
        // Кому вещь, решаем до того, как взять припасы: они могут лежать в том же ящике.
        let near = self.wanting_box(i, item);
        let far = near.map_or_else(|| self.far_spot(i, item), |_| None);
        let to = near.or(far.map(|(_, to)| to));
        let to = to.map(|to| self.buildings[to].cell);
        let parts = recipe.inputs().iter();
        let taken = parts.map(|&(part, need)| self.take_near(i, Stack::new(part, need.into())));
        let taken = taken.collect();
        let making = Stack::new(item, recipe.amount.into());
        let bench = self.bench_mut(i);
        (bench.taken, bench.making) = (taken, making);
        (bench.promised, bench.far) = (to, far.map(|(spot, _)| spot));
        if let Some(cell) = to {
            self.with_orders(cell, |orders| orders.promise(making));
        }
        self.set_out(i, (0, 0));
        self.leave(i, BENCH_EVERY);
    }

    /// Взять припас из хранилищ рядом, ближние первыми.
    fn take_near(&mut self, i: usize, need: Stack) -> Stack {
        let near: Vec<usize> = self.stores(i).collect();
        let mut left = need.count;
        for n in near {
            let part = Stack::new(need.item, left);
            left -= self.buildings[n].take_out(part).count;
        }
        need
    }

    /// Середина работы.
    pub(super) fn turn_craft(&mut self, i: usize) {
        self.hear_place(i, Sound::Pickup, -16., 0.8);
    }

    fn unpromise_craft(&mut self, i: usize) {
        let bench = self.bench_mut(i);
        let (making, promised) = (bench.making, bench.promised.take());
        if let Some(cell) = promised {
            self.with_orders(cell, |orders| orders.unpromise(making));
        }
    }

    /// Готово: в сундук у опоры для дальнего заказа, иначе в ящик, где ждут, и в сундуки рядом. Нет
    /// места — на землю.
    pub(super) fn store_craft(&mut self, i: usize) {
        self.unpromise_craft(i);
        let bench = self.bench_mut(i);
        let (making, far) = (take(&mut bench.making), bench.far.take());
        if making.is_empty() {
            return;
        }
        bench.taken.clear();
        let spot = far.and_then(|cell| self.building_at(cell));
        let spot = spot.filter(|n| {
            let is_box = self.buildings[*n].kind == Kind::OrderBox;
            !is_box && self.own_chests(i).contains(n)
        });
        let left = self.stow_into(spot.into_iter().collect(), making);
        let left = self.stow_into(self.stow_order(i), left);
        self.put_out(i, left, false);
        self.count_moved(i, making.count);
    }

    /// Работу прервали: обещание снято, а припасы вернутся в сундук на следующем шаге.
    pub(super) fn drop_craft(&mut self, i: usize) {
        self.unpromise_craft(i);
        let bench = self.bench_mut(i);
        bench.making = Stack::EMPTY;
        bench.far = None;
    }

    /// Припасы прерванной работы — обратно в сундуки рядом, как брали: и в ящик заказа сверх числа.
    pub(super) fn return_parts(&mut self, i: usize) {
        let bench = self.bench_mut(i);
        if !bench.making.is_empty() || bench.taken.is_empty() {
            return;
        }
        let near = self.own_chests(i);
        for part in take(&mut self.bench_mut(i).taken) {
            let left = near.iter().fold(part, |left, &n| self.put_back(n, left));
            self.put_out(i, left, false);
        }
    }

    /// Верстак снимают посреди работы: припасы ждут хозяина на земле.
    pub(super) fn spill_craft(&mut self, i: usize) {
        self.unpromise_craft(i);
        let bench = self.bench_mut(i);
        let making = take(&mut bench.making);
        let taken = take(&mut bench.taken);
        for part in taken.into_iter().filter(|_| !making.is_empty()) {
            self.put_out(i, part, true);
        }
    }

    // ------------------------------------------------------------------ ОБРАЗЕЦ

    /// Что игрок может выбрать в окне: [`Item::NONE`] — «без образца», дальше всё, что он умеет
    /// делать лапками, по порядку рецептов.
    pub(super) fn bench_choices(&self, bench: &Bench) -> Vec<Item> {
        let known = self.known();
        let mut items = [Item::NONE].to_vec();
        let recipes = self.catalog.recipes().iter();
        for recipe in recipes.filter(|recipe| self.catalog.unlocked(recipe, &known)) {
            if !items.contains(&recipe.out) {
                items.push(recipe.out);
            }
        }
        // Образцы, которые поставил другой хозяин мира, видны, даже если рецепт закрыт.
        let foreign = bench.queue.iter().filter(|item| !items.contains(item));
        let foreign: Vec<Item> = foreign.copied().collect();
        items.splice(1..1, foreign);
        items
    }

    /// Умеет ли игрок делать эту вещь лапками.
    pub(super) fn makes(&self, item: Item) -> bool {
        let recipe = self.sample_recipe(item);
        recipe.is_some_and(|recipe| self.catalog.unlocked(recipe, &self.known()))
    }

    pub(super) fn requeue(&mut self, i: usize, queue: Vec<Item>) {
        self.bench_mut(i).set_queue(queue);
    }
}
