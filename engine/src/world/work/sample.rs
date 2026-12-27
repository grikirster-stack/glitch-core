//! Образец (scripts/ui/sample_panel.gd): что возить тележке и что делать мастеру. Его выбирают из
//! списка в окне или показывают месту вещь из лапы.

use super::{Bench, Cart, GameWorld, Job, Workplace};
use crate::{catalog::Item, inventory::Stack, sound::Sound};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

/// «песок × 2» или «медный слиток × 2 и стекло»: последнее через «и».
pub(super) fn listed(mut names: Vec<String>) -> String {
    let last = names.pop().unwrap_or_default();
    if names.is_empty() {
        last
    } else {
        format!("{} и {last}", names.join(", "))
    }
}

impl GameWorld {
    /// Название вещи с маленькой буквы.
    pub(super) fn item_word(&self, item: Item) -> String {
        self.catalog.item_name(item).to_lowercase()
    }

    pub(super) fn item_words(&self, items: &[Item]) -> String {
        let names = items.iter().map(|&item| self.item_word(item));
        names.collect::<Vec<_>>().join(", ")
    }

    /// «Яблоко, Уголь и Стекло».
    pub(super) fn item_titles(&self, items: &[Item]) -> String {
        let names = items
            .iter()
            .map(|&item| self.catalog.item_name(item).to_owned());
        listed(names.collect())
    }

    /// Из чего делают образец.
    pub fn needs_words(&self, item: Item) -> String {
        let recipe = self.sample_recipe(item);
        let parts = recipe.map_or(&[][..], |recipe| recipe.inputs());
        let name = |&(part, count): &(Item, u16)| match count {
            1 => self.item_word(part),
            _ => format!("{} × {count}", self.item_word(part)),
        };
        listed(parts.iter().map(name).collect())
    }

    /// Поставит ли E вещь из лапы образцом сразу, без окна. Тележке годится то, что лежит в сундуке
    /// за ней, верстаку — то, что игрок умеет делать сам.
    pub fn samples(&self, i: usize, item: Item) -> bool {
        let Some(place) = self.workplace(i).filter(|_| item != Item::NONE) else {
            return false;
        };
        match &place.job {
            Job::Cart(cart) => {
                let lies = |n: usize| self.buildings[n].count_of(item) > 0;
                item == cart.only || self.cart_source(i).is_some_and(lies)
            }
            Job::Bench(bench) => !bench.queue.contains(&item) && self.makes(item),
            _ => false,
        }
    }

    /// Откроет ли E окно образца: место своё или ничьё, а в лапе не то, что оно возьмёт сразу.
    pub fn asks_sample(&self, i: usize) -> bool {
        let held = self.bag.selected_stack().item;
        let place = self.workplace(i).filter(|place| place.is_ours(self.uid));
        let asks = place.is_some_and(|place| matches!(place.job, Job::Cart(_) | Job::Bench(_)));
        asks && !self.samples(i, held)
    }

    /// Что показать в окне. Первым идёт [`Item::NONE`]: «всё подряд» у тележки, «без образца» у
    /// верстака.
    pub fn sample_choices(&self, i: usize) -> Vec<Item> {
        match self.workplace(i).map(|place| &place.job) {
            Some(Job::Cart(cart)) => self.cart_choices(i, cart),
            Some(Job::Bench(bench)) => self.bench_choices(bench),
            _ => Vec::new(),
        }
    }

    /// Вещи из сундука за тележкой, нынешний образец и вещи из рюкзака, каждая один раз.
    fn cart_choices(&self, i: usize, cart: &Cart) -> Vec<Item> {
        let source = self.cart_source(i);
        let source = source.and_then(|n| self.buildings[n].chest.as_ref());
        let stored = source.map_or(&[][..], |chest| &chest.slots);
        let full = |slot: &&Stack| !slot.is_empty();
        let items = |slots: &[Stack]| -> Vec<Item> {
            slots.iter().filter(full).map(|slot| slot.item).collect()
        };
        let mut choices = vec![Item::NONE];
        for item in [items(stored), vec![cart.only], items(&self.bag.slots)].concat() {
            if !choices.contains(&item) {
                choices.push(item);
            }
        }
        choices
    }

    /// Выбор в окне. Возвращает, что ответить.
    pub fn choose_sample(&mut self, i: usize, item: Item) -> String {
        let place = self.place(i);
        let whose = match place.nick.as_str() {
            "" => "другой игрок",
            nick => nick,
        };
        match &place.job {
            Job::Cart(_) if !place.is_ours(self.uid) => {
                format!("Груз выбирает хозяин тележки — {whose}.")
            }
            Job::Bench(_) if !place.is_ours(self.uid) => {
                format!("Образец выбирает хозяин верстака — {whose}.")
            }
            Job::Cart(cart) => self.choose_freight(i, cart.only, item),
            Job::Bench(bench) => self.choose_craft(i, bench.queue.clone(), item),
            _ => String::new(),
        }
    }

    fn choose_freight(&mut self, i: usize, only: Item, item: Item) -> String {
        let name = self.item_word(item);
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
    fn choose_cargo(&mut self, i: usize, item: Item) {
        if let Job::Cart(cart) = &mut self.place_mut(i).job {
            cart.only = if cart.only == item { Item::NONE } else { item };
        }
        self.hurry(i);
        self.hear_place(i, Sound::Pickup, -10., 1.2);
    }

    /// Вещь, которой в очереди нет, встаёт в её конец, а та, что уже там, уходит.
    fn choose_craft(&mut self, i: usize, mut queue: Vec<Item>, item: Item) -> String {
        let known = queue.iter().position(|&other| other == item);
        if item == Item::NONE && queue.is_empty() {
            return "Образца и так нет: мастер ждёт.".into();
        } else if item == Item::NONE || known.is_some() {
            let many = queue.len() > 1;
            match known {
                Some(place) => _ = queue.remove(place),
                None => queue.clear(),
            }
            let left = self.item_words(&queue);
            let is_empty = queue.is_empty();
            self.requeue(i, queue);
            self.hear_place(i, Sound::Pickup, -12., 0.9);
            return if !is_empty {
                let name = self.item_word(item);
                format!("Из очереди убрано: {name}. В очереди: {left}.")
            } else if many {
                "Очередь пуста: мастер ждёт, пока не выберешь образец.".into()
            } else {
                "Образец снят: мастер ждёт, пока не выберешь новый.".into()
            };
        } else if !self.makes(item) {
            return self.cannot_make(item);
        } else if queue.len() >= Bench::QUEUE {
            return format!(
                "В очереди уже {} вещи: нажми на любую из них — она уйдёт из очереди.",
                Bench::QUEUE
            );
        }
        queue.push(item);
        let place = queue.len();
        self.requeue(i, queue);
        self.hear_place(i, Sound::Pickup, -10., 1.2);
        self.hurry(i);
        if place == 1 {
            return self.new_sample(item, "");
        }
        let (name, needs) = (self.catalog.item_name(item), self.needs_words(item));
        format!(
            "{name} — в очереди под номером {place} (нужно: {needs}). Заказанное мастер делает \
             раньше, остальное — по очереди."
        )
    }

    fn cannot_make(&self, item: Item) -> String {
        let name = self.catalog.item_name(item);
        format!("{name} на верстаке не сделать: образец — вещь, которую ты умеешь делать лапками.")
    }

    fn new_sample(&self, item: Item, instead: &str) -> String {
        let (name, needs) = (self.catalog.item_name(item), self.needs_words(item));
        format!(
            "Образец — {name}{instead}. Мастеру нужно: {needs} — клади в сундук рядом, готовое \
             появится там же."
        )
    }

    /// Котик, который стоит без дела, возьмётся за новый образец сразу.
    fn hurry(&mut self, i: usize) {
        let place = self.place_mut(i);
        if place.duty == super::Duty::Idle {
            place.timer = place.timer.min(0.2);
        }
    }

    /// Показать месту вещь из лапы. `None` — она ему не образец.
    pub(super) fn show_sample(&mut self, i: usize, held: Item) -> Option<String> {
        if !self.samples(i, held) || !self.place(i).is_ours(self.uid) {
            return None;
        }
        if let Job::Bench(bench) = &self.place(i).job {
            // Очередь — из одной этой вещи.
            let instead = if bench.queue.len() > 1 {
                ", вместо очереди"
            } else {
                ""
            };
            self.requeue(i, vec![held]);
            self.hear_place(i, Sound::Pickup, -10., 1.2);
            self.hurry(i);
            return Some(self.new_sample(held, instead));
        }
        self.choose_cargo(i, held);
        let Workplace { job, .. } = self.place(i);
        Some(match job {
            Job::Cart(cart) if cart.only != Item::NONE => {
                let name = self.item_word(cart.only);
                format!(
                    "Тележка возит только: {name}. Покажи ту же вещь ещё раз — и она снова \
                     повезёт всё подряд."
                )
            }
            _ => "Тележка снова возит всё подряд.".to_owned(),
        })
    }
}
