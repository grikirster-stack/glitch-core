//! Почта Снега в свободной игре: дом из последних глав кампании, печка у крыльца, Ива и Тиша. Здесь их сценки и рисунок, а
//! где стоит почта и когда они говорят — в [`crate::world::SnowPost`].
//!
//! На Godot её нет: там кампания и свободная игра — две разные планеты. А здесь Ива с Тишей помнят того, кто разжёг им печку
//! (docs/adr/0039-answer-me.md).

mod art;
mod mail;
mod skits;

pub use art::{Show, AROUND};
pub use mail::{Mail, MAIL};
pub use skits::{skit, Skit};

use crate::{body::center, cat::Look, math::Vec2, state::State, worldgen::Cell};
use core::ops::Range;

pub const IVA_NAME: &str = "Ива";
pub const TISHA_NAME: &str = "Тиша";
/// С кем поговорит клавиша E: отвечают оба.
pub const NAMES: &str = "Ива и Тиша";

/// Сколько клеток занимает фасад и сколько рядов над полом — стены. Сама почта клеток не занимает.
pub const WIDE: i32 = 14;
pub const WALLS: i32 = 5;
/// В каких столбцах фасада печка и труба под крыльцом.
const STOVE: i32 = 10;
const PIPE: i32 = 13;
/// Почтовый ящик стоит между терминалом лагеря и заборчиком.
const BOX: i32 = 4;
/// Ива — слева от печки, Тиша — между печкой и трубой: до трубы он достаёт ложкой. В точках от середины печки.
const IVA: f64 = -18.0;
const TISHA: f64 = 29.0;
/// Середина корпуса котика — на столько выше земли.
const BODY: f64 = 11.0;

/// Кто говорит.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Voice {
    /// Рисует карты и разносит письма.
    Iva,
    /// Самый маленький. Стучит ложкой по трубе: ему отвечают.
    Tisha,
}

/// Что при этом видно, кроме облачка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Act {
    Talks,
    /// Обе лапки вверх.
    Cheers,
    /// Лапки у щёк, глаза круглые.
    Gasps,
    /// Стучит ложкой по трубе: точка, точка, тире.
    Taps,
}

/// Одна реплика. Слова русские, они же ключ перевода.
#[derive(Clone, Copy, Debug)]
pub struct Line {
    pub who: Voice,
    pub words: &'static str,
    pub act: Act,
}

impl Line {
    const fn new(who: Voice, words: &'static str) -> Self {
        Self {
            who,
            words,
            act: Act::Talks,
        }
    }

    const fn with(self, act: Act) -> Self {
        Self { act, ..self }
    }

    /// Сколько секунд она висит: успевает и тот, кто только учится читать.
    pub fn lasts(&self) -> f64 {
        crate::aerial::lasts(self.words)
    }
}

/// Где стоит почта: клетка над полом у её левой стены.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Site {
    pub corner: Cell,
}

impl Site {
    /// Столбцы фасада.
    pub fn columns(self) -> Range<i32> {
        self.corner.x..self.corner.x + WIDE
    }

    /// Столбцы, где стоят печка, оба котика и труба.
    pub fn porch(self) -> Range<i32> {
        self.corner.x + STOVE - 2..self.corner.x + WIDE
    }

    /// Левый нижний угол дома на земле.
    pub fn root(self) -> Vec2 {
        center((self.corner.x, self.corner.y)).offset(-8.0, 8.0)
    }

    fn column(self, right: i32) -> Vec2 {
        center((self.corner.x + right, self.corner.y))
    }

    /// Середина печки.
    pub fn stove(self) -> Vec2 {
        self.column(STOVE)
    }

    /// Труба, по которой стучит Тиша.
    pub fn pipe(self) -> Vec2 {
        self.column(PIPE)
    }

    /// Почтовый ящик: середина клетки, в которой он стоит.
    pub fn postbox(self) -> Vec2 {
        self.column(BOX)
    }

    /// Середина тела котика.
    pub fn seat(self, who: Voice) -> Vec2 {
        let aside = match who {
            Voice::Iva => IVA,
            Voice::Tisha => TISHA,
        };
        self.stove().offset(aside, 8.0 - BODY)
    }
}

/// Оба такие же, как в кампании.
fn look(who: Voice) -> Look {
    use crate::campaign::Station;
    let station = match who {
        Voice::Iva => Station::Iva,
        Voice::Tisha => Station::Tisha,
    };
    crate::world::look_of(station).unwrap_or(Look(0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec::Vec;

    /// Реплику читают с облачка на телефоне: длинная закроет полэкрана. И говорят всегда оба.
    #[test]
    fn every_line_is_short_and_every_skit_is_a_talk() {
        for kind in Skit::all() {
            let lines = skit(kind);
            assert!((2..=5).contains(&lines.len()), "{kind:?}");
            for line in lines {
                let long = line.words.chars().count();
                assert!((3..=72).contains(&long), "{long}: {}", line.words);
            }
            for who in [Voice::Iva, Voice::Tisha] {
                assert!(lines.iter().any(|line| line.who == who), "{kind:?}");
            }
        }
    }

    /// Кто стучит снизу, почта не говорит: об этом догадываются сами.
    #[test]
    fn nobody_tells_who_is_knocking() {
        let words: Vec<&str> = Skit::all().flat_map(skit).map(|line| line.words).collect();
        for word in ["котён", "Котён", "лапк", "мурлы", "Мурр"] {
            let told = words.iter().find(|line| line.contains(word));
            assert_eq!(told, None, "{word}");
        }
    }

    /// Печка, оба котика и труба стоят у самого дома и друг друга не закрывают.
    #[test]
    fn everybody_fits_the_porch() {
        let site = Site {
            corner: Cell { x: 100, y: 40 },
        };
        let (left, right) = (site.root().x(), site.root().x() + f64::from(WIDE) * 16.0);
        let places = [
            site.seat(Voice::Iva).x(),
            site.stove().x(),
            site.seat(Voice::Tisha).x(),
            site.pipe().x(),
        ];
        for pair in places.windows(2) {
            assert!(pair[1] - pair[0] >= 16.0, "{places:?}");
        }
        assert!(places.iter().all(|&x| x > left + 8.0 && x < right));
        let columns = places.map(|x| (x / 16.0) as i32);
        assert!(
            columns.iter().all(|x| site.porch().contains(x)),
            "{columns:?}"
        );
    }
}
