//! Перфокарта заводного котика (scripts/world/clockwork_cards.gd): лента, которую можно сохранить, показать
//! другим и поставить в любой пульт. Свои карты лежат в профиле, общие — в файле мира, а другу карту
//! отправляют кодом в одну строку.

use super::{Cmd, Tape, LONG};
use crate::{godot::Variant, state::State};
use alloc::{format, string::String, vec::Vec};

/// Своих карт не больше стольких, карт игроков в мире — стольких и карт его хозяина — стольких.
pub const MINE: usize = 12;
pub const SHARED: usize = 8;
pub const HOSTED: usize = 4;
/// С чего начинается код карты.
pub const PREFIX: &str = "murcard1:";
/// Длина кода без начала, имени котика и названия карты.
const CODE: usize = 40;
const NICK: usize = 24;
pub(crate) const NAME: usize = 20;
const LETTERS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

#[derive(Clone, Debug, Eq, PartialEq, State)]
pub struct Card {
    pub tape: Tape,
    /// Кто её записал.
    pub by: String,
    /// Название есть только у карт из файла мира. Карту игрока зовут по номеру.
    pub name: String,
}

impl Card {
    /// Карта с этой лентой. `None` — лента пуста или блоки в ней не сходятся (`of_console`).
    pub fn new(tape: &Tape, by: &str) -> Option<Self> {
        let fits = !tape.is_empty() && tape.blocks().flaw.is_none();
        fits.then(|| Self {
            tape: tape.clone(),
            by: cut(by, NICK),
            name: String::new(),
        })
    }

    /// Название карте даёт только хозяин мира. `None` — оно пустое.
    pub fn named(self, name: &str) -> Option<Self> {
        let name = cut(name, NAME);
        (!name.is_empty()).then_some(Self { name, ..self })
    }

    /// Карта из профиля или файла мира. Чужие команды и несошедшиеся блоки — не карта (`clean`).
    pub fn read(saved: &Variant) -> Option<Self> {
        let cells = match saved.get("tape")? {
            Variant::PackedByteArray(bytes) => {
                bytes.iter().map(|&byte| Cmd::read(byte.into())).collect()
            }
            Variant::Array(cells) => {
                let number = |cell: &Variant| match cell {
                    Variant::Int(number) => Some(*number),
                    Variant::Float(number) => Some(*number as i64),
                    _ => None,
                };
                let cells = cells.iter().map(|cell| Cmd::read(number(cell)?));
                cells.collect::<Option<Vec<Cmd>>>()
            }
            _ => None,
        };
        let cells = cells.filter(|cells| cells.len() <= LONG)?;
        let card = Self::new(&Tape::new(cells), saved.text("by", ""))?;
        Some(Self {
            name: cut(saved.text("name", ""), NAME),
            ..card
        })
    }

    pub fn save(&self) -> Variant {
        let mut card = Variant::Dictionary(Default::default());
        let cells = self.tape.cmds().iter().map(|cmd| i64::from(cmd.byte()));
        card.set("tape", cells.collect::<Variant>());
        card.set("by", self.by.as_str());
        card.set("name", self.name.as_str());
        card
    }

    /// Как её зовут. `number` — место в списке, с единицы.
    pub fn title(&self, number: usize) -> String {
        if self.name.is_empty() {
            format!("Карта {number}")
        } else {
            self.name.clone()
        }
    }

    /// Код карты в одну строку.
    pub fn code(&self) -> String {
        let bytes: Vec<u8> = self.tape.cmds().iter().map(|cmd| cmd.byte()).collect();
        let mut code = String::from(PREFIX);
        for part in bytes.chunks(3) {
            let word = part
                .iter()
                .fold(0, |word, &byte| word << 8 | u32::from(byte));
            let word = word << (8 * (3 - part.len()));
            for i in 0..=part.len() {
                code.push(LETTERS[(word >> (18 - 6 * i) & 63) as usize].into());
            }
        }
        code
    }

    /// Карта из текста, в котором есть её код (`decode`).
    pub fn decode(source: &str) -> Result<Self, String> {
        let start = source
            .find(PREFIX)
            .ok_or_else(|| format!("это не код карты — он начинается с «{PREFIX}»"))?;
        let letters = source[start + PREFIX.len()..].bytes();
        let place = |letter: u8| LETTERS.iter().position(|&known| known == letter);
        let body: Vec<u32> = letters
            .map_while(|letter| place(letter).map(|place| place as u32))
            .take(CODE + 1)
            .collect();
        if !(2..=CODE).contains(&body.len()) {
            return Err("код оборван — скопируй его целиком".into());
        }
        let mut bytes: Vec<i64> = Vec::new();
        for part in body.chunks(4) {
            let word = part.iter().fold(0, |word, &six| word << 6 | six);
            let word = word << (6 * (4 - part.len()));
            // Одной лишней буквы на байт не хватает, и код негоден целиком.
            let whole = if part.len() == 1 { 4 } else { part.len() - 1 };
            bytes.extend((0..whole).map(|i| i64::from(word >> (16 - 8 * i.min(2)) & 255)));
        }
        let cells: Option<Vec<Cmd>> = bytes.into_iter().map(Cmd::read).collect();
        let cells = cells.filter(|cells| body.len() % 4 != 1 && cells.len() <= LONG);
        let card = cells.and_then(|cells| Self::new(&Tape::new(cells), ""));
        card.ok_or_else(|| "на карте лента, которую котик не поймёт".into())
    }
}

/// Карты игроков из файла мира. Название бывает только у карт его хозяина: свой текст к другим не идёт.
pub fn read_shared(saved: &[Variant]) -> Vec<Card> {
    let cards = saved.iter().filter_map(Card::read);
    let cards = cards.map(|card| Card {
        name: String::new(),
        ..card
    });
    cards.take(SHARED).collect()
}

/// Положить карту в список. Та же лента уже есть — карта переезжает в конец, лишние сверх `most` уходят
/// с начала. Ответ — её место (`put`).
pub fn put(list: &mut Vec<Card>, mut card: Card, most: usize) -> usize {
    if let Some(i) = list.iter().position(|other| other.tape == card.tape) {
        let old = list.remove(i);
        if card.name.is_empty() {
            card.name = old.name;
        }
    }
    list.push(card);
    list.drain(..list.len().saturating_sub(most));
    list.len() - 1
}

fn cut(text: &str, most: usize) -> String {
    text.trim().chars().take(most).collect()
}
