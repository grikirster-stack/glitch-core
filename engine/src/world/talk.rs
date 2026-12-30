//! Разговор в общем мире (scripts/net/net_chat.gd). Сообщение приходит командой, и что в нём услышат, каждый
//! мир решает сам: фильтр и счёт плохих слов у всех одни.

use super::GameWorld;
use crate::{
    chat::{Mode, Note, Talker, Words},
    state::State,
};
use alloc::{string::String, vec::Vec};

/// Скольких говоривших мир помнит. Кто вышел и вернулся, того счёт не начинается заново.
const TALKERS: usize = 256;

#[derive(Clone, Debug, Default, State)]
pub(super) struct Talk {
    /// Чем здесь можно говорить: решает хозяин мира.
    pub mode: Mode,
    /// Цензор сервера замолчал: пока он не вернётся, говорят готовыми фразами (ADR-014, § 3.12).
    pub rests: bool,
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
}

impl GameWorld {
    /// Чем говорят в этом мире.
    pub fn chat_mode(&self) -> Mode {
        self.talk.mode
    }

    /// Закрыт ли свой текст, пока отдыхает цензор сервера. Кто только вошёл, узнаёт это из снимка.
    pub fn is_text_resting(&self) -> bool {
        self.talk.rests
    }

    /// Котик, чей ход, сказал это друзьям. В ответе — что они услышат.
    pub(super) fn speak(&mut self, words: &Words) -> Option<String> {
        if !self.is_open_to_friends() {
            return None;
        }
        let (mode, now, rests) = (self.talk.mode, self.talk.time, self.talk.rests);
        let talker = self.talk.talker(self.uid);
        let judged = match words {
            // Закрытый текст никуда не идёт, даже в счёт частоты.
            Words::Text(_) if rests => Err(Some(Note::Rest)),
            _ => talker.judge(now, mode, words),
        };
        let (heard, note) = match judged {
            Ok((heard, note)) => (Some(heard), note),
            Err(note) => (None, note),
        };
        let note = note.filter(|&note| talker.is_news(now, note));
        self.said.extend(note.map(|note| note.words().into()));
        if let (Words::Phrase(number), Some(_)) = (words, &heard) {
            self.keeper_hears((*number).into());
        }
        heard
    }
}
