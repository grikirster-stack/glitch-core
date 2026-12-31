//! Разговор с друзьями: облачка над котиками, последние сообщения и кого не слушаем
//! (scripts/net/net_chat.gd). Что в сообщении услышат, решил уже мир. Здесь — показывать ли его этому игроку:
//! настройка «Чат» на своём устройстве только урезает.
use super::{bag::Wish, crew::lift, folk::Bubble, Scene, FULL_ROWS};
use crate::screen::Device;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    chat::{clean, Line, Mode, Note, Words, LONGEST, PHRASES},
    godot::{Dictionary, Variant},
    math::Vec2,
    world::{Command, Speech, STEP},
};
use std::collections::BTreeMap;

/// Сколько последних сообщений помнит окно.
const HISTORY: usize = 30;
/// Букв в строке облачка и его низ над серединой котика: выше ника.
const COLUMNS: usize = 22;
const LOW: i32 = -35;
/// Выше этого облачко над соседними не поднимается.
const HIGH: f32 = 120.;
/// Столько секунд ждём, что сервер решит о своей реплике. Дольше он её не держит — значит, не услышит никто.
const DRAFT: f64 = 12.;
/// С этими словами сервер от реплики отказывается.
const REFUSALS: [Note; 3] = [Note::Fast, Note::Repeat, Note::Rest];

pub(super) struct Message {
    pub uid: i64,
    pub nick: String,
    pub text: String,
    pub is_own: bool,
    /// Из какого края он говорит, на языке игрока. Пусто — он здесь.
    place: String,
    /// Номер реплики у сервера: по нему её поправят. Ноль — поправок не будет.
    n: u64,
}

impl Message {
    /// Строка соседа мира: он пишет в чат, как игроки.
    pub fn of_resident(uid: i64, nick: String, text: String) -> Self {
        Self {
            uid,
            nick,
            text,
            is_own: false,
            place: String::new(),
            n: 0,
        }
    }

    /// «Мура: привет», а издалека — «Мура (Снег): привет».
    pub fn line(&self) -> String {
        let Self {
            nick, text, place, ..
        } = self;
        match place.as_str() {
            "" => format!("{nick}: {text}"),
            place => format!("{nick} ({place}): {text}"),
        }
    }

    /// Написал ли её сосед мира. На него не жалуются: слова ему дал файл мира.
    pub fn is_of_resident(&self) -> bool {
        self.uid < 0
    }
}

#[derive(Default)]
pub(super) struct Talks {
    pub history: Vec<Message>,
    /// Что сейчас над котиками: номер профиля и номер реплики.
    bubbles: Vec<(i64, u64, Speech)>,
    /// Свои реплики по порядку, пока их читает сервер. Видит их только сам говорящий.
    drafts: Vec<Speech>,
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

    /// Свои слова, о которых сервер ещё не решил.
    pub fn drafts(&self) -> Vec<&str> {
        self.drafts
            .iter()
            .map(|draft| draft.text.as_str())
            .collect()
    }
}

impl Talks {
    /// Записать сообщение в окно чата. Самое давнее уступает ему место.
    pub fn keep(&mut self, message: Message) {
        self.history.push(message);
        let extra = self.history.len().saturating_sub(HISTORY);
        self.history.drain(..extra);
    }

    /// Свою реплику услышали. Сколько она уже провисела над котиком: второй раз облачко не растёт.
    fn confirm(&mut self, text: &str) -> f64 {
        // Порядок сервер хранит. До этой ещё стоят другие — значит, их не услышит никто. А мурчание и пересказ
        // с черновиком не совпадут, тогда это самая давняя.
        let same = self.drafts.iter().position(|draft| draft.text == text);
        let count = (same.unwrap_or(0) + 1).min(self.drafts.len());
        let known = self.drafts.drain(..count).next_back();
        known.map_or(0., |draft| draft.age)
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

    /// Чьи слова этот игрок читает. В одиночной игре решает только его настройка.
    pub(super) fn reads(&self) -> Mode {
        if self.is_shared() {
            self.chat_mode()
        } else {
            self.chat
        }
    }

    /// Есть ли с кем поговорить и можно ли.
    pub(super) fn can_chat(&self) -> bool {
        self.has_listeners() && self.chat_mode() > Mode::Off
    }

    pub(super) fn say_phrase(&mut self, phrase: usize) {
        self.ask(Command::Say(Words::Phrase(phrase as u8)));
    }

    pub(super) fn say_text(&mut self, text: &str) {
        // Дома ответ приходит сразу, а на сервере реплику ещё прочтёт цензор. Свои слова видно и до того.
        let draft = clean(text, LONGEST).text;
        let is_read = self.world.is_served() && !draft.is_empty();
        if let Some(party) = self.party.as_mut().filter(|_| is_read) {
            party.talks.drafts.push(Speech {
                age: 0.,
                left: DRAFT,
                text: draft,
            });
        }
        self.ask(Command::Say(Words::Text(Line::new(text))));
    }

    /// Сервер сказал это только своему котику. Не отказ ли это от его последней реплики?
    pub(super) fn heed_refusal(&mut self, words: &str) {
        if REFUSALS.iter().any(|note| note.words() == words) {
            self.drop_draft();
        }
    }

    /// Последнюю свою реплику не услышит никто.
    pub(super) fn drop_draft(&mut self) {
        if let Some(party) = &mut self.party {
            party.talks.drafts.pop();
        }
    }

    /// Кто-то из котиков, может быть и свой, сказал это вслух.
    pub(super) fn hear_talk(&mut self, who: usize, words: &Words, text: String) {
        let (least, text) = match words {
            // По сети идёт номер готовой фразы, и каждый читает её на своём языке.
            Words::Phrase(_) => (Mode::Phrases, self.lang.text(&text).to_owned()),
            Words::Text(_) => (Mode::Text, text),
        };
        self.show_talk(who, least, 0, text);
    }

    /// То же, но что услышат, решил сервер. Фильтруем и сами: он мог быть и чужим.
    pub(super) fn hear_line(&mut self, uid: i64, n: u64, text: &str) {
        let text = clean(text, LONGEST).text;
        if text.is_empty() {
            return;
        }
        match self.world.seat_of(uid) {
            Some(who) => self.show_talk(who, Mode::Text, n, text),
            None => self.show_far_talk(uid, Mode::Text, n, text),
        }
    }

    /// Друг сказал готовую фразу в другом краю.
    pub(super) fn hear_far_phrase(&mut self, uid: i64, phrase: u8) {
        if let Some(words) = PHRASES.get(usize::from(phrase)) {
            let text = self.lang.text(words).to_owned();
            self.show_far_talk(uid, Mode::Phrases, 0, text);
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
        let old = message.line();
        message.text.clone_from(&text);
        let new = message.line();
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
        let is_line = least == Mode::Text;
        let speech = Speech {
            age: if is_own && is_line {
                talks.confirm(&text)
            } else {
                0.
            },
            left: lasts(&text),
            text: text.clone(),
        };
        talks.bubbles.push((uid, n, speech));
        self.keep_talk(Message {
            uid,
            nick,
            text,
            is_own,
            place: String::new(),
            n,
        });
    }

    /// Говорит друг из другого края вселенной. Котика его тут нет, поэтому и облачка нет.
    fn show_far_talk(&mut self, uid: i64, least: Mode, n: u64, text: String) {
        if self.chat_mode() < least || self.unheard.contains_key(&uid) {
            return;
        }
        let Some(friend) = self.world.far_friend(uid) else {
            return;
        };
        self.keep_talk(Message {
            uid,
            nick: friend.nick.clone(),
            text,
            is_own: false,
            place: self.far_place(friend),
            n,
        });
    }

    /// Сообщение — в окно чата, а чужое и в ленту: свои слова видно над котиком, а друг мог сказать и издалека.
    fn keep_talk(&mut self, message: Message) {
        let Some(party) = &mut self.party else { return };
        let note = (!message.is_own).then(|| message.line());
        party.talks.keep(message);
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
        let bubbles = talks.bubbles.iter_mut().map(|(.., speech)| speech);
        for speech in bubbles.chain(&mut talks.drafts) {
            (speech.age, speech.left) = (speech.age + STEP, speech.left - STEP);
        }
        talks.bubbles.retain(|(.., speech)| speech.left > 0.);
        talks.drafts.retain(|draft| draft.left > 0.);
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
        // Котики часто стоят рядом: новое облачко встаёт над головой, прежние — выше него. Облачко соседа мира уже стоит.
        let resident = self.resident_bubble();
        let resident = resident.map(|(bubble, at)| bubble.place(at, frame).grow(2.));
        let mut placed: Vec<Rect> = resident.into_iter().collect();
        // Над своим — то, что он сказал последним, пусть об этом ещё думает сервер.
        let own = party.uid();
        let draft = party.talks.drafts.last();
        let heard = party.talks.bubbles.iter().rev();
        let heard = heard.filter(|(uid, ..)| draft.is_none() || *uid != own);
        let heard = heard.map(|(uid, _, speech)| (*uid, speech, false));
        let draft = draft.map(|draft| (own, draft, true));
        for (uid, speech, is_draft) in draft.into_iter().chain(heard) {
            let at = self.whereabouts(uid);
            let Some(at) = at.filter(|at| frame.contains(at.x, at.y)) else {
                continue;
            };
            // Слова друга не переводим, но заглавные буквы — языка игрока.
            let mut bubble = Bubble::told(speech, &speech.text, COLUMNS, LOW, self.lang);
            if is_draft {
                bubble.pale();
            }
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
        Wish::Set("chat", "muted", toggled(&self.unheard, uid, nick))
    }
}

/// Список игроков для профиля: этого убрать, а если его там нет — вписать.
pub(super) fn toggled(list: &BTreeMap<i64, String>, uid: i64, nick: &str) -> Variant {
    let mut list = list.clone();
    if list.remove(&uid).is_none() {
        list.insert(uid, nick.into());
    }
    let rows = list
        .iter()
        .map(|(uid, nick)| (Variant::Int(*uid), nick.as_str().into()));
    Variant::Dictionary(Dictionary(rows.collect()))
}
