//! Карточка на звезде (docs/adr/0039-answer-me.md, глава 6): взять гостинцы, найти того, кто стучит, узнать, чего он
//! ждёт, и увезти его колокольчик домой. Других дел там нет.

use super::{middle, Card, Picto, Token};
use crate::{
    afar::Temper,
    catalog::{Item, Place},
    math::Vec2,
    world::{GameWorld, Rocket, PAL_LOUDEST},
};
use alloc::format;

/// Ищут дольше стольких секунд — карточка показывает, где он.
const LOST: f64 = 75.0;
/// Подошли или отошли меньше чем на столько пикселей — не теплее и не холоднее.
const SHIFT: f64 = 20.0;
/// С такой громкости он уже совсем рядом.
const HOT: u32 = PAL_LOUDEST - 1;
/// Отошли от сундука с гостинцами дальше — ищут уже котёнка, пиксели.
const BESIDE: f64 = 240.0;
const PACK: &str = "Возьми гостинцы с собой";
const PACKED: &str = "В сундуке у котолёта всё, что может понравиться котёнку";
const SEEK: &str = "Найди, кто стучит";
const LISTEN: &str = "Прислушайся: чем ближе, тем громче";
const TREAT: &str = "Гостинец уже с тобой: подойди и угости";
const TIRED: &str = "Лапки у него устали: больше не убежит";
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

/// Кого ищут, видно сразу, а где он — нет.
fn seek_card(place: Option<Vec2>) -> Card {
    Card::new(SEEK, Item::GARLAND, place).drawn(Picto::Friend)
}

/// Его колокольчик — в Мурград.
fn bring_card(door: Option<Vec2>) -> Card {
    let card = Card::new(BRING, Item::GARLAND, door);
    card.drawn(Picto::Bell).told(ABOARD)
}

impl GameWorld {
    pub(super) fn star_card(&mut self) -> Option<Card> {
        let pal = self.pal.as_ref()?;
        let title = format!("Звезда «{}»", pal.name.title());
        let card = if self.is_in_flight() {
            let card = Card::new("Котолёт в полёте", Item::STORAGE, None);
            card.drawn(Picto::Rocket).told("Дождись посадки")
        } else if pal.is_friend || self.voyage.countdown.is_some() {
            self.homeward_card()
        } else if pal.is_met() {
            self.wish_card(pal.temper)
        } else if let Some(card) = self.gifts_card() {
            card
        } else {
            self.search_card()
        };
        Some(if card.title.is_empty() {
            card.titled(&title)
        } else {
            card
        })
    }

    /// До котёнка бывает и сотня клеток, а чего он попросит, заранее не узнать. Пока котик не отошёл от котолёта,
    /// его зовут взять гостинцы: потом за ними пришлось бы возвращаться.
    fn gifts_card(&self) -> Option<Card> {
        let gifts = [Item::APPLE, Item::LOG, Item::LAMP];
        let is_lacking = |item: &Item| self.bag.count_of(*item) == 0;
        let gift = gifts.into_iter().find(is_lacking)?;
        let chest = self.chest_with(gift, self.hero.position)?;
        let place = middle(self.buildings[chest].cell);
        let is_near = place.distance_to(self.hero.position) < BESIDE;
        is_near.then(|| self.make_space(Card::new(PACK, gift, Some(place)).told(PACKED)))
    }

    /// Стучит — но где? Чем ближе, тем громче, и каждый стук говорит, теплее стало или холоднее. Говорит он это и
    /// второй строкой карточки: место плашки занимает то, что у котика в лапе.
    fn search_card(&mut self) -> Card {
        let Some((at, beat, sought)) = self
            .pal
            .as_ref()
            .map(|pal| (pal.body(), pal.beats(), pal.sought()))
        else {
            return seek_card(None);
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
        let (mood, detail) = match memory.is_warmer {
            _ if loud >= HOT => ("Горячо!", "Горячо! Он совсем рядом"),
            _ if is_lost => ("", "Кажется, вон там!"),
            Some(true) => ("Теплее!", "Теплее! Иди дальше"),
            Some(false) => ("Холоднее…", "Холоднее… Поверни обратно"),
            None => ("", LISTEN),
        };
        let place = is_lost.then_some(at);
        let card = seek_card(place).told(detail).titled(mood);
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
        // До копуши докапываются киркой. У остальных, кто гостинца не ждёт, рисунок свой.
        let icon = gift.map_or(Item::CLAW_PICK, |(item, _)| item);
        let detail = match temper {
            Temper::Sweet if self.has_gift(temper) => TREAT,
            _ => temper.wish(),
        };
        if let Some((item, words)) = gift.filter(|_| !self.has_gift(temper)) {
            if let Some(chest) = self.chest_with(item, self.hero.position) {
                let place = Some(middle(self.buildings[chest].cell));
                return self.make_space(Card::new(words, item, place).told(detail));
            }
        }
        let is_tired = self.pal.as_ref().is_some_and(|pal| pal.is_tired());
        let detail = if is_tired { TIRED } else { detail };
        let text = match temper {
            Temper::Digger => "Докопайся до него",
            Temper::Climber => "Залезь к нему",
            Temper::Rascal if is_tired => "Подойди к нему",
            Temper::Rascal => "Догони его",
            Temper::Sweet => "Угости его",
            Temper::Homebody => "Построй ему крышу",
            Temper::Singer => "Спой ему имя",
            Temper::Silent => "Посвети ему",
        };
        let card = Card::new(text, icon, at).told(detail);
        // Крышу и лампу ставят рядом с ним, а не на него: рамка показывает куда, и блок уже можно взять в лапу.
        let (spot, paw) = match temper {
            Temper::Homebody => (self.roof_gap(), self.roof_block()),
            Temper::Silent => (self.lamp_spot(), Some(Item::LAMP)),
            Temper::Climber => return card.drawn(Picto::Up),
            Temper::Singer => return card.drawn(Picto::Song),
            Temper::Rascal => return card.drawn(Picto::Friend),
            Temper::Digger | Temper::Sweet => return card,
        };
        let card = Card {
            at: spot.map(middle).or(at),
            icon: paw.unwrap_or(icon),
            paw,
            ..card
        };
        if temper == Temper::Homebody {
            card.counted(self.pal_roof(), 3)
        } else {
            card
        }
    }

    /// Из чего крыша: из твёрдого блока, который котик взял в лапу, а в лапе другое — из брёвен. Нет и их — из любого
    /// такого блока, что есть с собой.
    pub(super) fn roof_block(&self) -> Option<Item> {
        let is_solid = |item: Item| {
            let place = self.catalog.item(item).place;
            matches!(place, Place::Tile(tile) if self.catalog.tile(tile).solid)
        };
        let own = Some(self.bag.selected_stack()).filter(|slot| !slot.is_empty());
        let own = own.map(|slot| slot.item).filter(|&item| is_solid(item));
        let log = Some(Item::LOG).filter(|&log| self.bag.count_of(log) > 0);
        let slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        let mut blocks = slots.map(|slot| slot.item).filter(|&item| is_solid(item));
        own.or(log).or_else(|| blocks.next())
    }

    /// Есть ли с собой то, чего он ждёт.
    fn has_gift(&self, temper: Temper) -> bool {
        let mut slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        match temper {
            Temper::Sweet => slots.any(|slot| self.catalog.item(slot.item).food > 0.0),
            Temper::Homebody => self.roof_block().is_some(),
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
        bring_card(self.voyage.rocket.as_ref().map(Rocket::hatch))
    }

    /// Чего ждёт котёнок, который ещё не подружился: эту картинку рисуют и в его облачке.
    pub fn pal_longs_for(&self) -> Option<Token> {
        let pal = self.pal.as_ref().filter(|pal| !pal.is_friend)?;
        self.wish_card(pal.temper).token()
    }

    /// То же для страницы истории: она только смотрит и о поисках ничего не помнит. `None` — мы не на звезде.
    pub(super) fn pal_card(&self) -> Option<Card> {
        let pal = self.pal.as_ref()?;
        Some(match pal.is_friend {
            true if self.afar.phase == crate::world::StarPhase::Found => bring_card(None),
            true => {
                let card = Card::new("Лети домой", Item::GARLAND, None);
                card.drawn(Picto::Rocket).told(ABOARD)
            }
            false if pal.is_met() => self.wish_card(pal.temper),
            false => self
                .gifts_card()
                .unwrap_or_else(|| seek_card(None).told(LISTEN)),
        })
    }
}
