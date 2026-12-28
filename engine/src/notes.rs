//! Лента HUD (scripts/ui/hud.gd). Время чтения зависит от того, какие оповещения
//! поместились целиком. В очереди самая старая запись первая, на экране свежие внизу.
use crate::math::floor;
use alloc::{rc::Rc, string::String, vec::Vec};

const LIMIT: usize = 14;
/// Букв в строке ленты у игры на Godot. Здесь строка может быть и короче.
const LONG: usize = 56;
const WAIT_MAX: f64 = 50.;
pub const FADE_STEPS: u8 = 15;

pub struct Note {
    /// Один вызов notify может занимать несколько записей. У них общий исходный текст.
    original: Rc<str>,
    pub text: String,
    /// Цвет в формате 0xRRGGBB. У обычных сообщений его задаёт HUD.
    pub ink: Option<u32>,
    pub ttl: f64,
    /// Сколько секунд ещё читать развёрнутую длинную запись.
    pub need: f64,
    /// Сколько секунд ещё показывать короткую запись целиком.
    pub show: f64,
    pub wait: f64,
}

impl Note {
    /// `row` — букв в строке. Что в неё не влезло, разворачивают и читают в свою очередь.
    fn new(original: Rc<str>, text: String, row: usize, ink: Option<u32>) -> Self {
        let len = text.chars().count();
        let read = len as f64 / 22.;
        let (need, show) = if len > row.min(LONG) {
            (read.clamp(2.5, 7.), 0.)
        } else {
            (0., read.clamp(1.5, 2.5))
        };
        Self {
            original,
            text,
            ink,
            ttl: (5. + (len as f64 - 36.) / 12.).clamp(5., 10.),
            need,
            show,
            wait: 0.,
        }
    }

    pub fn original(&self) -> &str {
        &self.original
    }

    /// Последние полторы секунды яркость меняется каждые 0,1 с.
    pub fn fade(&self) -> u8 {
        (-floor(-self.ttl / 1.5 * f64::from(FADE_STEPS))).clamp(0, FADE_STEPS.into()) as u8
    }
}

#[derive(Default)]
pub struct Feed {
    notes: Vec<Note>,
}

impl Feed {
    pub fn notes(&self) -> &[Note] {
        &self.notes
    }

    pub fn clear(&mut self) {
        self.notes.clear();
    }

    /// Первое непрочитанное длинное сообщение, иначе самое свежее.
    pub fn featured(&self) -> Option<usize> {
        self.notes
            .iter()
            .position(|n| n.need > 0.)
            .or_else(|| self.notes.len().checked_sub(1))
    }

    /// Ширина строки в буквах моноширинного шрифта, высота развёрнутого сообщения в строках.
    pub fn notify(&mut self, text: &str, width: usize, rows: usize) {
        self.notify_with_ink(text, width, rows, None);
    }

    /// Развёрнутое сообщение сохраняет цвет во всех частях и при переносе строк.
    pub fn notify_with_ink(&mut self, text: &str, width: usize, rows: usize, ink: Option<u32>) {
        let original: Rc<str> = text.into();
        let fits = |s: &str| wrap(s, width).len() <= rows;
        if text.chars().count() <= LONG || fits(text) {
            self.notes
                .push(Note::new(original, text.into(), width, ink));
        } else {
            let mut part = String::new();
            for sentence in sentences(text) {
                let before = part.len();
                if before != 0 {
                    part.push(' ');
                }
                part.push_str(sentence);
                if before != 0 && !fits(&part) {
                    part.truncate(before);
                    self.notes
                        .push(Note::new(original.clone(), part, width, ink));
                    part = sentence.into();
                }
            }
            self.notes.push(Note::new(original, part, width, ink));
        }
        self.notes.drain(..self.notes.len().saturating_sub(LIMIT));
    }

    /// Убирает весь вопрос, включая ещё не показанные части. Другие сообщения
    /// не теряют своё место и время чтения.
    pub fn dismiss(&mut self, original: &str) {
        self.notes.retain(|n| n.original() != original);
    }

    /// Поправка хоста к реплике чата. Таймеры первой части сохраняются.
    pub fn replace(&mut self, old: &str, new: &str) -> bool {
        let Some(note) = self.notes.iter_mut().find(|n| n.original() == old) else {
            return false;
        };
        let source = core::mem::replace(&mut note.original, new.into());
        note.text = new.into();
        self.notes.retain(|n| !Rc::ptr_eq(&n.original, &source));
        true
    }

    /// В `shown` стоят биты полностью показанных записей. Возвращает true, когда
    /// после шага изменился состав или порядок показа и пора заново разложить строки.
    pub fn age(&mut self, delta: f64, feed_on: bool, shown: u16) -> bool {
        let Some(featured) = self.featured() else {
            return false;
        };
        let before = self.notes.len();
        let on = if feed_on { shown } else { 0 };
        for i in 0..before {
            let note = &self.notes[i];
            let visible = on & (1 << i) != 0;
            let twin = || {
                self.notes.iter().enumerate().any(|(j, other)| {
                    j != i && (j == featured || on & (1 << j) != 0) && note.text == other.text
                })
            };
            if note.need > 0. && i != featured && !twin() {
                continue;
            }
            if feed_on && note.show > 0. {
                if visible {
                    self.notes[i].show -= delta;
                } else if i != featured && !twin() {
                    self.notes[i].wait += delta;
                    if self.notes[i].wait < WAIT_MAX {
                        continue;
                    }
                }
            }
            let note = &mut self.notes[i];
            if note.need > 0. {
                note.need -= delta;
            }
            note.ttl -= delta;
        }
        // Сначала учитываем все повторы одной фразы, затем убираем погасшие.
        self.notes.retain(|n| n.ttl > 0.);
        before != self.notes.len() || Some(featured) != self.featured()
    }
}

/// Границы предложений в HUD. Не режем внутри кавычек, после сокращения перед
/// строчной буквой и перед тире в прямой речи.
pub(crate) fn sentences(text: &str) -> Vec<&str> {
    let mut parts = Vec::new();
    let (mut start, mut quotes, mut ended) = (0, 0usize, false);
    for (i, ch) in text.char_indices() {
        if "»”".contains(ch) {
            quotes = quotes.saturating_sub(1);
            continue;
        }
        if ch == ' ' && ended && quotes == 0 {
            if let Some(next) = text[i + 1..].chars().next() {
                if next.is_uppercase() || "«“„¿¡[(+0123456789".contains(next) {
                    parts.push(&text[start..i]);
                    start = i + 1;
                }
            }
        }
        quotes += usize::from("«“„".contains(ch));
        ended = ".!?…".contains(ch);
    }
    parts.push(&text[start..]);
    parts
}

/// Перенос по словам. Тире переходит на новую строку вместе с предыдущим словом.
fn wrap(text: &str, width: usize) -> Vec<String> {
    let mut lines = Vec::new();
    let mut line = String::new();
    for word in text.split_whitespace() {
        if !line.is_empty() && line.chars().count() + 1 + word.chars().count() > width {
            let mut carry = String::new();
            if matches!(word, "—" | "–") {
                if let Some(at) = line.rfind(' ') {
                    carry = line.split_off(at + 1);
                    line.pop();
                }
            }
            lines.push(line);
            line = carry;
        }
        if !line.is_empty() {
            line.push(' ');
        }
        line.push_str(word);
    }
    lines.push(line);
    lines
}

pub struct Line {
    pub source: usize,
    pub text: String,
}

#[derive(Default)]
pub struct Layout {
    /// Снизу вверх, как в _note_lines.
    pub lines: Vec<Line>,
    pub shown: u16,
}

impl Feed {
    /// Сначала резервируем место длинному сообщению. На остальных строках
    /// помещаются самые свежие оповещения, по строке на каждое.
    pub fn layout(&self, width: usize, rows: usize, full: usize) -> Layout {
        let mut layout = Layout::default();
        let Some(featured) = self.featured() else {
            return layout;
        };
        if rows == 0 || width == 0 {
            return layout;
        }
        let mut main = wrap(&self.notes[featured].text, width);
        let reserved = main.len().min(full.max(1)).min(rows);
        let mut spare = rows - reserved;
        for (i, note) in self.notes.iter().enumerate().rev() {
            let (mut lines, available) = if i == featured {
                (core::mem::take(&mut main), reserved)
            } else if spare > 0 {
                spare -= 1;
                (wrap(&note.text, width), 1)
            } else {
                continue;
            };
            let mut complete = true;
            if lines.len() > available {
                let last = lines.split_off(available - 1).join(" ");
                lines.push(last);
            }
            for mut text in lines.into_iter().rev() {
                if text.chars().count() > width {
                    let end = text.char_indices().nth(width - 1).unwrap().0;
                    text.truncate(end);
                    text.truncate(text.trim_end().len());
                    text.push('…');
                    complete = false;
                }
                layout.lines.push(Line { source: i, text });
            }
            if complete {
                layout.shown |= 1 << i;
            }
        }
        layout
    }
}
