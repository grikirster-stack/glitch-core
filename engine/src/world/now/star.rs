//! Карточка на звезде (docs/adr/0039-answer-me.md, глава 6): найти того, кто стучит, узнать, чего он ждёт, и увезти
//! его колокольчик домой. Других дел там нет.

use super::{middle, Card};
use crate::{
    afar::Temper,
    catalog::Item,
    world::{GameWorld, Rocket, PAL_LOUDEST},
};
use alloc::format;

/// Ищут дольше стольких секунд — карточка показывает, где он.
const LOST: f64 = 75.0;
/// Подошли или отошли меньше чем на столько пикселей — не теплее и не холоднее.
const SHIFT: f64 = 20.0;
/// С такой громкости он уже совсем рядом.
const HOT: u32 = PAL_LOUDEST - 1;
const SEEK: &str = "Найди, кто стучит";
const LISTEN: &str = "Прислушайся: чем ближе, тем громче";
const BRING: &str = "Вези колокольчик домой";
const ABOARD: &str = "Садись в котолёт: он заправлен и ждёт";

/// Что карточка помнит о поисках: какой стук слышали в прошлый раз и откуда.
#[derive(Debug, Default)]
pub(super) struct Memory {
    beat: u32,
    away: Option<f64>,
    /// Что показал последний стук. `None` — сравнивать ещё не с чем, или котик стоит на месте.
    is_warmer: Option<bool>,
}

impl GameWorld {
    pub(super) fn star_card(&mut self) -> Option<Card> {
        let pal = self.pal.as_ref()?;
        let title = format!("Звезда «{}»", pal.name.title());
        let card = if self.voyage.flight.is_some() {
            Card::new("Котолёт в полёте", Item::STORAGE, None).told("Дождись посадки")
        } else if pal.is_friend || self.voyage.countdown.is_some() {
            self.homeward_card()
        } else if pal.is_met() {
            self.wish_card(pal.temper)
        } else {
            self.search_card()
        };
        Some(card.titled(&title))
    }

    /// Стучит — но где? Чем ближе, тем громче, и каждый стук говорит, теплее стало или холоднее.
    fn search_card(&mut self) -> Card {
        let Some((at, beat, sought)) = self
            .pal
            .as_ref()
            .map(|pal| (pal.body(), pal.beats(), pal.sought()))
        else {
            return Card::new(SEEK, Item::GARLAND, None);
        };
        let away = self.hero.position.distance_to(at);
        let loud = self.pal_loudness();
        let memory = &mut self.focus.star;
        if memory.beat != beat {
            let shift = memory.away.map_or(0.0, |before| before - away);
            memory.is_warmer = (shift.abs() >= SHIFT).then_some(shift > 0.0);
            (memory.beat, memory.away) = (beat, Some(away));
        }
        let is_lost = sought >= LOST;
        let detail = match memory.is_warmer {
            _ if loud >= HOT => "Горячо! Он совсем рядом",
            _ if is_lost => "Кажется, вон там!",
            Some(true) => "Теплее! Иди дальше",
            Some(false) => "Холоднее… Поверни обратно",
            None => LISTEN,
        };
        let place = is_lost.then_some(at);
        let card = Card::new(SEEK, Item::GARLAND, place).told(detail);
        Card {
            counter: "Громкость",
            ..card.counted(loud, PAL_LOUDEST)
        }
    }

    /// Нашли, а дружить он пока не готов: чего он ждёт. Гостинца нет с собой — сперва к сундуку.
    fn wish_card(&self, temper: Temper) -> Card {
        let gift = match temper {
            Temper::Sweet => Some((Item::APPLE, "Возьми гостинец из сундука")),
            Temper::Homebody => Some((Item::LOG, "Возьми брёвна из сундука")),
            Temper::Silent => Some((Item::LAMP, "Возьми лампу из сундука")),
            _ => None,
        };
        let at = self.pal.as_ref().map(|pal| pal.body());
        let icon = gift.map_or(Item::GARLAND, |(item, _)| item);
        let detail = temper.wish();
        if let Some((item, words)) = gift.filter(|_| !self.has_gift(temper)) {
            if let Some(chest) = self.chest_with(item, self.hero.position) {
                let place = Some(middle(self.buildings[chest].cell));
                return Card::new(words, item, place).told(detail);
            }
        }
        let text = match temper {
            Temper::Digger => "Докопайся до него",
            Temper::Climber => "Залезь к нему",
            Temper::Rascal => "Догони его",
            Temper::Sweet => "Угости его",
            Temper::Homebody => "Построй ему крышу",
            Temper::Singer => "Спой ему имя",
            Temper::Silent => "Посвети ему",
        };
        let card = Card::new(text, icon, at).told(detail);
        if temper == Temper::Homebody {
            card.counted(self.pal_roof(), 3)
        } else {
            card
        }
    }

    /// Есть ли с собой то, чего он ждёт.
    fn has_gift(&self, temper: Temper) -> bool {
        let mut slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        match temper {
            Temper::Sweet => slots.any(|slot| self.catalog.item(slot.item).food > 0.0),
            // Крыша получится из любых блоков, а не только из брёвен.
            Temper::Homebody => slots.any(|slot| {
                let place = self.catalog.item(slot.item).place;
                matches!(place, crate::catalog::Place::Tile(tile) if self.catalog.tile(tile).solid)
            }),
            Temper::Silent => self.bag.count_of(Item::LAMP) > 0,
            _ => true,
        }
    }

    /// Подружились: колокольчик пора везти домой. Котолёт заправлен и ждёт.
    fn homeward_card(&mut self) -> Card {
        let is_new = self.afar.phase == crate::world::StarPhase::Found;
        if self.voyage.countdown.is_some() || self.is_aboard(self.seated()) || !is_new {
            return self.rocket_card();
        }
        let door = self.voyage.rocket.as_ref().map(Rocket::hatch);
        Card::new(BRING, Item::GARLAND, door).told(ABOARD)
    }

    /// То же для страницы истории: она только смотрит и о поисках ничего не помнит. `None` — мы не на звезде.
    pub(super) fn pal_card(&self) -> Option<Card> {
        let pal = self.pal.as_ref()?;
        let card = |text, detail| Card::new(text, Item::GARLAND, None).told(detail);
        Some(match pal.is_friend {
            true if self.afar.phase == crate::world::StarPhase::Found => card(BRING, ABOARD),
            true => card("Лети домой", ABOARD),
            false if pal.is_met() => self.wish_card(pal.temper),
            false => card(SEEK, LISTEN),
        })
    }
}
