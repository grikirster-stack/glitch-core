//! Решение по каждому сообщению чата (scripts/core/chat_rules.gd): режим, частота, повтор, фильтр. Плохие
//! слова не наказывают, а обезвреживают: у кого их много, того пять минут слышно мурчанием.

use super::filter::{clean, clean_digits, digits_in, purr, tidy, LONGEST};
use crate::state::State;
use alloc::{format, string::String, vec::Vec};

/// Готовые фразы. По сети идёт номер — только дописывать в конец.
pub const PHRASES: [&str; 16] = [
    "Привет!",
    "Пока!",
    "Спасибо!",
    "Да",
    "Нет",
    "Иди сюда!",
    "Я тут!",
    "Где ты?",
    "Помоги!",
    "Тени идут!",
    "Давай строить!",
    "Пойдём копать!",
    "Есть руда!",
    "Нужна еда",
    "Молодец!",
    "Мяу!",
];

/// В запасе столько сообщений, одно возвращается за столько секунд.
const BURST: f64 = 3.0;
const REFILL: f64 = 2.0;
/// То же самое второй раз — не раньше.
const REPEAT: f64 = 6.0;
/// Столько плохих сообщений за столько секунд — и столько же секунд мурчания.
const STRIKES: usize = 4;
const STRIKE_WINDOW: f64 = 300.0;
const PURRS_FOR: f64 = 300.0;
/// Столько цифр от одного котика за столько секунд — дальше числа заменяем.
const DIGITS: usize = 10;
const DIGIT_WINDOW: f64 = 45.0;
/// Одно и то же замечание — не чаще.
const TELL_EVERY: f64 = 1.5;

/// Чем можно говорить. Меньшее из двух: чего нельзя в мире или на своём устройстве, того нет.
#[derive(Clone, Copy, Debug, Default, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Mode {
    #[default]
    Off,
    Phrases,
    Text,
}

impl Mode {
    pub const ALL: [Self; 3] = [Self::Off, Self::Phrases, Self::Text];

    /// Слово этой настройки в профиле.
    pub fn key(self) -> &'static str {
        ["off", "phrases", "text"][self as usize]
    }

    pub fn from_key(key: &str) -> Option<Self> {
        let key = key.trim().to_lowercase();
        Self::ALL.into_iter().find(|mode| mode.key() == key)
    }
}

#[derive(Clone, Debug, PartialEq, State)]
pub enum Words {
    Phrase(u8),
    Text(Line),
}

/// Свой текст, каким его написали. Фильтрует его каждый мир сам.
#[derive(Clone, Debug, PartialEq)]
pub struct Line(String);

impl Line {
    pub fn new(raw: &str) -> Self {
        Self(tidy(raw, LONGEST))
    }
}

impl State for Line {
    fn write(&self, out: &mut Vec<u8>) {
        self.0.write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        // Длиннее ни одна игра не пришлёт.
        let line = String::read(input)?;
        (line.chars().count() <= LONGEST * 2).then_some(Self(line))
    }
}

/// Что сказать самому говорящему.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Note {
    Off,
    OnlyPhrases,
    Fast,
    Repeat,
    Rude,
    Private,
    /// Плохих слов слишком много: дальше мурчание.
    WillPurr,
    Purrs,
    /// Цензор сервера молчит, и свой текст закрыт (ADR-014, § 3.12).
    Rest,
}

impl Note {
    pub fn words(self) -> &'static str {
        match self {
            Self::Off => "Чат в этой игре выключен",
            Self::OnlyPhrases => "Здесь говорят только готовыми фразами",
            Self::Fast => "Не так быстро — подожди пару секунд",
            Self::Repeat => "Это уже было в чате — подожди немного",
            Self::Rude => "Грубые слова в чате превращаются в «мяу» и «мур»",
            Self::Private => "Не пиши в чате телефон, адрес и соцсети — это небезопасно",
            Self::WillPurr => {
                "Слишком много запрещённых слов. Пять минут твои слова будут мурчанием"
            }
            Self::Purrs => "Сейчас твои слова слышны мурчанием. Готовые фразы — как обычно",
            Self::Rest => "Кот-цензор отдыхает. Пока говори готовыми фразами",
        }
    }
}

/// Что мир помнит о том, кто говорит.
#[derive(Clone, Debug, State)]
pub struct Talker {
    /// Сколько сообщений в запасе и когда считали.
    ready: f64,
    counted: Option<f64>,
    last: Option<(String, f64)>,
    strikes: Vec<f64>,
    purrs_until: f64,
    digits: Vec<(f64, usize)>,
    told: Option<(Note, f64)>,
}

impl Default for Talker {
    fn default() -> Self {
        Self {
            ready: BURST,
            counted: None,
            last: None,
            strikes: Vec::new(),
            purrs_until: 0.0,
            digits: Vec::new(),
            told: None,
        }
    }
}

/// Что услышат все и что при этом заметить самому говорящему. Или почему не услышит никто: `None` — молча.
type Verdict = Result<(String, Option<Note>), Option<Note>>;

impl Talker {
    pub fn judge(&mut self, now: f64, mode: Mode, words: &Words) -> Verdict {
        let (heard, key, note) = match words {
            _ if mode == Mode::Off => return Err(Some(Note::Off)),
            Words::Text(_) if mode < Mode::Text => return Err(Some(Note::OnlyPhrases)),
            Words::Phrase(i) if usize::from(*i) >= PHRASES.len() => return Err(None),
            _ if !self.take(now) => return Err(Some(Note::Fast)),
            Words::Phrase(i) => (PHRASES[usize::from(*i)].into(), format!("#{i}"), None),
            Words::Text(Line(line)) => self.listen(now, line).ok_or(None)?,
        };
        if self.repeats(now, key) {
            return Err(Some(Note::Repeat));
        }
        Ok((heard, note))
    }

    /// Свой текст: что услышат, по чему узнать повтор и что заметить. `None` — от него ничего не осталось.
    fn listen(&mut self, now: f64, line: &str) -> Option<(String, String, Option<Note>)> {
        let mut clean = clean(line, LONGEST);
        if self.dictates(now, digits_in(&clean.text)) {
            let hidden = clean_digits(&clean.text);
            clean.text = hidden.text;
            clean.hits += hidden.hits;
            clean.is_private |= hidden.is_private;
        }
        if clean.text.is_empty() {
            return None;
        }
        let key = clean.text.to_lowercase();
        if now < self.purrs_until {
            return Some((purr(&clean.text), key, Some(Note::Purrs)));
        }
        let note = match clean.hits {
            0 => None,
            _ if self.strike(now) => Some(Note::WillPurr),
            _ if clean.is_private => Some(Note::Private),
            _ => Some(Note::Rude),
        };
        Some((clean.text, key, note))
    }

    /// До этой секунды мира свой текст слышен мурчанием. Срок раньше нынешнего снимает мурчание.
    pub fn hush(&mut self, until: f64) {
        self.purrs_until = until;
    }

    /// Это замечание ему ещё не говорили только что.
    pub fn is_news(&mut self, now: f64, note: Note) -> bool {
        let is_old = |&(told, at): &(Note, f64)| told == note && now - at < TELL_EVERY;
        if self.told.as_ref().is_some_and(is_old) {
            return false;
        }
        self.told = Some((note, now));
        true
    }

    fn take(&mut self, now: f64) -> bool {
        let since = self.counted.replace(now).unwrap_or(now);
        self.ready = (self.ready + (now - since).max(0.0) / REFILL).min(BURST);
        let is_ready = self.ready >= 1.0;
        if is_ready {
            self.ready -= 1.0;
        }
        is_ready
    }

    fn repeats(&mut self, now: f64, key: String) -> bool {
        let is_same = |(last, at): &(String, f64)| *last == key && now - at < REPEAT;
        let repeats = self.last.as_ref().is_some_and(is_same);
        if !repeats {
            self.last = Some((key, now));
        }
        repeats
    }

    /// Набралось ли цифр на телефон.
    fn dictates(&mut self, now: f64, digits: usize) -> bool {
        self.digits.retain(|(at, _)| now - at <= DIGIT_WINDOW);
        if digits == 0 {
            return false;
        }
        self.digits.push((now, digits));
        self.digits.iter().map(|(_, digits)| digits).sum::<usize>() >= DIGITS
    }

    /// Ещё одно плохое сообщение. Набралось слишком много — дальше мурчание. Сюда же идёт реплика, которую
    /// счёл плохой цензор сервера.
    pub fn strike(&mut self, now: f64) -> bool {
        self.strikes.push(now);
        self.strikes.retain(|at| now - at <= STRIKE_WINDOW);
        let is_enough = self.strikes.len() >= STRIKES;
        if is_enough {
            self.strikes.clear();
            self.purrs_until = self.purrs_until.max(now + PURRS_FOR);
        }
        is_enough
    }
}
