//! Заглавия истории (docs/adr/0039-answer-me.md, сорок третий проход). Началась новая часть «Отзовись!» — и её имя встаёт
//! посреди экрана: картинка, крупные слова и одна строка, от которой хочется узнать, что дальше. Что делать, говорит
//! карточка, а не заглавие. Здесь — какие части уже начались и какие позади. Когда показать новое, решает экран: у каждого
//! игрока он свой.

use super::{choir, emblem, page, Stage, MEETING, PAW, TITLE, VOICES};
use crate::{
    afar::{tales::tale, ROUND},
    campaign::Chapter,
    canvas::Canvas,
    echo::song::Promise,
    lore::LETTER_COUNT,
    math::Vec2,
    world::GameWorld,
};
use alloc::vec::Vec;

/// Часть истории, о которой говорит заглавие.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Heading {
    /// Снизу постучали.
    Knock,
    /// Из озера тянется лапа.
    Paw,
    /// Роща запела, а остальные места за озером ждут имён.
    Voices,
    /// Имена есть у всех семи.
    Song,
    /// Вечером все семь голосов ждут одного слова.
    Luminara,
    /// Нашлось первое письмо Первой семёрки.
    Letters,
    /// Сложены все семь писем.
    Answer,
    /// Радужное ядро готово послать сигнал.
    RollCall,
    /// Отозвались и семеро, и котёнок.
    Meeting,
    /// Дома стемнело, а котёнок в новом мире обещал отозваться.
    Reply,
    /// Постучала первая звезда.
    Stars,
    /// Сказка, которую рассказывают семь звёзд: какая она по счёту, от нуля.
    Tale(usize),
    /// Котик вошёл в письмо Первой семёрки: вот чьё оно.
    Letter(Chapter),
}

impl Heading {
    /// Клеток в картинке по каждой стороне.
    pub const CELLS: i32 = emblem::SIZE as i32;

    pub fn title(self) -> &'static str {
        match self {
            Self::Knock => TITLE,
            Self::Paw => PAW,
            Self::Voices | Self::Song => VOICES,
            Self::Luminara => choir::TITLE,
            Self::Letters | Self::Answer => page::LETTERS,
            Self::RollCall => page::ROLL_CALL,
            Self::Meeting => MEETING,
            Self::Reply => "Теперь отзовусь я",
            Self::Stars => super::star::TITLE,
            Self::Tale(round) => tale(round).title,
            Self::Letter(letter) => letter.book().title,
        }
    }

    /// Строка под именем. Тайны она не выдаёт и дел не поручает.
    pub fn words(self) -> &'static str {
        match self {
            Self::Knock => "Тук, тук, ту-у-ук… Там, внизу, кто-то есть",
            Self::Paw => "Цветок раскрылся, и из воды потянулась лапа",
            Self::Voices => "Роща запела! А остальные ещё ждут имён",
            Self::Song => "Семь имён — семь нот. Вышла целая песня!",
            Self::Luminara => "Хор у озера ждёт: скажи одно слово на все миры!",
            Self::Letters => "Семеро улетели искать, кто стучит. И всё ещё ищут",
            Self::Answer => "Все семь писем сложены. Теперь ясно, кто стучит!",
            Self::RollCall => "Сигнал летит далеко-далеко. Вдруг кто-то услышит?",
            Self::Meeting => "Отозвались все семеро. И кто-то восьмой, снизу!",
            Self::Reply => "Дома стемнело. А котёнок помнит, что обещал!",
            Self::Stars => "Тук, тук… Только теперь не снизу, а сверху!",
            Self::Tale(_) => "Сказка на семь звёзд. Первая строчка уже есть",
            Self::Letter(letter) => match letter {
                Chapter::Tea => "Сегодня ты — лекарь Первой семёрки",
                Chapter::Street => "Сегодня ты — мастер Первой семёрки",
                Chapter::Peak => "Сегодня ты — летун Первой семёрки",
                Chapter::Heart => "Сегодня ты — звонарь Первой семёрки",
                Chapter::Brood => "Сегодня ты — вожак Первой семёрки",
                Chapter::Flank => "Сегодня ты — рудокоп Первой семёрки",
                _ => "Сегодня ты — фонарщик Первой семёрки",
            },
        }
    }

    /// Часть уже позади: рядом с именем стоит галочка.
    pub fn is_over(self) -> bool {
        matches!(self, Self::Song | Self::Answer)
    }

    /// Картинка к имени: от этого угла вправо и вниз на [`Self::CELLS`] клеток по `side` точек.
    pub fn draw(self, canvas: &mut Canvas, at: Vec2, side: f32) {
        let picture = match self {
            Self::Knock => &emblem::BELL,
            Self::Paw => &emblem::PAW,
            Self::Voices | Self::Song => &emblem::GROVE,
            Self::Luminara => &emblem::LANTERN,
            Self::Letters | Self::Answer | Self::Letter(_) => &emblem::LETTER,
            Self::RollCall => &emblem::CORE,
            Self::Meeting => &emblem::LENS,
            Self::Reply => &emblem::WISP,
            Self::Stars | Self::Tale(_) => &emblem::STAR,
        };
        emblem::draw(canvas, picture, at, side);
    }
}

impl GameWorld {
    /// Части истории, которые в этой игре уже начались или позади. `None` — здесь о ней не спрашивают: в главе кампании, в
    /// мастерской, на звезде и в новом мире. А в письме заглавие одно: чьё оно.
    pub fn story_headings(&self) -> Option<Vec<Heading>> {
        if let Some(mission) = self.mission.as_ref().filter(|_| self.is_letter()) {
            return Some([Heading::Letter(mission.chapter)].into());
        }
        if !self.has_saga() || self.bell_only {
            return None;
        }
        let (knock, song) = (&self.knock, &self.echo.song);
        // Не ответил в первый вечер — в другой игре снизу постучат опять, и заглавие встанет ещё раз.
        let calls = knock.stage == Stage::Called && knock.said == self.clock.day;
        let letters = self.letters_whole();
        let marks = [
            (
                Heading::Knock,
                knock.stage > Stage::Called || calls && self.is_awake_below(),
            ),
            (Heading::Paw, self.has_paw() || song.color != 0),
            (Heading::Voices, song.color != 0),
            (Heading::Song, song.is_whole()),
            (
                Heading::Luminara,
                song.said.word.is_some() || song.said.calls > 0,
            ),
            (Heading::Letters, self.diary.has_letters()),
            (Heading::Answer, letters == usize::from(LETTER_COUNT)),
            (
                Heading::RollCall,
                self.heard_voices() != 0 || self.calls_from_core().is_some(),
            ),
            (Heading::Meeting, self.can_visit_meeting() || song.gift != 0),
            (
                Heading::Reply,
                song.promise == Promise::Kept || self.hopes_for_knock(),
            ),
            (Heading::Stars, self.afar.is_met()),
        ];
        let begun = marks.into_iter().filter(|&(_, is_begun)| is_begun);
        let tales = (0..self.afar.count().div_ceil(ROUND)).map(Heading::Tale);
        Some(begun.map(|(heading, _)| heading).chain(tales).collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::afar::tales::TALES;

    fn all() -> Vec<Heading> {
        use Heading::*;
        let tales = (0..TALES.len()).map(Tale);
        let parts = [
            Knock, Paw, Voices, Song, Luminara, Letters, Answer, RollCall, Meeting, Reply, Stars,
        ];
        let letters = Chapter::LETTERS.map(Letter);
        parts.into_iter().chain(tales).chain(letters).collect()
    }

    /// Заглавие прочтут за несколько секунд: имя — от восьми до тридцати букв, строка под ним — до пятидесяти двух.
    #[test]
    fn a_heading_is_short_enough_to_be_read_at_a_glance() {
        for heading in all() {
            let [title, words] =
                [heading.title(), heading.words()].map(|line| line.chars().count());
            assert!((8..=30).contains(&title), "{heading:?}: {title}");
            assert!((30..=52).contains(&words), "{heading:?}: {words}");
        }
    }

    /// У каждой части своя картинка, и нарисована она целиком в своём квадрате.
    #[test]
    fn every_heading_has_its_own_picture() {
        let side = 2.0;
        let edge = f64::from(side) * emblem::SIZE as f64;
        for heading in all() {
            let mut canvas = Canvas::default();
            heading.draw(&mut canvas, Vec2::new(10.0, 20.0), side);
            assert!(canvas.list.len() > 20, "{heading:?}");
            for shape in &canvas.list {
                let area = shape.bounds();
                let (x, y) = (f64::from(area.x), f64::from(area.y));
                let (right, low) = (f64::from(area.right()), f64::from(area.bottom()));
                assert!(x >= 10.0 && y >= 20.0 && right <= 10.0 + edge && low <= 20.0 + edge);
            }
        }
    }
}
