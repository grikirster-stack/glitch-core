//! Тетрадь этого мира (`Game.world_schemes`): схемы, которые котики отправили «В мир». Они лежат в файле мира, и видят
//! их все, кто здесь играет.

use super::GameWorld;
use crate::{chat::Mode, godot::Variant, scheme::Scheme};
use alloc::{format, vec::Vec};

/// Схем в тетради мира не больше стольких, а от одного котика — стольких: остальные места другим.
const SHARED: usize = 24;
const EACH: usize = 6;

/// Схемы из файла мира. Слова в них чужие.
pub(super) fn read(saved: &[Variant]) -> Vec<Scheme> {
    let schemes = saved.iter().filter_map(Scheme::read);
    schemes
        .map(|scheme| scheme.tamed(true))
        .take(SHARED)
        .collect()
}

impl GameWorld {
    /// Можно ли здесь свой текст. Одному его читать некому.
    pub(super) fn has_free_text(&self) -> bool {
        !self.is_open_to_friends() || self.chat_mode() == Mode::Text
    }

    /// Положить схему в тетрадь мира (`add_world_scheme`). Та же — по названию и автору — заменяется, а сверх нормы
    /// уходит самая старая: сначала своя, потом любая.
    pub(super) fn share_scheme(&mut self, scheme: Scheme) {
        let by = self.sower.nick.clone();
        let Some(scheme) = Scheme { by, ..scheme }.within() else {
            return;
        };
        let mut scheme = scheme.tamed(self.has_free_text());
        // Такое название тетрадь дала сама, и у двух разных схем оно совпадает. Второй — номер.
        if scheme.title.starts_with("Схема на ") {
            let base = scheme.title.clone();
            let mut number = 1;
            while self.schemes.iter().any(|other| {
                other.title == scheme.title && other.by == scheme.by && other.parts != scheme.parts
            }) {
                number += 1;
                scheme.title = format!("{base} {number}");
            }
        }
        let mut own = 0;
        for i in (0..self.schemes.len()).rev() {
            let other = &self.schemes[i];
            if other.by != scheme.by {
                continue;
            }
            let is_same = other.title == scheme.title;
            own += usize::from(!is_same);
            if is_same || own >= EACH {
                self.schemes.remove(i);
            }
        }
        self.schemes.push(scheme);
        let extra = self.schemes.len().saturating_sub(SHARED);
        self.schemes.drain(..extra);
    }
}
