//! Хроника мира, страница «Мир» журнала (scripts/world/chronicle.gd). Живёт в файле мира. Пока
//! ядро пишет в неё одно событие — кто нашёл секретный рецепт.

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

impl GameWorld {
    /// Записать событие этой смены. У такого же, как уже записано, растёт счёт.
    pub(super) fn note(&mut self, kind: &str, who: &str) {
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
            let head: [Variant; 3] = [kind.into(), who.into(), "".into()];
            let same = events.iter_mut().find_map(|event| match event {
                Variant::Array(event) if event.starts_with(&head) => event.get_mut(3),
                _ => None,
            });
            if let Some(count) = same {
                *count = (count.as_int().unwrap_or(0) + 1).into();
            } else if events.len() < EVENTS_MAX {
                let [kind, who, place] = head;
                events.push(vec![kind, who, place, 1.into()].into());
            }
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
