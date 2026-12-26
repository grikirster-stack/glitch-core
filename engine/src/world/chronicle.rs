//! Хроника мира, страница «Мир» журнала (scripts/world/chronicle.gd). Живёт в файле мира. Пока
//! ядро пишет в неё, кто нашёл секретный рецепт, кто поставил рекорд курорта, какое письмо сложили
//! и который сигнал ушёл к звёздам.

use super::GameWorld;
use crate::godot::{Dictionary, Variant};
use alloc::{vec, vec::Vec};

/// Событий за смену помнится не больше.
const EVENTS_MAX: usize = 10;

fn list(value: Variant) -> Vec<Variant> {
    match value {
        Variant::Array(items) => items,
        _ => Vec::new(),
    }
}

/// Добавить событие к записанным. У такого же растёт счёт, а рекорд и номер сигнала остаются одни —
/// последние.
fn add(events: &mut Vec<Variant>, [kind, who, what]: [&str; 3], count: i64) {
    let is_record = matches!(kind, "jump" | "speed" | "signal");
    let head: [Variant; 3] = [kind.into(), who.into(), what.into()];
    let known = if is_record { &head[..1] } else { &head };
    let same = |event: &Variant| {
        event
            .as_array()
            .is_some_and(|event| event.starts_with(known))
    };
    if let Some(place) = events.iter().position(same) {
        let written = match &mut events[place] {
            Variant::Array(event) => event.get_mut(3),
            _ => None,
        };
        let Some(written) = written else { return };
        let before = written.as_int().unwrap_or(0);
        if !is_record {
            *written = before.saturating_add(count).into();
            return;
        }
        if count < before {
            return;
        }
        events.remove(place);
    }
    if events.len() < EVENTS_MAX {
        let [kind, who, what] = head;
        events.push(vec![kind, who, what, count.into()].into());
    }
}

impl GameWorld {
    /// Записать событие этой смены.
    pub(super) fn note(&mut self, kind: &str, who: &str, count: i64) {
        self.note_thing([kind, who, ""], count);
    }

    /// То же, когда надо назвать ещё и что: какое письмо сложили.
    pub(super) fn note_thing(&mut self, event: [&str; 3], count: i64) {
        let day = self.clock.day;
        let nothing = || Variant::Dictionary(Dictionary::default());
        let nobody = || Variant::Array(Vec::new());
        let mut game = self.rest.take("game");
        let mut chronicle = game.take("chronicle");
        let mut pages = list(chronicle.take("list"));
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
            add(&mut events, event, count);
            page.set("ev", events);
        }
        chronicle.set("v", 1);
        chronicle.set("list", pages);
        if chronicle.get("base").is_none() {
            chronicle.set("base", nothing());
        }
        game.set("chronicle", chronicle);
        self.rest.set("game", game);
    }
}
