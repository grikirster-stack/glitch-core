//! Луминара на карточке и на странице «История»: семь голосов у озера ждут одного слова. Зовут к ним, пока не спели в первый
//! раз, а потом страница подсказывает только одно: по имени можно позвать и друга со звезды.

use super::{
    middle,
    page::{Todo, EVENING, LAKE},
    step, todo, Heading, Picto, Step, StoryAct,
};
use crate::{
    echo::lumin::VOICES,
    world::{petal, GameWorld, RAINBOW},
};
use alloc::format;

pub(super) const TITLE: &str = "Луминара";
const SAY_IT: &str = "Скажи хору одно слово";
const WAITS: &str = "Семь голосов у озера ждут одного слова: повторят — и услышат все миры";

impl GameWorld {
    /// Хор запел и зовёт: до рассвета карточка ведёт к озеру, раньше звезды и раньше прогулки к роще. Раньше него только
    /// котёнок, который обещал отозваться.
    pub(super) fn choir_step(&self) -> Option<Step> {
        let has_called = self.echo.song.said.called == self.clock.day;
        if !has_called || !self.is_choir_evening() || !self.choir_waits() {
            return None;
        }
        let bank = middle(self.echo.shore?.bank);
        let step = step(SAY_IT, petal(RAINBOW), Some(bank), 190, WAITS);
        Some(step.drawn(Picto::Song).titled(TITLE))
    }

    pub(super) fn choir_act(&self) -> Option<StoryAct> {
        let song = &self.echo.song;
        if !song.is_whole() {
            return None;
        }
        let next = if song.said.word.is_some() {
            self.choir_name_todo()
        } else if self.echo.shore.is_none() {
            Some(todo(Picto::Paw, LAKE[0], LAKE[1]))
        } else if self.choir_waits() {
            Some(todo(Picto::Song, SAY_IT, WAITS))
        } else {
            Some(todo(Picto::Moon, EVENING, WAITS))
        };
        // Картинки в небе у каждого третьего слога свои. Что от чего зависит, страница не говорит, а счёт ведёт.
        let seen = song.said.seen();
        Some(StoryAct {
            title: TITLE,
            heading: Some(Heading::Luminara),
            count: (seen > 0).then_some((seen, VOICES)),
            todos: next.into_iter().collect(),
        })
    }

    /// Имя — это слово, на которое отзываются.
    fn choir_name_todo(&self) -> Option<Todo> {
        let friend = self
            .afar
            .friends()
            .first()
            .copied()
            .filter(|_| self.has_horn())?;
        let has_called = self.echo.song.said.has_called;
        (!has_called).then(|| {
            let how = format!(
                "Вечером спой с хором его имя — «{}». Он услышит и утром позвонит!",
                friend.title()
            );
            todo(Picto::Song, "Позови друга со звезды", how)
        })
    }
}
