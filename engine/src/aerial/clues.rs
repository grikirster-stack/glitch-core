//! Доска улик: Кир расследует, кто стучит из-под земли. Из каждого письма Первой семёрки сюда вешают снимок, красная
//! нитка идёт от него к следующему, а версии у Кира одна смешнее другой. Повесили все семь — нитка замкнулась, и видно,
//! что она нарисовала. Клубок после этого укатился: куда — спрашивает первая сказка звёзд ([`crate::afar::tales`]).
//!
//! Дальше Кир берётся за [дела звёзд](stars): по одному на каждую сказку, и нитка на доске рисует её картинку.
//!
//! Затея студии, из прохождения «Кто стучит из-под земли?». Когда приносят письма и где стоит доска — в
//! [`crate::world::Aerial`].

mod art;
mod easel;
mod sky;
mod stars;

use super::{
    Act::{Cheers, Dances, Gasps},
    Line, Voice,
};
use crate::{afar::ROUND, lore::LETTER_COUNT};

pub use art::{Corkboard, Yarn, BOARD, PINS};
pub use easel::{BoardCase, Easel, EASEL_TOP};
pub use sky::Skyboard;
pub use stars::{case as star_case, StarCase, STAR_CASES};

/// Снимков на доске столько же, сколько писем.
pub const SHOTS: usize = LETTER_COUNT as usize;
const _: () = assert!(SHOTS == ROUND, "нитка идёт по точкам сказки");

/// С чего Кир начал: ни одной улики ещё нет.
pub const FIRST_GUESS: &str = "Сантехник";

/// Что узнали из письма и что из этого вывел Кир.
pub struct Clue {
    pub fact: &'static str,
    pub guess: &'static str,
}

const fn clue(fact: &'static str, guess: &'static str) -> Clue {
    Clue { fact, guess }
}

/// По письмам, от Снега до Костяного края. Кто стучит, до пятого не говорим и здесь.
pub const CLUES: [Clue; SHOTS] = [
    clue("Стучат из-под снега. И он нас слышит!", "Снежный крот"),
    clue("Тень повторяет за нами. Имени у неё нет.", "Попугай"),
    clue("Он ищет дверь, где написано его имя.", "Курьер"),
    clue("Мурра круглая. И дышит!", "Мы на ком-то стоим!"),
    clue("Ядро целое. Внутри кто-то живой!", "Цыплёнок"),
    clue("Внутри спит котёнок. Тени — его сны.", "Котёнок"),
    clue("У Мурры тёплый бок. Она — кошка!", "Котёнок Мурры!"),
];

/// Версии Кира по порядку, последняя — нынешняя.
pub fn guesses(pins: &[u8]) -> impl Iterator<Item = &'static str> + '_ {
    let guesses = pins.iter().map(|&land| CLUES[usize::from(land)].guess);
    [FIRST_GUESS].into_iter().chain(guesses)
}

const fn tim(words: &'static str) -> Line {
    Line::new(Voice::Tim, words)
}

const fn kir(words: &'static str) -> Line {
    Line::new(Voice::Kir, words)
}

/// О чём говорят у доски.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CaseTalk {
    /// Кир открывает дело.
    Opens,
    /// На доску вешают снимок из этого письма.
    Letter(u8),
    /// Нитка замкнулась. `true` — сказку о клубке уже видели.
    Solved(bool),
    /// Новое дело: сказка звёзд с этим номером.
    Star(u8),
    /// Её досмотрели в театре.
    Closed(u8),
}

/// Разговоры о письмах подряд. За ними идут дела по сказкам звёзд: [`case_talks`].
pub const CASE_TALKS: [&[Line]; SHOTS + 3] = [
    &[
        kir("Открываю дело «Кто стучит?»! Вот доска, вот клубок.").with(Cheers),
        tim("И кто же стучит?"),
        kir("Сантехник! Чинит трубы и стучит по ним."),
        tim("Кир, под землёй нет труб."),
        kir("Подозрительно! Нужны улики.").with(Gasps),
        tim("Семёрка тоже его искала. Найдёшь их письмо — неси сюда!"),
    ],
    &[
        tim("Письмо из Снега? На доску его! Стучат из-под снега."),
        kir("Сантехник там бы замёрз… Вычёркиваю!"),
        kir("Это снежный крот!").with(Cheers),
        tim("Кроты не стучат. Они копают."),
        kir("А этот вежливый!"),
    ],
    &[
        tim("Тень повторяет всё, что ей скажут. А имени у неё нет."),
        kir("Повторяет? Значит, это попугай!").with(Cheers),
        tim("Попугай под землёй?"),
        kir("Попугай… под землёй… Ой! Теперь и я попугай!").with(Gasps),
    ],
    &[
        tim("Ему строили дом за домом, а он ищет дверь со своим именем."),
        kir("Ищет дверь? Так это курьер! Посылку принёс!").with(Cheers),
        tim("Кир, он стучит снизу."),
        kir("Конечно! Звонок-то у нас наверху!"),
    ],
    &[
        tim("Сверху видно: Мурра круглая. И дышит: вверх-вниз, вверх-вниз."),
        kir("Погоди… Мы что, на ком-то стоим?!").with(Gasps),
        tim("Тс-с! Не топай."),
        kir("Извините, пожалуйста. Я на цыпочках!").with(Dances),
    ],
    &[
        tim("Ядро целое, ни трещинки. А внутри кто-то живой!"),
        kir("Тёплое, круглое, внутри стучат… Это же яйцо!").with(Gasps),
        kir("А в нём — цыплёнок!").with(Cheers),
        tim("Цыплята не мурлычут, Кир."),
    ],
    &[
        tim("Там, внутри, спит котёнок. А тени — это его сны."),
        kir("Котёнок! Почти как я! Только… огромный?").with(Gasps),
        tim("И снится ему, как мы играем."),
        kir("Тогда чур я ему снюсь с рыбкой!").with(Cheers),
    ],
    &[
        tim("Копали, копали — и докопались до тёплого бока. Он мурлычет!"),
        kir("Бок? А чей?").with(Gasps),
        tim("Мурры. Она — кошка, а стучит её котёнок!"),
        kir("Выходит, я всю жизнь живу на кошке? Мур-р!").with(Dances),
    ],
    &[
        tim("Кир, отойди на шаг. Видишь, что нарисовала нитка?"),
        kir("Ушки! Усы! Это же Мурра!").with(Cheers),
        tim("Дело раскрыто! Так и запишем."),
        kir("Стойте. А где мой клубок?!").with(Gasps),
        tim("Укатился… Прямо в небо."),
    ],
    &[
        tim("Вот и у нас на доске нитка нарисовала Мурру."),
        kir("Ушки на месте! Дело раскрыто!").with(Cheers),
        tim("А клубок обратно попросим?"),
        kir("Не надо. Пусть она играет!"),
    ],
];

impl CaseTalk {
    /// Место разговора среди [`case_talks`].
    pub fn number(self) -> usize {
        match self {
            Self::Opens => 0,
            Self::Letter(land) => 1 + usize::from(land),
            Self::Solved(is_late) => SHOTS + 1 + usize::from(is_late),
            Self::Star(tale) => CASE_TALKS.len() + 2 * usize::from(tale),
            Self::Closed(tale) => CASE_TALKS.len() + 2 * usize::from(tale) + 1,
        }
    }
}

/// Все разговоры у доски подряд: о письмах, а потом о каждой сказке — как дело открыли и как закрыли.
pub fn case_talks() -> impl Iterator<Item = &'static [Line]> + Clone {
    let stars = STAR_CASES.iter().flat_map(|case| [case.opens, case.closes]);
    CASE_TALKS.into_iter().chain(stars)
}

/// Реплика, под которую клубок укатывается с доски: нитку уже рассмотрели, а хватятся его только потом. Вторая — для
/// того, кто сказку о клубке уже видел.
pub(crate) const ROLLS: [usize; 2] = [2, 1];

#[cfg(test)]
mod tests {
    use super::*;

    /// На доске нитка рисует ту же кошку, что потом сложат звёзды.
    #[test]
    fn the_thread_draws_the_cat_of_the_first_tale() {
        assert_eq!(PINS, crate::afar::tales::TALES[0].picture);
    }

    /// Улику читают с телефона, а версии стоят столбиком.
    #[test]
    fn clues_are_short() {
        for Clue { fact, guess } in &CLUES {
            assert!((20..=44).contains(&fact.chars().count()), "{fact}");
            assert!((5..=20).contains(&guess.chars().count()), "{guess}");
        }
    }
}
