//! Карточка в новом мире котёнка (docs/adr/0039-answer-me.md, глава 5): взять гостинцы, поздороваться с семёркой, дать
//! имена местам. Дальше котик сам решает, что строить, и карточка молчит.

use super::{middle, Card};
use crate::{
    catalog::{Item, Tile},
    cradle::{toy, voice},
    echo::song::SCALE,
    world::{GameWorld, Host},
};
use alloc::vec::Vec;

pub(super) const TITLE: &str = "Новый мир";
/// Отошли от сундука с гостинцами дальше — о них не напоминают, пиксели.
const BESIDE: f64 = 240.0;

impl GameWorld {
    pub(super) fn cradle_card(&mut self) -> Option<Card> {
        if self.is_in_flight() {
            let card = Card::new("Котолёт в полёте", Item::STORAGE, None);
            return Some(card.told("Дождись посадки").titled(TITLE));
        } else if self.voyage.countdown.is_some() || self.is_aboard(self.seated()) {
            return Some(self.rocket_card());
        }
        self.cradle_todo()
    }

    /// Что тут ещё не сделано. `None` — у всего есть имя.
    pub(super) fn cradle_todo(&self) -> Option<Card> {
        let card = self.presents_card().or_else(|| self.hosts_card());
        let card = card.or_else(|| self.isle_card())?;
        Some(card.titled(TITLE))
    }

    /// Чей кубик котику ещё не подарили: места на поляне.
    fn shy_hosts(&self) -> Vec<u8> {
        let seats = 0..SCALE.len() as u8;
        seats
            .filter(|&seat| self.bag.count_of(toy(seat.into())) == 0)
            .collect()
    }

    /// Гостинцы ждут в сундуке у котолёта. Начал здороваться без них — больше о них не напоминают.
    fn presents_card(&self) -> Option<Card> {
        let gift = Item::APPLE;
        if self.bag.count_of(gift) > 0 || self.shy_hosts().len() < SCALE.len() {
            return None;
        }
        let chest = self.chest_with(gift, self.hero.position)?;
        let place = middle(self.buildings[chest].cell);
        let is_near = place.distance_to(self.hero.position) < BESIDE;
        let card = Card::new("Возьми гостинцы с собой", gift, Some(place));
        is_near.then(|| card.told("По яблоку каждому из семёрки: они в сундуке у котолёта"))
    }

    fn hosts_card(&self) -> Option<Card> {
        let shy = self.shy_hosts();
        let place = |seat: u8| self.host_place(Host::Seat(seat)).offset(0.0, -11.0);
        let away = |seat: &u8| place(*seat).distance_to(self.hero.position);
        let near = shy
            .iter()
            .copied()
            .min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let card = Card::new(
            "Поздоровайся с семёркой",
            toy(near.into()),
            Some(place(near)),
        );
        let card = card.told("У каждого для тебя поющий кубик со своим голосом");
        let met = SCALE.len() - shy.len();
        Some(Card {
            counter: "Кубики",
            ..card.counted(met as u32, SCALE.len() as u32)
        })
    }

    /// Ближнее место без имени. Пока одно растёт, к другому не зовут.
    fn isle_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        if cradle.growing().is_some() {
            return None;
        }
        let isles = self.land.isles.iter().zip(cradle.places());
        let nameless = isles.filter(|(_, place)| place.notes.is_empty());
        let away = |x: i32| (x - self.land.camp.x).abs();
        let (isle, _) = nameless.min_by_key(|(isle, _)| away(isle.cell.x))?;
        let slots = isle.slots();
        let is_empty =
            |slot: &&crate::worldgen::Cell| voice(Tile(self.cells.tile(slot.x, slot.y))).is_none();
        let free = slots.iter().find(is_empty).unwrap_or(&slots[0]);
        let sung = slots.len() - slots.iter().filter(is_empty).count();
        let mut toys = (0..SCALE.len()).map(toy);
        let paw = toys.find(|&toy| self.bag.count_of(toy) > 0);
        let icon = paw.unwrap_or(toy(0));
        let card = Card::new("Дай имя месту", icon, Some(middle(*free)));
        let card = card.told("Залезь по лиане и поставь на камень два поющих кубика");
        Some(Card {
            counter: "Кубики",
            paw,
            ..card.counted(sung.min(2) as u32, 2)
        })
    }
}
