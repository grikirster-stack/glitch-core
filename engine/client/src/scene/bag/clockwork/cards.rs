//! Перфокарты в окне пульта: свои лежат в профиле и ходят из мира в мир, карты этого мира видят все, кто здесь
//! играет, а другу карту отправляют кодом.
use super::{Over, Scene, Wish};
use mur_glitch_core::{
    clockwork::{
        cards::{self, Card, MINE},
        tasks::{Solved, Task},
    },
    world::ConsoleOp,
};

use super::layout::Key;

impl Scene {
    /// Карты открытой вкладки. В мире первыми лежат карты его хозяина.
    pub(super) fn deck(&self, world: bool) -> Vec<&Card> {
        if world {
            let world = &self.world;
            world.host_cards.iter().chain(&world.cards).collect()
        } else {
            self.cards.iter().collect()
        }
    }

    /// Показать карты этой вкладки. `chosen` — какую сразу выбрать.
    fn show_deck(&mut self, world: bool, chosen: Option<usize>) {
        if let Some(panel) = &mut self.clockwork {
            panel.over = Over::Cards { world, chosen };
        }
    }

    fn say_card(&mut self, words: impl Into<String>) {
        if let Some(panel) = &mut self.clockwork {
            panel.say(words);
        }
    }

    pub(super) fn press_deck(&mut self, key: Key) -> Option<Wish> {
        let Over::Cards { world, chosen } = self.clockwork.as_ref()?.over else {
            return None;
        };
        match key {
            Key::Fold => _ = self.fold_clockwork(),
            Key::Mine | Key::World => self.show_deck(key == Key::World, None),
            Key::Card(i) => self.show_deck(world, Some(i)),
            Key::Save => self.save_card(),
            Key::Paste => return Some(Wish::Paste),
            _ => return self.use_card(key, world, chosen?),
        }
        None
    }

    fn use_card(&mut self, key: Key, world: bool, number: usize) -> Option<Wish> {
        let card = Card::clone(self.deck(world).get(number)?);
        let title = card.title(number + 1);
        match key {
            Key::Load => {
                self.wind(ConsoleOp::Load(card.tape.bytes()));
                let panel = self.clockwork.as_mut()?;
                panel.over = Over::Nothing;
                panel.edit(card.tape.len());
                panel.say(format!("«{title}» — на ленте. «Пуск» — котик выполнит её."));
            }
            Key::Share if world => {
                // Чужая карта — себе: с ней можно уйти в другой мир.
                let card = Card {
                    name: String::new(),
                    ..card
                };
                let at = cards::put(&mut self.cards, card, MINE) + 1;
                self.say_card(format!(
                    "«{title}» теперь и в твоих картах — под номером {at}."
                ));
            }
            Key::Share => {
                self.wind(ConsoleOp::Share(card.tape.bytes()));
                self.say_card(format!(
                    "«{title}» — в картах этого мира: её увидят все, кто здесь играет."
                ));
            }
            Key::Code => {
                self.say_card(if ANDROID { SENT } else { CODED });
                return Some(Wish::Share(card.code()));
            }
            Key::Delete if !world => {
                self.cards.remove(number);
                self.show_deck(false, None);
                self.say_card("Карта стёрта.");
            }
            _ => {}
        }
        None
    }

    /// Лента пульта — на карту в «Мои карты».
    fn save_card(&mut self) {
        let Some(cell) = self.clockwork.as_ref().map(|panel| panel.cell) else {
            return;
        };
        let Some(tape) = self.console(cell).map(|console| console.tape.clone()) else {
            return;
        };
        if tape.is_empty() {
            return self.say_card("Лента пуста: записывать нечего.");
        }
        let nick = match self.world.sower.nick.as_str() {
            "" => "котик",
            nick => nick,
        };
        let Some(card) = Card::new(&tape, nick) else {
            return self.say_card("Такую ленту котик не понимает — на карту она не ляжет.");
        };
        // Такая лента уже есть — карта только переедет в конец, и никто не уйдёт.
        let is_new = self.cards.iter().all(|old| old.tape != card.tape);
        let is_full = is_new && self.cards.len() >= MINE;
        let at = cards::put(&mut self.cards, card, MINE);
        self.show_deck(false, Some(at));
        let mut said = format!("Лента записана на карту {}.", at + 1);
        if is_full {
            said += &format!(" Самая старая карта ушла: их не больше {MINE}.");
        }
        self.say_card(said);
        self.hear_clockwork(Solved::just(Task::Card));
    }

    /// Лёг ли код карты в буфер обмена.
    pub(in crate::scene::bag) fn card_shared(&mut self, done: bool) {
        if self.has_deck() && !done {
            self.say_card("Не скопировалось. Нажми ещё раз.");
        }
    }

    /// Скопированное пришло от системы: карта из него — новая в «Моих картах».
    pub(in crate::scene::bag) fn paste_card(&mut self, text: &str) {
        if !self.has_deck() {
            return;
        }
        if text.trim().is_empty() {
            return self.say_card(format!(
                "Буфер обмена пуст. Скопируй код карты — он начинается с «{}».",
                cards::PREFIX
            ));
        }
        match Card::decode(text) {
            Ok(card) => {
                let words = card.tape.text();
                let at = cards::put(&mut self.cards, card, MINE);
                self.show_deck(false, Some(at));
                self.say_card(format!(
                    "Карта вставлена — под номером {}: {words}.",
                    at + 1
                ));
            }
            Err(why) => self.say_card(format!("Карта не вставилась: {why}.")),
        }
    }

    /// Открыт ли список карт.
    fn has_deck(&self) -> bool {
        let over = self.clockwork.as_ref().map(|panel| panel.over);
        matches!(over, Some(Over::Cards { .. }))
    }
}

/// На телефоне код уходит через «Поделиться», на компьютере ложится в буфер обмена.
const ANDROID: bool = cfg!(target_os = "android");
const CODED: &str = "Код карты скопирован. Отправь его другу: у него — «вставить код».";
const SENT: &str = "Отправь код карты другу: у него — «вставить код».";
