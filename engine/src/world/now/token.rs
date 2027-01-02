//! Картинка дела: вещь, конверт или рисунок. Она одна и та же на карточке «Сейчас», на стрелке к цели и на странице
//! «История», и по ней дело узнаёт тот, кто ещё не читает (docs/adr/0039-answer-me.md, семьдесят шестой проход).

use super::{farm::emblem, Card};
use crate::{canvas::Canvas, catalog::Item, letters::Envelope, math::Vec2};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Token {
    Item(Item),
    Letter(Envelope),
    Picto(Picto),
}

/// Рисунок вместо вещи: чего ждать, с кем говорить, куда смотреть и на чём лететь.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Picto {
    Moon,
    Sun,
    /// Наверх: из шахты или к тому, кто забрался высоко.
    Up,
    Rocket,
    /// Лапа в озере.
    Paw,
    /// Своя: постучать, где светится земля.
    Knock,
    Friend,
    Bell,
    /// Имя или слово, которое поют.
    Song,
    House,
    Telescope,
    Theater,
    Terminal,
}

impl Picto {
    /// Клеток в рисунке по каждой стороне.
    pub const CELLS: i32 = emblem::SIZE as i32;

    /// От этого угла вправо и вниз на [`Self::CELLS`] клеток по `side` точек.
    pub fn draw(self, canvas: &mut Canvas, at: Vec2, side: f32) {
        let picture = match self {
            Self::Moon => &emblem::MOON,
            Self::Sun => &emblem::SUN,
            Self::Up => &emblem::UP,
            Self::Rocket => &emblem::ROCKET,
            Self::Paw => &emblem::PAW,
            Self::Knock => &emblem::KNOCK,
            Self::Friend => &emblem::FRIEND,
            Self::Bell => &emblem::BELL,
            Self::Song => &emblem::NOTES,
            Self::House => &emblem::HOUSE,
            Self::Telescope => &emblem::TELESCOPE,
            Self::Theater => &emblem::THEATER,
            Self::Terminal => &emblem::TERMINAL,
        };
        emblem::draw(canvas, picture, at, side);
    }
}

impl From<Item> for Token {
    fn from(item: Item) -> Self {
        Self::Item(item)
    }
}

impl From<Picto> for Token {
    fn from(picto: Picto) -> Self {
        Self::Picto(picto)
    }
}

impl Card {
    /// `None` — ни рисунка, ни письма, ни вещи у дела нет: на карточке вместо картинки «!».
    pub fn token(&self) -> Option<Token> {
        let item = Some(self.icon).filter(|&item| item != Item::NONE);
        let letter = self.letter.map(Token::Letter);
        let picto = self.picto.map(Token::Picto);
        picto.or(letter).or(item.map(Token::Item))
    }
}
