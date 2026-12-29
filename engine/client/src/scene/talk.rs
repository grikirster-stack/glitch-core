//! Разговор с друзьями: облачка над котиками, последние сообщения и кого не слушаем
//! (scripts/net/net_chat.gd). Что в сообщении услышат, решил уже мир. Здесь — показывать ли его этому игроку:
//! настройка «Чат» на своём устройстве только урезает.
use super::{bag::Wish, crew::lift, folk::Bubble, Scene, FULL_ROWS};
use crate::screen::Device;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    chat::{clean, Line, Mode, Words, LONGEST},
    godot::{Dictionary, Variant},
    math::Vec2,
    world::{Command, Speech, STEP},
};

/// Сколько последних сообщений помнит окно.
const HISTORY: usize = 30;
/// Букв в строке облачка и его низ над серединой котика: выше ника.
const COLUMNS: usize = 22;
const LOW: i32 = -35;
/// Выше этого облачко над соседними не поднимается.
const HIGH: f32 = 120.;

pub(super) struct Message {
    pub uid: i64,
    pub nick: String,
    pub text: String,
    pub is_own: bool,
    /// Номер реплики у сервера: по нему её поправят. Ноль — поправок не будет.
    n: u64,
}

#[derive(Default)]
pub(super) struct Talks {
    pub history: Vec<Message>,
    /// Что сейчас над котиками: номер профиля и номер реплики.
    bubbles: Vec<(i64, u64, Speech)>,
    /// Уже подсказали, как открыть чат.
    hinted: bool,
}

#[cfg(test)]
impl Talks {
    pub fn count(&self) -> usize {
        self.bubbles.len()
    }

    /// Что сейчас написано над этим котиком.
    pub fn over(&self, uid: i64) -> Option<&str> {
        let mut bubbles = self.bubbles.iter();
        let bubble = bubbles.find(|(known, ..)| *known == uid);
        bubble.map(|(.., speech)| speech.text.as_str())
    }
}

/// Сколько секунд висит облачко: длинное читают дольше.
fn lasts(text: &str) -> f64 {
    (2.5 + 0.06 * text.chars().count() as f64).clamp(3., 6.5)
}

impl Scene {
    /// Чем этот игрок может говорить и что видит: не больше, чем разрешили мир и его настройка.
    pub(super) fn chat_mode(&self) -> Mode {
        if self.is_shared() {
            self.world.chat_mode().min(self.chat)
        } else {
            Mode::Off
        }
    }

    /// Есть ли с кем поговорить и можно ли.
    pub(super) fn can_chat(&self) -> bool {
        self.has_company() && self.chat_mode() > Mode::Off
    }

    pub(super) fn say_phrase(&mut self, phrase: usize) {
        self.ask(Command::Say(Words::Phrase(phrase as u8)));
    }

    pub(super) fn say_text(&mut self, text: &str) {
        self.ask(Command::Say(Words::Text(Line::new(text))));
    }

    /// Кто-то из котиков, может быть и свой, сказал это вслух.
    pub(super) fn hear_talk(&mut self, who: usize, words: &Words, text: String) {
        let least = match words {
            Words::Phrase(_) => Mode::Phrases,
            Words::Text(_) => Mode::Text,
        };
        self.show_talk(who, least, 0, text);
    }

    /// То же, но что услышат, решил сервер. Фильтруем и сами: он мог быть и чужим.
    pub(super) fn hear_line(&mut self, uid: i64, n: u64, text: &str) {
        let text = clean(text, LONGEST).text;
        if let Some(who) = self.world.seat_of(uid).filter(|_| !text.is_empty()) {
            self.show_talk(who, Mode::Text, n, text);
        }
    }

    /// Цензор ответил позже, чем реплику `n` услышали: её слова меняются везде, где они ещё видны.
    pub(super) fn mend_talk(&mut self, n: u64, text: &str) {
        let text = clean(text, LONGEST).text;
        let Some(party) = &mut self.party else { return };
        let talks = &mut party.talks;
        let mut history = talks.history.iter_mut().rev();
        let Some(message) = history.find(|message| n != 0 && message.n == n) else {
            return;
        };
        let old = std::mem::replace(&mut message.text, text.clone());
        let note = |words: &str| format!("{}: {words}", message.nick);
        let (old, new) = (note(&old), note(&text));
        let mut bubbles = talks.bubbles.iter_mut();
        if let Some((.., speech)) = bubbles.find(|(_, known, _)| *known == n) {
            // Новые слова читают заново.
            speech.left = speech.left.max(lasts(&text));
            speech.text = text;
        }
        if self.notes.replace(&old, &new) {
            self.arrange_notes();
        }
    }

    fn show_talk(&mut self, who: usize, least: Mode, n: u64, text: String) {
        let uid = self.world.uid_of(who);
        if self.chat_mode() < least || self.unheard.contains_key(&uid) {
            return;
        }
        let (nick, is_own) = (
            self.world.nick_of(who).to_owned(),
            self.world.is_own(Some(who)),
        );
        let Some(party) = &mut self.party else { return };
        let talks = &mut party.talks;
        talks.bubbles.retain(|(known, ..)| *known != uid);
        let speech = Speech {
            age: 0.,
            left: lasts(&text),
            text: text.clone(),
        };
        talks.bubbles.push((uid, n, speech));
        // Свои слова видно над котиком, а друг мог сказать и издалека.
        let note = (!is_own).then(|| format!("{nick}: {text}"));
        talks.history.push(Message {
            uid,
            nick,
            text,
            is_own,
            n,
        });
        let extra = talks.history.len().saturating_sub(HISTORY);
        talks.history.drain(..extra);
        if let Some(note) = note {
            // Подписи клавиш здесь не меняем: буква E тут просто буква.
            self.notes.notify(&note, self.letters(), FULL_ROWS);
            self.arrange_notes();
        }
    }

    pub(super) fn step_talks(&mut self) {
        let is_open = self.can_chat();
        let Some(party) = &mut self.party else { return };
        let talks = &mut party.talks;
        for (.., speech) in &mut talks.bubbles {
            (speech.age, speech.left) = (speech.age + STEP, speech.left - STEP);
        }
        talks.bubbles.retain(|(.., speech)| speech.left > 0.);
        if is_open && !std::mem::replace(&mut talks.hinted, true) {
            self.say(match self.device {
                Device::Keys => "T - сказать друзьям",
                Device::Gamepad => "Сказать друзьям: пауза, «Друзья»",
                Device::Touch => "Сказать друзьям: кнопка «чат»",
            });
        }
    }

    pub(super) fn draw_talks(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(party) = &self.party else { return };
        // Котики часто стоят рядом: новое облачко встаёт над головой, прежние — выше него.
        let mut placed: Vec<Rect> = Vec::new();
        for (uid, _, speech) in party.talks.bubbles.iter().rev() {
            let at = self.whereabouts(*uid);
            let Some(at) = at.filter(|at| frame.contains(at.x, at.y)) else {
                continue;
            };
            // Слова друга не переводим, но заглавные буквы — языка игрока.
            let mut bubble = Bubble::told(speech, &speech.text, COLUMNS, LOW, self.lang);
            bubble.rise(lift(bubble.place(at, frame), &placed, HIGH));
            placed.push(bubble.place(at, frame).grow(2.));
            sketch.move_to(at);
            bubble.draw(sketch, at, frame);
        }
        sketch.move_to(Vec2::default());
    }

    pub(super) fn has_unheard(&self) -> bool {
        !self.unheard.is_empty()
    }

    /// Перестать слушать этого игрока или слушать снова. Запомнит это профиль.
    pub(super) fn turn_ear(&mut self, uid: i64, nick: &str) -> Wish {
        let mut unheard = self.unheard.clone();
        if unheard.remove(&uid).is_none() {
            unheard.insert(uid, nick.into());
        }
        let rows = unheard.iter();
        let rows = rows.map(|(&uid, nick)| (Variant::Int(uid), nick.as_str().into()));
        let rows = Variant::Dictionary(Dictionary(rows.collect()));
        Wish::Set("chat", "muted", rows)
    }
}
