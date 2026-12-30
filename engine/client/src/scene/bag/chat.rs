//! Окно чата (scripts/ui/chat_panel.gd): строка своего текста, готовые фразы и последние сообщения, а рядом с
//! чужими — «не слушать», а в мире сервера ещё и «жалоба». Сказал — окно закрылось, игра идёт дальше.
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, GOOD, PAPER, TEXT, TITLE, WARN},
    press,
    steer::nearest,
    Area, Scene, Wish,
};
use crate::{
    render::Canvas,
    scene::talk::Message,
    screen::Device,
    text::{self, wrap},
};
use mur_glitch_core::chat::{Mode, Note, LONGEST, PHRASES};
use mur_glitch_net::{Reason, Report, Verdict};

/// Фраз в ряду, сообщений в окне и ников в строке «Не слушаешь».
const COLUMNS: usize = 4;
const RECENT: usize = 3;
const UNHEARD: usize = 3;
/// Экранные клавиши: русские и латинские.
const KEYS: [[&str; 4]; 2] = [
    [
        "1234567890!?,",
        "ЙЦУКЕНГШЩЗХЪ",
        "ФЫВАПРОЛДЖЭ",
        "ЁЯЧСМИТЬБЮ-.",
    ],
    ["1234567890!?,", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM-."],
];

#[derive(Clone, Copy, Debug, PartialEq)]
enum Spot {
    Close,
    Field,
    Send,
    Phrase(usize),
    /// Не слушать автора этого сообщения из истории.
    Mute(usize),
    /// Снова слушать игрока с этим номером.
    Listen(i64),
    /// Пожаловаться на автора этого сообщения: причины встают на место фраз.
    Report(usize),
    Reason(Reason),
    /// Не жаловаться: фразы возвращаются.
    Spare,
    Key(char),
    Erase,
    Alphabet,
    /// От клавиш назад к фразам.
    Back,
}

#[derive(Default)]
pub(in crate::scene) struct ChatPanel {
    text: String,
    /// Экранные клавиши открыты. Внутри — латиница ли на них.
    keys: Option<bool>,
    /// На кого жалуемся, пока выбирают причину. Сообщение помним целиком: история тем временем растёт.
    accused: Option<Accused>,
}

#[derive(Clone, Debug)]
struct Accused {
    uid: i64,
    nick: String,
    text: String,
}

/// Размеры под мышь и под палец.
struct Plan {
    big: i32,
    frame: Area,
    close: Area,
    field: Area,
    send: Area,
    /// Первая фраза и шаг до соседних.
    phrase: Area,
    step: (i32, i32),
    /// Первое сообщение, шаг до следующего и ширина кнопок рядом с ним.
    line: Area,
    down: i32,
    mute: i32,
    report: i32,
    /// Экранная клавиша, шаг до соседней и ряд под ними.
    key: Area,
    pitch: (i32, i32),
}

static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 44, 532, 240),
    close: Area(561, 51, 17, 15),
    field: Area(66, 74, 426, 21),
    send: Area(498, 74, 76, 21),
    phrase: Area(66, 103, 122, 20),
    step: (128, 25),
    line: Area(66, 208, 508, 15),
    down: 18,
    mute: 72,
    report: 52,
    key: Area(66, 103, 36, 18),
    pitch: (39, 21),
};

static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, 640, 360),
    close: Area(536, 4, 96, 34),
    field: Area(8, 44, 486, 36),
    send: Area(500, 44, 132, 36),
    phrase: Area(8, 88, 153, 34),
    step: (157, 38),
    line: Area(8, 244, 624, 34),
    down: 38,
    mute: 136,
    report: 96,
    key: Area(8, 88, 46, 40),
    pitch: (48, 44),
};

impl Plan {
    fn at(first: Area, (dx, dy): (i32, i32), column: usize, row: usize) -> Area {
        let Area(x, y, wide, tall) = first;
        Area(x + dx * column as i32, y + dy * row as i32, wide, tall)
    }

    fn line(&self, row: usize) -> Area {
        Self::at(self.line, (0, self.down), 0, row)
    }

    /// Ряды клавиш посередине, а под ними — пробел и служебные.
    fn keys(&self, latin: bool) -> Vec<(Spot, Area)> {
        let mut keys = Vec::new();
        let (left, full) = (self.key.0, 13 * self.pitch.0);
        for (row, letters) in KEYS[usize::from(latin)].into_iter().enumerate() {
            let count = letters.chars().count() as i32;
            let shift = (full - count * self.pitch.0) / 2;
            for (column, letter) in letters.chars().enumerate() {
                let Area(x, y, wide, tall) = Self::at(self.key, self.pitch, column, row);
                keys.push((Spot::Key(letter), Area(x + shift, y, wide, tall)));
            }
        }
        let y = self.key.1 + 4 * self.pitch.1;
        let gap = self.pitch.0 - self.key.2;
        let mut x = left;
        let low = [
            (Spot::Back, 3),
            (Spot::Alphabet, 2),
            (Spot::Key(' '), 5),
            (Spot::Erase, 3),
        ];
        for (spot, size) in low {
            let wide = size * self.pitch.0;
            keys.push((spot, Area(x, y, wide - gap, self.key.3)));
            x += wide;
        }
        keys
    }
}

impl Scene {
    /// Открыть чат. Не с кем или нельзя — сказать почему.
    pub(in crate::scene) fn open_chat(&mut self) {
        if !self.is_shared() {
            return;
        }
        if !self.has_company() {
            return self.say("Друзей пока нет");
        }
        if let Some(why) = self.why_silent(Mode::Phrases) {
            return self.say(why);
        }
        self.end_touch();
        self.close_window();
        self.pause = None;
        self.chat_panel = Some(ChatPanel::default());
    }

    pub(crate) fn is_chatting(&self) -> bool {
        self.chat_panel.is_some()
    }

    /// Почему нельзя сказать ни фразы, а с [`Mode::Text`] — своего.
    fn why_silent(&self, need: Mode) -> Option<&'static str> {
        let is_text = need == Mode::Text;
        if self.world.chat_mode() < need {
            Some(if is_text {
                "В этой игре говорят готовыми фразами"
            } else {
                "Чат в этой игре выключен"
            })
        } else if self.chat < need {
            Some(if is_text {
                "Свой текст выключен в настройках игры"
            } else {
                "Чат выключен в настройках игры"
            })
        } else if is_text && self.world.is_text_resting() {
            Some(Note::Rest.words())
        } else {
            None
        }
    }

    /// Мир закрыли или чат выключили — и окну тут нечего делать.
    pub(in crate::scene) fn step_chat(&mut self) {
        if self.is_chatting() && self.chat_mode() == Mode::Off {
            self.chat_panel = None;
        }
        // Свой текст закрыли посреди слова: клавиши уступают место фразам, а набранное дождётся.
        let is_closed = self.why_silent(Mode::Text).is_some();
        if let Some(panel) = self.chat_panel.as_mut().filter(|_| is_closed) {
            panel.keys = None;
        }
    }

    fn chat_plan(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Можно ли пожаловаться на это сообщение. Жалобу читает служба сервера, дома её некому передать: рядом взрослый.
    fn can_report(&self, message: &Message) -> bool {
        self.world.is_served() && !message.is_own && !message.is_of_resident()
    }

    /// Сколько места справа от сообщения занимают кнопки.
    fn beside(&self, message: &Message) -> i32 {
        let plan = self.chat_plan();
        if message.is_own {
            0
        } else if self.can_report(message) {
            plan.mute + plan.report + 12
        } else {
            plan.mute + 6
        }
    }

    /// Номера сообщений, которые сейчас в окне. Последняя строка уступает место тем, кого не слушаем.
    fn recent(&self) -> Vec<usize> {
        let count = self
            .party
            .as_ref()
            .map_or(0, |party| party.talks.history.len());
        let shown = RECENT - usize::from(self.has_unheard());
        (count.saturating_sub(shown)..count).collect()
    }

    fn chat_spots(&self) -> Vec<(Spot, Area)> {
        let (Some(panel), Some(party)) = (&self.chat_panel, &self.party) else {
            return Vec::new();
        };
        let plan = self.chat_plan();
        let mut spots = vec![(Spot::Close, plan.close)];
        if self.why_silent(Mode::Text).is_none() {
            spots.extend([(Spot::Field, plan.field), (Spot::Send, plan.send)]);
        }
        if let Some(latin) = panel.keys {
            spots.extend(plan.keys(latin));
            return spots;
        }
        if panel.accused.is_some() {
            // В первом ряду — вопрос, под ним причины, ниже — передумать.
            let reasons = Reason::ALL.into_iter().enumerate();
            let reasons = reasons
                .map(|(i, reason)| (Spot::Reason(reason), Plan::at(plan.phrase, plan.step, i, 1)));
            spots.extend(reasons);
            spots.push((Spot::Spare, Plan::at(plan.phrase, plan.step, 0, 2)));
        } else {
            let phrases = (0..PHRASES.len()).map(|i| {
                let area = Plan::at(plan.phrase, plan.step, i % COLUMNS, i / COLUMNS);
                (Spot::Phrase(i), area)
            });
            spots.extend(phrases);
        }
        for (row, i) in self.recent().into_iter().enumerate() {
            let Area(x, y, wide, tall) = plan.line(row);
            let message = &party.talks.history[i];
            if message.is_own {
                continue;
            }
            let mut right = x + wide;
            if self.can_report(message) {
                right -= plan.report;
                spots.push((Spot::Report(i), Area(right, y, plan.report, tall)));
                right -= 6;
            }
            if !self.unheard.contains_key(&message.uid) {
                let mute = Area(right - plan.mute, y, plan.mute, tall);
                spots.push((Spot::Mute(i), mute));
            }
        }
        let Area(x, y, wide, tall) = plan.line(RECENT - 1);
        let first = x + text::width(self.lang.text(HEARD_NO_MORE), plan.big) + 6;
        let room = (x + wide - first) / UNHEARD as i32;
        for (i, &uid) in self.unheard.keys().take(UNHEARD).enumerate() {
            let area = Area(first + i as i32 * room, y, room - 4, tall);
            spots.push((Spot::Listen(uid), area));
        }
        spots
    }

    /// Нажали мышью, пальцем или рамкой. Мимо окна — закрыть его, как крестиком.
    pub(super) fn chat_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.chat_spots())
    }

    pub(super) fn press_chat(&mut self) -> Option<Wish> {
        let at = self.cursor();
        let hit = self
            .chat_spots()
            .into_iter()
            .find(|(_, area)| area.holds(at));
        let Some((spot, _)) = hit else {
            if !self.chat_plan().frame.holds(at) {
                self.close_window();
            }
            return None;
        };
        self.chirp_at(-14., 1.1);
        let by_mouse = self.device == Device::Keys && !self.window.steered;
        let panel = self.chat_panel.as_mut()?;
        match spot {
            Spot::Close => self.close_window(),
            // С клавиатурой набирают на ней, остальным нужны клавиши на экране.
            Spot::Field if by_mouse => {}
            Spot::Field => panel.keys = panel.keys.or(Some(self.lang.is_latin())),
            Spot::Send => self.send_text(),
            Spot::Phrase(i) => {
                self.say_phrase(i);
                self.close_window();
            }
            Spot::Key(letter) => {
                // Предложение начинают с большой буквы.
                let text = panel.text.trim_end();
                let is_first = text.is_empty() || text.ends_with(['.', '!', '?']);
                self.type_chat(match letter.to_lowercase().next() {
                    Some(small) if !is_first => small,
                    _ => letter,
                });
            }
            Spot::Erase => self.type_chat('\u{8}'),
            Spot::Alphabet => panel.keys = panel.keys.map(|latin| !latin),
            Spot::Back => panel.keys = None,
            Spot::Mute(i) => {
                let message = self.party.as_ref()?.talks.history.get(i)?;
                let (uid, nick) = (message.uid, message.nick.clone());
                return Some(self.turn_ear(uid, &nick));
            }
            Spot::Listen(uid) => return Some(self.turn_ear(uid, "")),
            Spot::Report(i) => {
                let message = self.party.as_ref()?.talks.history.get(i)?;
                let accused = Accused {
                    uid: message.uid,
                    nick: message.nick.clone(),
                    text: message.text.clone(),
                };
                self.chat_panel.as_mut()?.accused = Some(accused);
            }
            Spot::Reason(reason) => return self.file_report(reason),
            Spot::Spare => panel.accused = None,
        }
        None
    }

    /// Причина выбрана: жалоба уходит серверу, автора больше не слушаем, окно закрывается.
    fn file_report(&mut self, reason: Reason) -> Option<Wish> {
        let accused = self.chat_panel.as_mut()?.accused.take()?;
        self.close_window();
        let report = Report {
            on: accused.uid,
            reason,
            words: accused.text,
        };
        if self.report(report)? == Verdict::TooMany {
            self.say("Жалоб слишком много. Подожди немного");
            return None;
        }
        self.say("Спасибо за помощь. Мы посмотрим");
        let is_heard = !self.unheard.contains_key(&accused.uid);
        is_heard.then(|| self.turn_ear(accused.uid, &accused.nick))
    }

    fn send_text(&mut self) {
        let text = std::mem::take(&mut self.chat_panel)
            .unwrap_or_default()
            .text;
        if !text.trim().is_empty() {
            self.say_text(&text);
        }
    }

    /// Знак с клавиатуры, настоящей или экранной. Enter отправляет.
    pub(crate) fn type_chat(&mut self, letter: char) {
        if self.why_silent(Mode::Text).is_some() {
            return;
        }
        let Some(panel) = &mut self.chat_panel else {
            return;
        };
        match letter {
            '\r' => self.send_text(),
            '\u{8}' => {
                panel.text.pop();
            }
            _ if letter.is_control() || panel.text.chars().count() >= LONGEST => {}
            _ => panel.text.push(letter),
        }
    }

    pub(super) fn steer_chat(&mut self, way: (i32, i32)) {
        let spots = self.chat_spots();
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at)).copied();
        let next = match now.filter(|_| self.window.steered) {
            Some((_, from)) => nearest(from, way, spots),
            None => spots
                .into_iter()
                .find(|(spot, _)| matches!(spot, Spot::Phrase(0) | Spot::Reason(Reason::Rude))),
        };
        if let Some((_, area)) = next {
            self.point_to(area);
        }
    }

    pub(super) fn draw_chat(&self, canvas: &mut Canvas, panel: &ChatPanel) {
        let plan = self.chat_plan();
        let (big, Area(x, y, wide, tall)) = (plan.big, plan.frame);
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let head = self.lang.text("Чат");
        canvas.label(plan.field.0, plan.close.1 + 2 * big, big + 1, head, TITLE);
        let hint = self.tell(match self.device {
            Device::Keys if self.why_silent(Mode::Text).is_none() => {
                "Enter - сказать, Esc - закрыть"
            }
            Device::Keys => "Esc - закрыть",
            _ => "",
        });
        let right = plan.close.0 - 8 - text::width(&hint, 1);
        canvas.label(right, plan.close.1 + 4, 1, &hint, DIM);
        if let Some(why) = self.why_silent(Mode::Text) {
            let Area(x, y, _, tall) = plan.field;
            let room = plan.send.0 + plan.send.2 - x;
            canvas.say((x, y + (tall - 7 * big) / 2), big, room, why, WARN);
        }
        for (spot, area) in self.chat_spots() {
            let is_hot = self.is_hot() && area.holds(self.cursor());
            match spot {
                Spot::Field => self.draw_field(canvas, panel, area),
                _ => self.draw_talk_key(canvas, spot, area, is_hot),
            }
            if is_hot && self.window.steered {
                canvas.steered(area);
            }
        }
        if panel.keys.is_none() {
            self.draw_recent(canvas);
            if let Some(accused) = &panel.accused {
                self.draw_question(canvas, accused);
            }
        }
    }

    /// Вопрос над причинами жалобы, на месте первого ряда фраз.
    fn draw_question(&self, canvas: &mut Canvas, accused: &Accused) {
        let plan = self.chat_plan();
        let Area(x, y, cell, tall) = plan.phrase;
        let wide = plan.step.0 * (COLUMNS as i32 - 1) + cell;
        // Имя вставляем в готовый перевод: само оно не ключ словаря.
        let ask = self.lang.text("Жалоба на игрока %s. Что случилось?");
        let ask = ask.replacen("%s", &accused.nick, 1);
        let mut rows = wrap(&ask, text::fit(wide / plan.big));
        rows.truncate(2);
        let line = 7 * plan.big + 2;
        let top = y + (tall - rows.len() as i32 * line + 2) / 2;
        for (i, row) in (0..).zip(&rows) {
            canvas.label(x, top + i * line, plan.big, row, WARN);
        }
    }

    /// Строка своего текста. Длинная показывает конец: его сейчас и пишут.
    fn draw_field(&self, canvas: &mut Canvas, panel: &ChatPanel, area: Area) {
        let big = self.chat_plan().big;
        let Area(x, y, wide, tall) = area;
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, CELL);
        let top = y + (tall - 7 * big) / 2;
        if panel.text.is_empty() {
            return canvas.say((x + 7, top), big, wide - 14, "Напиши друзьям…", DIM);
        }
        let room = text::fit((wide - 20) / big);
        let extra = panel.text.chars().count().saturating_sub(room);
        let shown: String = panel.text.chars().skip(extra).collect();
        canvas.label(x + 7, top, big, &format!("{shown}_"), TEXT);
    }

    fn draw_talk_key(&self, canvas: &mut Canvas, spot: Spot, area: Area, is_hot: bool) {
        let big = self.chat_plan().big;
        let Area(x, y, wide, tall) = area;
        crate::title::control(canvas, (x, y, wide, tall), is_hot);
        let said = |words: &'static str| self.lang.text(words).to_owned();
        let words = match spot {
            Spot::Close if self.phone => said("Закрыть"),
            Spot::Close => "×".into(),
            Spot::Send => said("Сказать"),
            Spot::Phrase(i) => said(PHRASES[i]),
            Spot::Mute(_) => said("не слушать"),
            Spot::Report(_) => said("жалоба"),
            Spot::Reason(reason) => said(reason.label()),
            Spot::Spare => said("Не жаловаться"),
            Spot::Listen(uid) => {
                let nick = &self.unheard[&uid];
                format!("{} ×", text::cut(nick, text::fit((wide - 8) / big) - 2))
            }
            Spot::Key(' ') => said("Пробел"),
            // Буквы и «АБВ» — сами клавиши, а не слова.
            Spot::Key(key) => key.to_string(),
            Spot::Erase => said("Стереть"),
            Spot::Alphabet => {
                let panel = self.chat_panel.as_ref();
                let is_latin = panel.and_then(|panel| panel.keys) == Some(true);
                if is_latin { "АБВ" } else { "ABC" }.into()
            }
            Spot::Back => said("Фразы"),
            Spot::Field => String::new(),
        };
        let ink = match spot {
            Spot::Mute(_) | Spot::Listen(_) | Spot::Report(_) | Spot::Spare => DIM,
            Spot::Send => GOOD,
            _ => TEXT,
        };
        // Длинной фразе под палец нужны две строки, а длинному переводу — буквы помельче.
        let (big, rows) = text::settle(&words, big, (wide - 6, tall));
        let line = 7 * big + 2;
        let top = y + (tall - rows.len() as i32 * line + 2) / 2;
        for (i, row) in (0..).zip(&rows) {
            let left = x + (wide - text::width(row, big)) / 2;
            canvas.label(left, top + i * line, big, row, ink);
        }
    }

    fn draw_recent(&self, canvas: &mut Canvas) {
        let Some(party) = &self.party else { return };
        let plan = self.chat_plan();
        let line = 7 * plan.big + 2;
        for (row, i) in self.recent().into_iter().enumerate() {
            let message = &party.talks.history[i];
            let Area(x, y, wide, tall) = plan.line(row);
            let room = wide - self.beside(message);
            let words = format!("{}: {}", message.nick, message.text);
            let mut rows = wrap(&words, text::fit(room / plan.big));
            rows.truncate((tall / line) as usize);
            let top = y + (tall - rows.len() as i32 * line + 2) / 2;
            let ink = if message.is_own { GOOD } else { TEXT };
            for (i, words) in (0..).zip(&rows) {
                canvas.label(x, top + i * line, plan.big, words, ink);
            }
        }
        if self.has_unheard() {
            let Area(x, y, _, tall) = plan.line(RECENT - 1);
            let top = y + (tall - 7 * plan.big) / 2;
            canvas.label(x, top, plan.big, self.lang.text(HEARD_NO_MORE), DIM);
        }
    }
}

const HEARD_NO_MORE: &str = "Не слушаешь:";
