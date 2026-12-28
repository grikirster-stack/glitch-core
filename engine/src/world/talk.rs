//! Разговор в общем мире (scripts/net/net_chat.gd). Сообщение приходит командой, и что в нём услышат, каждый
//! мир решает сам: фильтр и счёт плохих слов у всех одни.

use super::GameWorld;
use crate::{
    chat::{Mode, Talker, Words},
    state::State,
};
use alloc::{string::String, vec::Vec};

/// Скольких говоривших мир помнит. Кто вышел и вернулся, того счёт не начинается заново.
const TALKERS: usize = 256;

#[derive(Clone, Debug, Default, State)]
pub(super) struct Talk {
    /// Чем здесь можно говорить: решает хозяин мира.
    pub mode: Mode,
    /// Сколько секунд мир открыт друзьям.
    pub time: f64,
    talkers: Vec<(i64, Talker)>,
}

impl Talk {
    fn talker(&mut self, uid: i64) -> &mut Talker {
        let known = self.talkers.iter().position(|(known, _)| *known == uid);
        let i = known.unwrap_or_else(|| {
            if self.talkers.len() >= TALKERS {
                self.talkers.remove(0);
            }
            self.talkers.push((uid, Talker::default()));
            self.talkers.len() - 1
        });
        &mut self.talkers[i].1
    }

    /// Модератор решил: столько секунд свой текст этого котика слышен мурчанием. Ноль снимает срок.
    pub(super) fn purr(&mut self, uid: i64, seconds: f64) {
        let until = self.time + seconds.max(0.0);
        self.talker(uid).hush(until);
    }
}

impl GameWorld {
    /// Чем говорят в этом мире.
    pub fn chat_mode(&self) -> Mode {
        self.talk.mode
    }

    /// Котик, чей ход, сказал это друзьям. В ответе — что они услышат.
    pub(super) fn speak(&mut self, words: &Words) -> Option<String> {
        if !self.is_open_to_friends() {
            return None;
        }
        let (mode, now) = (self.talk.mode, self.talk.time);
        let talker = self.talk.talker(self.uid);
        let (heard, note) = match talker.judge(now, mode, words) {
            Ok((heard, note)) => (Some(heard), note),
            Err(note) => (None, note),
        };
        let note = note.filter(|&note| talker.is_news(now, note));
        self.said.extend(note.map(|note| note.words().into()));
        heard
    }
}
