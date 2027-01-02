//! В гости из дома (docs/adr/0039-answer-me.md, семьдесят четвёртый проход). Котолёт двора летает и в «Наши миры». Какие они есть и
//! кто в них сейчас, говорит миру сама игра: сам он о них не знает. Летит туда один котик, а дом ложится в файл и ждёт его.
//!
//! Гостинец соседу едет в кабине: груз в трюме и бак остаются какими были, и последней ночи перед таким рейсом нет. Из мира на
//! сервере тот же котолёт увозит [домой](Port::Home), каждого к себе, и сосед кладёт в кабину гостинец в ответ.

use super::{GameWorld, Port, Shut, VoyageEvent, WorldId};
use crate::{catalog::Item, inventory::Stack, terrain::Biome, world::Fruits};
use alloc::{format, string::String, vec::Vec};

/// Соседу везут яблоки: ему и двум его гостям.
const TREAT: (Item, u32) = (Item::APPLE, 3);

/// Чем богат сосед этого края, то он и кладёт в ответ.
fn present(land: Biome) -> (Item, u32) {
    match land {
        Biome::Meadow => (Item::GARLAND, 3),
        Biome::Snow => (Item::ICE, 6),
        Biome::Mushroom => (Item::RUBBER, 4),
        Biome::Mountains => (Item::BLINKER, 1),
        Biome::City | Biome::Hell | Biome::Forest | Biome::Bones => (Item::LAMP, 2),
    }
}

/// Список для доски: плод, который тут не растёт, заменяет местный.
pub(super) fn treat(here: Fruits) -> Vec<(Item, u32)> {
    let (item, count) = TREAT;
    Vec::from([(here.local(item), count)])
}

impl GameWorld {
    /// Летает ли котолёт отсюда в гости: это свой мир, и игра знает, куда лететь. Из главы, с одной жизнью, со звезды, из Мира дня и
    /// из Мастерской в гости не летают, а когда дома друзья — их не бросают.
    pub fn visits_worlds(&self) -> bool {
        if self.sisters.is_empty() || self.is_served() || self.is_open_to_friends() {
            return false;
        }
        let is_special = self.is_story()
            || self.is_beyond()
            || self.is_workshop()
            || self.one_life().is_some()
            || self.daily_date().is_some();
        !is_special
    }

    /// Лежит ли курс в гости.
    pub(in crate::world) fn is_calling(&self) -> bool {
        matches!(self.course(), Some(Port::World(_))) && self.visits_worlds()
    }

    /// В гости и домой летят без заправки.
    pub(in crate::world) fn needs_no_fuel(&self) -> bool {
        self.is_calling() || self.course() == Some(Port::Home)
    }

    /// Котик уже у соседа, а дом сейчас ляжет в файл: котолёт стоит на площадке, гостинца в кабине больше нет, а доска снова зовёт в
    /// край, для которого груз уже в трюме, или в следующий.
    pub fn leave_for(&mut self, world: WorldId) {
        self.finish_flight();
        self.voyage.events.clear();
        (self.voyage.has_treat, self.voyage.guest_of) = (false, Some(world));
        self.voyage.target = self.voyage.rocket.as_ref().and_then(|rocket| rocket.hold);
        self.count_cargo();
        self.voyage.events.clear();
    }

    /// У какого соседа котик гостит.
    pub fn visited_world(&self) -> Option<WorldId> {
        self.voyage.guest_of
    }

    /// Туда не пустили или не ответили: котолёт вернулся домой, и гостинец цел.
    pub fn fly_back(&mut self, world: WorldId, why: Shut) {
        self.finish_flight();
        (self.voyage.has_treat, self.voyage.guest_of) = (true, None);
        self.voyage.events.clear();
        self.voyage
            .events
            .push(VoyageEvent::Turned(world.into(), why));
    }

    /// Котик вернулся из гостей на котолёте. Прилетал он с гостинцем — в кабине лежит ответный: от какого соседа и из какого мира.
    /// `None` — летал он не отсюда.
    pub fn come_from(&mut self, land: Biome, keeper: &str, title: &str) -> Option<String> {
        self.voyage.guest_of.take()?;
        let (item, count) = present(land);
        self.hand_over(Stack::new(item, count));
        let parcel = self.parcel_words(&[(item, count)]);
        Some(if keeper.is_empty() {
            format!("В кабине гостинец из мира «{title}»: {parcel}!")
        } else {
            format!("В кабине гостинец! {keeper} из мира «{title}» передал: {parcel}!")
        })
    }
}
