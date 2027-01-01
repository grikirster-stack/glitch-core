//! Радисты у Большого дерева: Тим, Кир и антенна, которая слушает, кто стучит вдалеке. Здесь их сценки и
//! рисунок, а где они стоят и когда говорят — в [`crate::world::Aerial`].
//!
//! Котики, реквизит и половина шуток — из шортсов студии «Антенны с котиками» и соседних выпусков
//! (tools/video/antenna_shorts_folk.gd, docs/video_antenna_shorts.md). На Godot их в игре нет: с ними
//! начинается шестая глава, которую пишем сразу здесь (docs/adr/0039-answer-me.md).

mod art;
mod clues;
mod horn;
mod skits;

pub use art::{Show, FRAME_AROUND};
pub(crate) use clues::ROLLS;
pub use clues::{
    case_talks, guesses, star_case, BoardCase, CaseTalk, Clue, Corkboard, Easel, Skyboard,
    StarCase, Yarn, BOARD, CASE_TALKS, CLUES, EASEL_TOP, FIRST_GUESS, PINS, SHOTS, STAR_CASES,
};
pub use skits::{call, skit, CALLS, MURRA_TALKS, NAME_TALKS, SKITS, STAR_NOISE, STAR_TALKS};
pub(crate) use skits::{case_skit, murra_skit, name_skit, NAMES_TOLD};

use crate::{body::center, cat::Look, math::Vec2, state::State, worldgen::Cell};

pub const TIM_NAME: &str = "Тим";
pub const KIR_NAME: &str = "Кир";
/// С кем поговорит клавиша E: отвечают оба.
pub const NAMES: &str = "Тим и Кир";

/// От мачты до середины Тима и Кира, в точках мира. Тим сидит у трансивера, Кир — под самой короткой планкой.
const TIM: f64 = -52.0;
const KIR: f64 = 32.0;
/// Середина ящика с трансивером: оттуда говорит эфир.
pub(crate) const RIG: f64 = -30.0;
/// Середина рупора: он держится на мачте под траверсой, над головой Кира его не видно.
const HORN: (f64, f64) = (11.0, 25.0);
/// Середина корпуса котика — на столько выше земли.
const BODY: f64 = 11.0;
const STEP: f64 = 16.0;

/// Кто говорит.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Voice {
    /// Крутит ручку трансивера и знает про волны всё.
    Tim,
    /// Спрашивает, проверяет на себе и радуется.
    Kir,
    /// Динамик: то, что прилетело издалека.
    Air,
    /// Рупор на мачте: в него звонит друг со звезды.
    Horn,
}

/// Что при этом видно, кроме облачка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Act {
    Talks,
    /// Кричит в эфир: от антенны бегут волны.
    Calls,
    /// Обе лапки вверх.
    Cheers,
    /// Лапки у щёк, глаза круглые.
    Gasps,
    /// Пританцовывает.
    Dances,
    /// Из рюкзака Кира выглядывает «лиса» — передатчик, который он искал.
    Fox,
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

    pub fn lasts(&self) -> f64 {
        lasts(self.words)
    }
}

/// Сколько секунд висят эти слова: успевает и тот, кто только учится читать.
pub(crate) fn lasts(words: &str) -> f64 {
    (1.8 + 0.06 * words.chars().count() as f64).clamp(2.4, 7.0)
}

/// Где стоит антенна. Луг холмистый, поэтому земля под ящиком и под Киром бывает на клетку выше или ниже, чем
/// под мачтой.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Site {
    /// Клетка над травой, где стоит мачта.
    pub mast: Cell,
    /// На сколько клеток выше неё стоят ящик с Тимом и Кир: −1, 0 или 1.
    pub desk: i32,
    pub kir: i32,
}

impl Site {
    /// Земля под мачтой.
    pub fn root(self) -> Vec2 {
        let Cell { x, y } = self.mast;
        center((x, y)).offset(0.0, 8.0)
    }

    /// Середина тела котика, у эфира — точка над трансивером, а у рупора — его середина.
    pub fn seat(self, who: Voice) -> Vec2 {
        let (across, high, up) = match who {
            Voice::Tim => (TIM, BODY, self.desk),
            Voice::Kir => (KIR, BODY, self.kir),
            Voice::Air => (RIG, BODY, self.desk),
            Voice::Horn => (HORN.0, HORN.1, self.raise()),
        };
        self.root().offset(across, -high - STEP * f64::from(up))
    }

    /// На сколько клеток мачта выше обычной: над ящиком и Киром на пригорке антенна всё равно висит.
    pub fn raise(self) -> i32 {
        self.desk.max(self.kir).max(0)
    }
}

/// Как они выглядят в шортсах: Тим лавандовый, Кир — уголёк, оба в шарфиках и с рюкзаками.
fn look(who: Voice) -> Look {
    Look(match who {
        Voice::Tim => 0x49,
        _ => 0x43,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Реплику читают с облачка на телефоне: длинная закроет полэкрана.
    #[test]
    fn every_line_is_short_and_every_skit_is_a_talk() {
        let all = SKITS.iter().chain(&STAR_TALKS).chain(&CALLS).copied();
        let all = all.chain(case_talks()).chain(MURRA_TALKS).chain(NAME_TALKS);
        for (number, skit) in all.enumerate() {
            assert!((2..=6).contains(&skit.len()), "сценка {number}");
            for line in skit {
                let long = line.words.chars().count();
                assert!((3..=72).contains(&long), "{long}: {}", line.words);
                assert!((2.4..=7.0).contains(&line.lasts()));
            }
            let speaks = |who| skit.iter().any(|line| line.who == who);
            // У рупора собеседник — друг со звезды, и отвечает ему кто-то один.
            assert!(
                speaks(Voice::Tim) || speaks(Voice::Air) || speaks(Voice::Horn),
                "сценка {number}"
            );
            assert!(speaks(Voice::Kir) || speaks(Voice::Horn), "сценка {number}");
        }
    }

    /// Одну и ту же фразу за одну игру не слышат дважды.
    #[test]
    fn no_line_is_told_twice() {
        let all = SKITS.iter().chain(&STAR_TALKS).chain(&CALLS).copied();
        let all = all.chain(case_talks()).chain(MURRA_TALKS).chain(NAME_TALKS);
        let all = all.flat_map(|skit| skit.iter());
        let words: alloc::vec::Vec<_> = all.map(|line| line.words).collect();
        for (i, line) in words.iter().enumerate() {
            let twin = words[..i].iter().position(|other| other == line);
            // «Чик!» и переспрос эфира повторяются внутри своей сценки, целые реплики — нет.
            assert_eq!(twin, None, "{line}");
        }
    }
}
