//! Мир с именем и хранителем ([`crate::world::knock`]): карточка знакомит с соседом, а вечером зовёт постучать туда, где
//! светится земля. То же на странице «История»: своего «Отзовись!» в таком мире нет, а этот мир когда-то уже отозвался.

use super::{apart, farm::todo, middle, Card, Picto, StoryAct};
use crate::{
    catalog::Item,
    world::GameWorld,
    worldgen::{Area, Cell},
};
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
/// Пока в мире никого не было, сосед [построил новое](crate::world::keeper): сперва он расскажет, а потом — посмотреть самому.
const VISITS: &str = "Загляни к соседу";
const BUILT: &str = "Он построил кое-что новое";
const LOOKS: &str = "Посмотри новую постройку";

impl GameWorld {
    /// Сосед ещё не рассказал, как отозвался, или мир ещё не пел котику в ответ. В налёт и в полёт об этом молчим.
    pub(super) fn named_card(&self) -> Option<Card> {
        let is_calm = self.is_peaceful() && !self.has_foe_near() && self.hero.is_outside();
        if !self.sings_name() || !is_calm || self.is_far_below(&self.hero) {
            return None;
        }
        let post = self.keeper_cell()?;
        let show = self.showpiece();
        let view = show.as_ref().and_then(|show| show.at);
        let view = view.map(|Area { x, y, w, h }| Cell {
            x: x + w / 2,
            y: y + h - 1,
        });
        let is_near = |cell: &Cell| apart(self.here(), *cell) <= FAR;
        if !is_near(&post) && !view.as_ref().is_some_and(is_near) {
            return None;
        }
        let from = self.greeting_of(self.seated()).map(|from| &from.name);
        let spot = || self.name_spot().filter(|_| !self.heard_name(self.uid));
        let card = |text, cell| Card::new(text, Item::GARLAND, Some(middle(cell)));
        let card = if !self.knows_tale(self.uid) {
            card(MEETS, post).drawn(Picto::Friend).told(KNOWS)
        } else if let Some(from) = from {
            let from = format!("Он из мира «{from}»");
            card(GREETS, post).drawn(Picto::Friend).told(from)
        } else if let Some(spot) = spot() {
            card(KNOCKS, spot).drawn(Picto::Knock).told(SHINES)
        } else if let Some((show, view)) = show.as_ref().zip(view) {
            let look = Card::new(LOOKS, Item::PLANKS, Some(middle(view)));
            look.told(format!("«{}»", show.name))
        } else {
            show?;
            card(VISITS, post).drawn(Picto::Friend).told(BUILT)
        };
        Some(card.titled(&self.charter()?.name))
    }

    /// Она же в журнале: там ответ есть в любой час.
    pub(super) fn named_page(&self) -> Vec<StoryAct> {
        let mut todos = Vec::new();
        if !self.knows_tale(self.uid) {
            let name = self.charter().map_or("", |charter| &charter.name);
            let place = format!("{name} живёт у таблички. {KNOWS}");
            todos.push(todo(Picto::Friend, MEETS, place));
        }
        if !self.heard_name(self.uid) {
            todos.push(if self.is_singing_hour() {
                todo(
                    Picto::Knock,
                    "Постучи там, где светится земля",
                    "Это рядом с табличкой соседа",
                )
            } else {
                let evening = "Как стемнеет, у таблички соседа засветится земля. Постучи там лапой";
                todo(Picto::Moon, "Дождись вечера", evening)
            });
        }
        let waits = self.greeting_ways(self.seated());
        if self.greets().from.is_some() && !waits.is_empty() {
            let fly = format!("Туда летает котолёт: {waits}");
            todos.push(todo(Picto::Rocket, WAITS, fly));
        }
        vec![StoryAct {
            title: TITLE,
            heading: None,
            count: None,
            todos,
        }]
    }
}
