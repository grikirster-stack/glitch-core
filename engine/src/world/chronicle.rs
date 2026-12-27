//! Хроника мира, страница «Мир» журнала (scripts/world/chronicle.gd). Живёт в файле мира. Пока
//! ядро пишет в неё, кто нашёл секретный рецепт, кто поставил рекорд курорта, какое письмо сложили
//! и который сигнал ушёл к звёздам.

use super::GameWorld;
use crate::godot::{Dictionary, Variant};
use alloc::{vec, vec::Vec};

/// Записей в памяти мира, смен в одной записи и событий: за смену и за несколько смен.
const PAGES_MAX: usize = 40;
const SPAN_MAX: i64 = 12;
const EVENTS_MAX: usize = 10;
const SPAN_EVENTS_MAX: usize = 6;

/// Вид, кто, где и сколько.
type Event = [Variant; 4];

fn list(value: Variant) -> Vec<Variant> {
    match value {
        Variant::Array(items) => items,
        _ => Vec::new(),
    }
}

/// Добавить событие к записанным, если их меньше `limit`. У такого же растёт счёт, рекорд и номер
/// сигнала остаются последние, а постройка с названием записана один раз.
fn add(events: &mut Vec<Variant>, event: Event, limit: usize) {
    let kind = event[0].as_str().unwrap_or_default();
    let is_record = matches!(kind, "jump" | "speed" | "signal" | "mine");
    let is_named = kind == "lib" || kind == "own" && event[1].as_str() != Some("");
    let known = if is_record || matches!(kind, "raid" | "hit") {
        &event[..1]
    } else {
        &event[..3]
    };
    let same = |old: &Variant| old.as_array().is_some_and(|old| old.starts_with(known));
    let Some(place) = events.iter().position(same) else {
        if events.len() < limit {
            events.push(event.to_vec().into());
        }
        return;
    };
    let count = |event: &[Variant]| event.get(3).and_then(Variant::as_int).unwrap_or(0);
    let (before, more) = (events[place].as_array().map_or(0, count), count(&event));
    if is_record {
        if more >= before {
            events.remove(place);
            events.push(event.to_vec().into());
        }
    } else if !is_named {
        let [kind, who, at, _] = event;
        let sum = before.saturating_add(more);
        events[place] = vec![kind, who, at, sum.into()].into();
    }
}

/// Смены `day` и предыдущая — одной записью, если шли подряд, играли те же, а событий на двоих
/// немного.
fn merge(pages: &mut Vec<Variant>, day: i64) {
    let [.., before, last] = &mut pages[..] else {
        return;
    };
    let (first, until) = (before.int("a", 0), before.int("b", 0));
    let is_next = [last.int("a", 0), last.int("b", 0), until + 1] == [day; 3];
    let (theirs, ours) = (before.list("who"), last.list("who"));
    let same = theirs.len() == ours.len() && theirs.iter().all(|nick| ours.contains(nick));
    let events = before.list("ev").len() + last.list("ev").len();
    if !is_next || until - first + 1 >= SPAN_MAX || !same || events > SPAN_EVENTS_MAX {
        return;
    }
    before.set("b", day);
    let mut work = before.take("n");
    if let Variant::Dictionary(Dictionary(more)) = last.take("n") {
        for (what, more) in more {
            let what = what.as_str().unwrap_or_default();
            work.set(what, work.int(what, 0) + more.as_int().unwrap_or(0));
        }
    }
    before.set("n", work);
    let mut events = list(before.take("ev"));
    for event in list(last.take("ev")) {
        if let Ok(event) = Event::try_from(list(event)) {
            add(&mut events, event, SPAN_EVENTS_MAX);
        }
    }
    before.set("ev", events);
    pages.pop();
}

impl GameWorld {
    /// Записать событие этой смены.
    pub(super) fn note(&mut self, kind: &str, who: &str, count: i64) {
        self.note_thing([kind, who, ""], count);
    }

    /// То же, когда надо назвать ещё и что: какое письмо сложили.
    pub(super) fn note_thing(&mut self, [kind, who, what]: [&str; 3], count: i64) {
        let day = self.clock.day;
        let nothing = || Variant::Dictionary(Dictionary::default());
        let nobody = || Variant::Array(Vec::new());
        self.write_pages(|pages| {
            if pages.last().is_none_or(|page| page.int("b", 0) < day) {
                let mut page = nothing();
                page.set("a", day);
                page.set("b", day);
                page.set("who", nobody());
                page.set("n", nothing());
                page.set("ev", nobody());
                pages.push(page);
            }
            if let Some(page) = pages.last_mut() {
                let mut events = list(page.take("ev"));
                let event = [kind.into(), who.into(), what.into(), count.into()];
                add(&mut events, event, EVENTS_MAX);
                page.set("ev", events);
            }
        });
    }

    /// Рассвет закрывает прошлую смену: её запись сливается с предыдущей, а самые старые уходят.
    pub(super) fn close_page(&mut self) {
        let last = self.clock.day - 1;
        self.write_pages(|pages| {
            merge(pages, last);
            let extra = pages.len().saturating_sub(PAGES_MAX);
            pages.drain(..extra);
        });
    }

    fn write_pages(&mut self, write: impl FnOnce(&mut Vec<Variant>)) {
        let mut game = self.rest.take("game");
        let mut chronicle = game.take("chronicle");
        let mut pages = list(chronicle.take("list"));
        write(&mut pages);
        chronicle.set("v", 1);
        chronicle.set("list", pages);
        if chronicle.get("base").is_none() {
            chronicle.set("base", Variant::Dictionary(Dictionary::default()));
        }
        game.set("chronicle", chronicle);
        self.rest.set("game", game);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn page(day: i64, events: &[(&str, &str, i64)]) -> Variant {
        let event = |&(kind, who, count): &(&str, &str, i64)| {
            Variant::Array(vec![kind.into(), who.into(), "".into(), count.into()])
        };
        let mut page = Variant::Dictionary(Dictionary::default());
        page.set("a", day);
        page.set("b", day);
        page.set("who", Vec::<Variant>::new());
        page.set("ev", events.iter().map(event).collect::<Vec<_>>());
        page
    }

    fn told(page: &Variant) -> Vec<(&str, i64)> {
        let events = page.list("ev").iter().filter_map(Variant::as_array);
        let events = events.map(|event| match event {
            [kind, .., count] => (kind.as_str().unwrap(), count.as_int().unwrap()),
            _ => panic!("{event:?}"),
        });
        events.collect()
    }

    #[test]
    fn days_in_a_row_share_one_page() {
        let mut pages = vec![
            page(2, &[("jump", "Кот", 9), ("brew", "Кот", 1)]),
            page(3, &[("jump", "Кот", 12), ("brew", "Кот", 1)]),
        ];
        merge(&mut pages, 3);
        let [only] = &pages[..] else {
            panic!("{pages:?}")
        };
        assert_eq!((only.int("a", 0), only.int("b", 0)), (2, 3));
        // Рекорд остаётся один, а рецепты складываются.
        assert_eq!(told(only), [("brew", 2), ("jump", 12)]);
    }

    #[test]
    fn a_gap_or_a_crowd_keeps_pages_apart() {
        let mut pages = vec![
            page(2, &[("jump", "Кот", 9)]),
            page(4, &[("jump", "Кот", 12)]),
        ];
        merge(&mut pages, 4);
        assert_eq!(pages.len(), 2, "между ними был пустой день");
        let names = ["А", "Б", "В", "Г"].map(|nick| ("brew", nick, 1));
        let mut pages = vec![page(2, &names), page(3, &names)];
        merge(&mut pages, 3);
        assert_eq!(pages.len(), 2, "событий на двоих больше шести");
    }
}
