//! Трюм котолёта: груз, который котик везёт в соседний мир (scripts/world/world_hold.gd). Рюкзак между мирами не летит,
//! летит трюм: у каждого котика свой отсек на четыре стопки, и собирают его в кабине, у ящика рядом с дверцей.
//!
//! Летит отсек вместе с котиком, в [`Departure`](super::Departure): запись о грузе кладёт в общую папку сервер
//! (engine/server/src/links.rs). В том мире её находит другой сервер, и груз приходит ходом, как всё, чего мир не видит
//! сам. Котика тогда может и не быть: отсек ждёт его в файле мира.

use super::{GameWorld, Voyage};
use crate::{
    catalog::Item,
    godot::Variant,
    inventory::{stow, Stack},
    state::State,
    world::{stack_of, work::words::plural, STEP},
};
use alloc::{collections::BTreeMap, format, string::String, vec::Vec};

/// Стопок в одном отсеке. Прилететь может и больше: лишь бы ничего не пропало.
const SLOTS: usize = 4;
const STACKS: [&str; 3] = ["стопка", "стопки", "стопок"];
/// О грузе говорят через столько секунд игры. Вошедший получает мир не сразу, и слов первых ходов он бы не увидел.
const TELLS: f64 = 2.0;

/// Отсеки котиков по номеру профиля. Пустых среди них нет.
#[derive(Clone, Debug, Default, State)]
pub struct Holds {
    rows: BTreeMap<i64, Vec<Stack>>,
    /// Кому груз пришёл, а он об этом ещё не знает, и сколько секунд его игры осталось ждать.
    news: BTreeMap<i64, f64>,
}

impl Holds {
    pub(super) fn of(&self, uid: i64) -> &[Stack] {
        self.rows.get(&uid).map_or(&[], Vec::as_slice)
    }

    /// Груз этого котика улетает вместе с ним.
    pub(super) fn ship(&mut self, uid: i64) -> Vec<Stack> {
        self.news.remove(&uid);
        self.rows.remove(&uid).unwrap_or_default()
    }

    fn make_over(&mut self, from: i64, to: i64) {
        let row = self.ship(from);
        if !row.is_empty() {
            self.rows.entry(to).or_default().extend(row);
        }
    }

    fn keep(&mut self, uid: i64, mut row: Vec<Stack>) {
        row.retain(|stack| !stack.is_empty());
        if row.is_empty() {
            self.rows.remove(&uid);
        } else {
            self.rows.insert(uid, row);
        }
    }

    /// Раздел `holds` файла: `[[номер профиля, [[вещь, сколько], …]], …]`. У семечка третьим числом — его дерево.
    pub(super) fn read(file: &[Variant]) -> Self {
        let mut holds = Self::default();
        for row in file {
            let [uid, stacks] = row.as_array().unwrap_or_default() else {
                continue;
            };
            let number = |line: &[Variant], i: usize| line.get(i).and_then(Variant::as_int);
            let stacks = stacks.as_array().unwrap_or_default().iter();
            let stacks = stacks.filter_map(|line| {
                let line = line.as_array()?;
                let (item, count) = (number(line, 0)?, number(line, 1)?);
                Some(stack_of(item, count, number(line, 2).unwrap_or(0)))
            });
            if let Some(uid) = uid.as_int() {
                holds.keep(uid, stacks.collect());
            }
        }
        holds
    }

    /// `None` — трюм пуст, и раздела в файле нет.
    pub(super) fn save(&self) -> Option<Variant> {
        let line = |stack: &Stack| -> Variant {
            let numbers = [i64::from(stack.item.0), stack.count.into(), stack.dna];
            let long = if stack.dna == 0 { 2 } else { 3 };
            numbers[..long].iter().copied().map(Variant::from).collect()
        };
        let row = |(&uid, stacks): (&i64, &Vec<Stack>)| -> Variant {
            let stacks = stacks.iter().map(line).collect::<Variant>();
            [Variant::from(uid), stacks].into_iter().collect()
        };
        (!self.rows.is_empty()).then(|| self.rows.iter().map(row).collect())
    }
}

impl Voyage {
    /// Груз котика `from` теперь везёт котик `to`.
    pub(in crate::world) fn make_over(&mut self, from: i64, to: i64) {
        self.holds.make_over(from, to);
    }

    /// Что лежит в отсеке этого котика.
    pub fn hold_of(&self, uid: i64) -> &[Stack] {
        self.holds.of(uid)
    }
}

impl GameWorld {
    /// Почему эту вещь не возят к соседям. `None` — возят.
    fn unshipped(&self, item: Item) -> Option<&'static str> {
        if item.is_own() {
            return Some("Блоки этого мира в других мирах — другие: их в трюм не берут.");
        }
        if !self.catalog.can_order(item) {
            return Some("Это в другой мир не возят.");
        }
        // Слетал в «Космосклон» — и привёз бы домой элитры мимо всей цепочки.
        let kit = self.host_kit();
        let mut gifts = kit.own.iter().flatten().chain(&kit.extra);
        let is_gift = gifts.any(|(gift, _)| *gift == item);
        is_gift.then_some("Это мир дарит новичкам — отсюда его не вывозят.")
    }

    /// Что сделает E у ящика (`Voyage.hold_hint`).
    pub(super) fn hold_words(&self) -> String {
        let held = self.bag.selected_stack();
        let row = self.voyage.hold_of(self.uid);
        let name = |stack: &Stack| self.catalog.item_name(stack.item);
        match self.unshipped(held.item) {
            _ if held.is_empty() => {}
            None => return format!("[E] — положить в трюм: {} ×{}", name(&held), held.count),
            Some(why) if row.is_empty() => return why.into(),
            Some(_) => {}
        }
        match row {
            [] => "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E".into(),
            [one] => format!("[E] — забрать из трюма: {} ×{}", name(one), one.count),
            many => {
                let count = many.len();
                let stacks = plural(count as i64, STACKS);
                format!("[E] — забрать из трюма всё: {count} {stacks}")
            }
        }
    }

    /// E у ящика: с вещью в лапе — положить её стопку, с пустой лапой — забрать всё. В лапе то, чего к соседям не
    /// возят, — груз отдадут и так: в «Космосклоне» подарками новичкам занят весь быстрый ряд, и пустой лапы там нет.
    pub(in crate::world) fn use_hold(&mut self) -> String {
        let held = self.bag.selected_stack();
        let has_cargo = !self.voyage.hold_of(self.uid).is_empty();
        match self.unshipped(held.item) {
            _ if held.is_empty() => self.unload_hold(),
            None => self.load_hold(held),
            Some(_) if has_cargo => self.unload_hold(),
            Some(why) => why.into(),
        }
    }

    fn load_hold(&mut self, held: Stack) -> String {
        let mut row = self.voyage.hold_of(self.uid).to_vec();
        row.resize(row.len().max(SLOTS), Stack::EMPTY);
        let left = stow(&self.catalog, &mut row, held);
        let moved = held.count - left.count;
        if moved == 0 {
            let stacks = plural(SLOTS as i64, STACKS);
            return format!("Трюм полон: {SLOTS} {stacks}. Забери что-нибудь — E с пустой лапой.");
        }
        let slot = self.bag.selected;
        self.bag.slots[slot].take(moved);
        self.voyage.holds.keep(self.uid, row);
        let name = self.catalog.item_name(held.item);
        format!("В трюме: {name} ×{moved}. Полетишь в другой мир — груз полетит с тобой.")
    }

    fn unload_hold(&mut self) -> String {
        let row = self.voyage.holds.ship(self.uid);
        if row.is_empty() {
            return "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E у трюма.".into();
        }
        let mut got = 0;
        let mut stays = Vec::new();
        for stack in row {
            let left = self.bag.add(&self.catalog, stack);
            got += i64::from(left.count < stack.count);
            stays.push(left);
        }
        self.voyage.holds.keep(self.uid, stays);
        if self.voyage.hold_of(self.uid).is_empty() {
            let stacks = plural(got, STACKS);
            format!("Из трюма — всё тебе: {got} {stacks}.")
        } else {
            "Рюкзак полон — часть груза осталась в трюме.".into()
        }
    }

    /// Груз этого котика прилетел или вернулся с дороги. Чего в этом мире нет, того не берут.
    pub fn stow_cargo(&mut self, uid: i64, cargo: &[Stack]) {
        let mut row = self.voyage.hold_of(uid).to_vec();
        let known = cargo
            .iter()
            .filter(|stack| self.catalog.can_order(stack.item));
        for stack in known.filter(|stack| !stack.item.is_own() && !stack.is_empty()) {
            // Семечко помнит своё дерево и здесь, а у прочих вещей памяти нет, что бы ни написали в записи.
            let stack = stack_of(stack.item.0.into(), stack.count.into(), stack.dna);
            let whole = u32::from(self.catalog.item(stack.item).stack).max(1);
            let more = stack.count.div_ceil(whole) as usize;
            row.resize(row.len() + more, Stack::EMPTY);
            stow(&self.catalog, &mut row, stack);
        }
        if row.iter().any(|stack| !stack.is_empty()) {
            self.voyage.holds.news.insert(uid, TELLS);
        }
        self.voyage.holds.keep(uid, row);
    }

    /// Сказать котикам, что в трюме их ждёт груз: он прилетел или вернулся, пока игрока не было.
    pub(in crate::world) fn tell_cargo(&mut self) {
        let mut news = core::mem::take(&mut self.voyage.holds.news);
        news.retain(|&uid, left| {
            if self.seat_of(uid).is_none() {
                return true;
            }
            *left -= STEP;
            if *left > 0. {
                return true;
            }
            let count = self.voyage.hold_of(uid).len();
            let stacks = plural(count as i64, STACKS);
            let words = format!(
                "В трюме котолёта твой груз: {count} {stacks}. Зайди в кабину — E у ящика «Трюм»."
            );
            self.tell_one(uid, &words);
            false
        });
        self.voyage.holds.news = news;
    }
}
