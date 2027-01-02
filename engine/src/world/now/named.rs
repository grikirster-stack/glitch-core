//! Мир с именем и хранителем ([`crate::world::knock`]): карточка знакомит с соседом, а вечером зовёт постучать туда, где
//! светится земля. То же на странице «История»: своего «Отзовись!» в таком мире нет, а этот мир когда-то уже отозвался.

use super::{apart, farm::todo, middle, Card, StoryAct};
use crate::{catalog::Item, world::GameWorld};
use alloc::{format, vec, vec::Vec};

/// Ушёл от таблички дальше стольких клеток — занят своим, и к соседу не зовут.
const FAR: i32 = 90;
const TITLE: &str = "Мир, который поёт";
const MEETS: &str = "Познакомься с соседом";
const KNOWS: &str = "Он помнит, как тут стучали";
const KNOCKS: &str = "Постучи лапой";
const SHINES: &str = "Там, где светится земля";
/// Котик везёт [привет](crate::world::greet) от соседа из другого мира.
const GREETS: &str = "Передай привет соседу";
const WAITS: &str = "Передай привет другим соседям";

impl GameWorld {
    /// Сосед ещё не рассказал, как отозвался, или мир ещё не пел котику в ответ. В налёт и в полёт об этом молчим.
    pub(super) fn named_card(&self) -> Option<Card> {
        let is_calm = self.is_peaceful() && !self.has_foe_near() && self.hero.is_outside();
        if !self.sings_name() || !is_calm || self.is_far_below(&self.hero) {
            return None;
        }
        let post = self.keeper_cell()?;
        if apart(self.here(), post) > FAR {
            return None;
        }
        let from = self.greeting_of(self.seated()).map(|from| &from.name);
        let card = if !self.knows_tale(self.uid) {
            Card::new(MEETS, Item::GARLAND, Some(middle(post))).told(KNOWS)
        } else if let Some(from) = from {
            let from = format!("Он из мира «{from}»");
            Card::new(GREETS, Item::GARLAND, Some(middle(post))).told(from)
        } else if self.heard_name(self.uid) {
            return None;
        } else {
            let spot = middle(self.name_spot()?);
            Card::new(KNOCKS, Item::GARLAND, Some(spot)).told(SHINES)
        };
        Some(card.titled(&self.charter()?.name))
    }

    /// Она же в журнале: там ответ есть в любой час.
    pub(super) fn named_page(&self) -> Vec<StoryAct> {
        let mut todos = Vec::new();
        if !self.knows_tale(self.uid) {
            let name = self.charter().map_or("", |charter| &charter.name);
            let place = format!("{name} живёт у таблички. {KNOWS}");
            todos.push(todo(MEETS, place));
        }
        if !self.heard_name(self.uid) {
            todos.push(if self.is_singing_hour() {
                todo(
                    "Постучи там, где светится земля",
                    "Это рядом с табличкой соседа",
                )
            } else {
                let evening = "Как стемнеет, у таблички соседа засветится земля. Постучи там лапой";
                todo("Дождись вечера", evening)
            });
        }
        let waits = self.greeting_ways(self.seated());
        if self.greets().from.is_some() && !waits.is_empty() {
            todos.push(todo(WAITS, format!("Туда летает котолёт: {waits}")));
        }
        vec![StoryAct {
            title: TITLE,
            heading: None,
            count: None,
            todos,
        }]
    }
}
