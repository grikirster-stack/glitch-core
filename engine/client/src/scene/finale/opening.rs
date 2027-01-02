//! Картинки перед главой (docs/adr/0039-answer-me.md, пятьдесят седьмой проход): три рядом, под каждой одна строка. Их видит тот, кто
//! начинает главу впервые или открыл её со страницы «Главы». Мир под ними стоит, и время главы ещё не идёт. Сами картинки рисует ядро: [`comic`].
//!
//! Такие же три видит тот, кто открыл свой самый первый мир: там ни глав, ни рассказчика, а история начнётся только вечером
//! (пятьдесят девятый проход). А кто вернулся назавтра, видит рядом и свои снимки: [`lately`](super::lately). Так же, на весь экран,
//! открываются и картинки писем со страницы журнала (шестьдесят пятый проход).
#[cfg(test)]
mod tests;

use super::{center, holds, lately::Lately, About, Finale, Scene, STAGE};
use crate::{
    leaflet::{LEAF, RIM},
    render::Canvas,
    scene::bag::journal::pictures::{Pieces, EMPTY as BLANK, MARK},
    text,
    title::{panel, shade, BORDER, LIGHT, MINT, TEXT},
    Action,
};
use mur_glitch_core::{
    campaign::comic::{self, Comic, FRAMES, SIZE, STILL},
    canvas,
    lore::letter_title,
    sound::Cue,
};

/// Когда появляется первая картинка, через сколько секунд следующая и за сколько каждая проявляется.
const FIRST: f64 = 0.15;
const NEXT: f64 = 1.3;
const GROWS: f64 = 0.3;
/// Второе касание вдогонку за «Играть» картинок не закроет.
pub(super) const GUARD: f64 = 0.5;
/// Поля бумаги вокруг картинки, верх всех картинок и на сколько следующая правее.
pub(super) const EDGE: i32 = 3;
const PANEL: (i32, i32) = (SIZE.0 + 2 * EDGE, SIZE.1 + 2 * EDGE);
const TOP: i32 = 60;
const PITCH: i32 = 210;
/// Место под строку: между картинкой и кнопкой.
const WORDS: i32 = TOP + PANEL.1 + 8;
const ROOM: (i32, i32) = (PANEL.0, 108);
/// Динамик в углу, под палец и под мышь, и во сколько раз крупнее его рисунок. Имя главы его не задевает.
const VOICE: [([i32; 4], i32); 2] = [([590, 8, 42, 38], 3), ([604, 10, 26, 24], 2)];
const HEAD: i32 = STAGE.size.0 - 2 * 56;
/// Рамка, которая ещё ждёт свою картинку.
const EMPTY: u32 = 0x3a3f52;
/// Вместо строки под кусочком письма, которого ещё не нашли.
const UNKNOWN: &str = "???";

pub(super) struct Opening {
    strip: Strip,
    start: Start,
}

/// Что на картинках.
enum Strip {
    Drawn(Comic),
    /// Письмо этого края и какие его кусочки уже нашли.
    Letter(u8, Pieces),
    /// Снимки из альбома и то, что дальше.
    Lately(Lately),
}

impl Strip {
    fn frames(&self) -> usize {
        match self {
            Self::Drawn(_) | Self::Letter(..) => FRAMES,
            Self::Lately(lately) => lately.frames(),
        }
    }

    /// Левый край первой картинки: все вместе они стоят посередине.
    fn left(&self) -> i32 {
        (STAGE.size.0 - PITCH * self.frames() as i32 + PITCH - PANEL.0) / 2
    }
}

/// С чего игра начнётся, когда картинки закроют.
enum Start {
    /// Первые слова главы.
    Flight(Vec<String>),
    World(Hello),
    /// Игра и так идёт: картинки рассказали, что узнали из писем или что было в прошлый раз.
    Game,
    /// Снова журнал, на письме этого края.
    Journal(u8),
    /// Из письма — туда, откуда в него вошли.
    Home,
}

/// С чего начинается новый мир.
pub(crate) struct Hello {
    /// Что известно о нём самом.
    pub about: Vec<String>,
    /// Первый ли он у игрока, назвать ли клавиши и показать ли двор целиком.
    pub is_first: bool,
    pub teaches: bool,
    pub shows_yard: bool,
}

/// На какой секунде появляется картинка.
fn starts(frame: usize) -> f64 {
    FIRST + NEXT * frame as f64
}

impl Opening {
    fn drawn(comic: Comic, start: Start) -> Self {
        Self {
            strip: Strip::Drawn(comic),
            start,
        }
    }

    /// С какой секунды видны все картинки.
    fn whole_at(&self) -> f64 {
        starts(self.strip.frames() - 1) + GROWS
    }

    /// Что прозвучало между этими секундами.
    pub fn heard(&self, before: f64, now: f64) -> Vec<Cue> {
        let frames = (0..self.strip.frames()).flat_map(|frame| {
            let notes = match self.strip {
                Strip::Drawn(comic) => comic::notes(comic, frame),
                Strip::Letter(land, pieces) if pieces[frame] => {
                    comic::notes(Comic::Letter { land, home: 0 }, frame)
                }
                Strip::Letter(..) | Strip::Lately(_) => comic::page(frame),
            };
            let notes = notes.iter();
            notes.map(move |&(at, sound, volume, pitch)| (starts(frame) + at, sound, volume, pitch))
        });
        let due = frames.filter(|&(at, ..)| (before..now).contains(&at));
        let cues = due.map(|(_, sound, volume, pitch)| Cue {
            sound,
            at: None,
            volume,
            pitch: pitch.into(),
        });
        cues.collect()
    }
}

impl Scene {
    /// Глава начинается впервые: сперва — что случилось. `said` — её первые слова.
    pub(crate) fn open_chapter(&mut self, said: Vec<String>) {
        let chapter = self.world.mission.as_ref().map(|mission| mission.chapter);
        let home = self.world.home;
        let comic = chapter.map(|chapter| match chapter.letter() {
            Some(land) => Comic::Letter {
                land: land as u8 - 1,
                home,
            },
            None => Comic::Flight(chapter),
        });
        match comic.filter(|_| self.party.is_none()) {
            Some(comic) => self.show_strip(Opening::drawn(comic, Start::Flight(said))),
            None => self.begin_story(said),
        }
    }

    /// Самый первый мир игрока: сперва — что тут происходит. Где истории нет, картинок тоже нет.
    pub(crate) fn open_world(&mut self, hello: Hello) {
        if self.world.story_page().is_empty() {
            return self.begin_world(hello);
        }
        self.show_strip(Opening::drawn(Comic::Knock, Start::World(hello)));
    }

    /// Письмо сказало, кто стучит: то же — картинками.
    pub(super) fn open_answer(&mut self) {
        self.show_strip(Opening::drawn(Comic::Answer, Start::Game));
    }

    /// Прожиты все семь писем: кто их писал, что нашли и где ждут. А потом — домой.
    pub(super) fn show_seven(&mut self) {
        let home = self.world.home;
        self.show_strip(Opening::drawn(Comic::Seven { home }, Start::Home));
    }

    /// Картинки письма со страницы журнала: на весь экран.
    pub(in crate::scene) fn show_letter(&mut self, land: u8) {
        self.show_strip(Opening {
            strip: Strip::Letter(land, self.letter_pieces(land)),
            start: Start::Journal(land),
        });
    }

    /// Вернулся назавтра: сперва — на чём остановились.
    pub(super) fn show_lately(&mut self, lately: Lately) {
        self.show_strip(Opening {
            strip: Strip::Lately(lately),
            start: Start::Game,
        });
    }

    fn show_strip(&mut self, opening: Opening) {
        self.conclude(About::Opening(opening));
    }

    pub(crate) fn begin_world(&mut self, hello: Hello) {
        if hello.teaches {
            self.teach_keys();
        }
        self.introduce(hello.about, hello.is_first);
        if hello.shows_yard {
            self.show_yard();
        }
    }

    fn opening(&self) -> Option<(&Opening, f64)> {
        match self.story.finale.as_ref()? {
            Finale {
                about: About::Opening(opening),
                shown,
            } => Some((opening, *shown)),
            _ => None,
        }
    }

    pub(crate) fn has_opening(&self) -> bool {
        self.opening().is_some()
    }

    /// Динамик в углу картинок, если палец или мышь на нём.
    pub(super) fn voice_at(&self, at: (i32, i32)) -> Option<[i32; 4]> {
        let (area, _) = VOICE[usize::from(!self.phone)];
        (self.has_opening() && holds(area, at)).then_some(area)
    }

    fn draw_corner_voice(&self, canvas: &mut Canvas) {
        let (area, big) = VOICE[usize::from(!self.phone)];
        let [x, y, wide, tall] = area;
        let is_hot = !self.by_touch() && holds(area, self.finale_cursor());
        let edge = if is_hot { MINT } else { BORDER };
        panel(canvas, (x, y, wide, tall), edge, shade(is_hot, false));
        self.draw_voice_sign(canvas, (area, big), [MINT, LIGHT]);
    }

    /// Клавиша, пока смотрят картинки: пробел, E и Esc начинают главу, как и кнопка. Остальные ждут мира.
    pub(in crate::scene) fn choose_opening(&mut self, action: Action) {
        if matches!(
            action,
            Action::Jump | Action::Use | Action::Close | Action::Bag
        ) {
            self.press_opening(true);
            self.muted = true;
        }
    }

    /// Коснулись экрана. `is_button` — кнопки: она начинает главу сразу, а мимо неё сперва видно все картинки.
    pub(super) fn press_opening(&mut self, is_button: bool) {
        let Some((opening, shown)) = self.opening() else {
            return;
        };
        let whole = opening.whole_at();
        if shown < GUARD {
            return;
        } else if is_button || shown >= whole {
            return self.close_opening();
        }
        if let Some(finale) = &mut self.story.finale {
            finale.shown = whole;
        }
    }

    /// Картинки закрыли — глава пошла.
    pub(in crate::scene) fn close_opening(&mut self) {
        if !self.has_opening() {
            return;
        }
        if let Some(Finale {
            about: About::Opening(Opening { strip, start }),
            ..
        }) = self.story.finale.take()
        {
            self.chirp(1.2);
            if let Strip::Lately(lately) = strip {
                self.seen.lately = lately.last;
            }
            match start {
                Start::Flight(said) => self.begin_story(said),
                Start::World(hello) => self.begin_world(hello),
                Start::Journal(land) => self.open_letter(land),
                Start::Home => self.story.goes_home = true,
                Start::Game => {}
            }
        }
    }

    /// Что написано на кнопке под картинками.
    pub(super) fn begin_label(&self) -> &'static str {
        match self.opening().map(|(opening, _)| &opening.strip) {
            Some(Strip::Drawn(Comic::Knock) | Strip::Lately(_)) => "Играть",
            Some(Strip::Drawn(Comic::Answer | Comic::Seven { .. })) => "Дальше",
            Some(Strip::Letter(..)) => "Назад",
            Some(Strip::Drawn(Comic::Letter { .. })) => "Войти в письмо",
            _ => "Начать главу",
        }
    }

    /// Имя главы или истории и строки под картинками, на языке игрока.
    fn opening_words(&self, strip: &Strip) -> (String, Vec<String>) {
        let comic = match strip {
            Strip::Drawn(comic) => *comic,
            &Strip::Letter(land, pieces) => {
                let words = comic::words(Comic::Letter { land, home: 0 });
                let words = words.into_iter().zip(pieces).map(|(words, is_found)| {
                    let words = if is_found { words } else { UNKNOWN };
                    self.lang.text(words).to_owned()
                });
                return (
                    self.lang.text(letter_title(land)).to_owned(),
                    words.collect(),
                );
            }
            Strip::Lately(lately) => {
                let head = self.lang.text("В прошлый раз").to_owned();
                return (head, lately.words().map(|words| self.tell(words)).collect());
            }
        };
        let head = match comic {
            Comic::Flight(chapter) => {
                let head = chapter.head();
                self.translated(&head).unwrap_or(head)
            }
            Comic::Knock => self.lang.text("Кто стучит?").to_owned(),
            Comic::Answer => self.lang.text("Вот кто стучит!").to_owned(),
            Comic::Letter { land, .. } => self.lang.text(letter_title(land)).to_owned(),
            Comic::Seven { .. } => self.lang.text("Все семь писем").to_owned(),
        };
        let words = comic::words(comic).into_iter();
        (
            head,
            words
                .map(|words| self.lang.text(words).to_owned())
                .collect(),
        )
    }

    /// Всё это для чтения вслух.
    pub(super) fn opening_told(&self) -> Option<Vec<String>> {
        let (opening, _) = self.opening()?;
        let (head, words) = self.opening_words(&opening.strip);
        Some([head].into_iter().chain(words).collect())
    }

    pub(super) fn draw_opening(&self, canvas: &mut Canvas, opening: &Opening, shown: f64) {
        let (head, words) = self.opening_words(&opening.strip);
        self.draw_corner_voice(canvas);
        let (size, head) = text::squeeze(&head, 3, HEAD);
        let middle = STAGE.size.0 / 2;
        center(canvas, middle, 30 - 7 * size / 2, size, &head, MINT);
        let sewn = self.own_sewn();
        let you = (self.look, Some(sewn.embroidery()));
        let left = opening.strip.left();
        for (frame, words) in words.iter().enumerate() {
            let at = (left + PITCH * frame as i32, TOP);
            let age = shown - starts(frame);
            canvas.border(at.0, at.1, PANEL.0, PANEL.1, EMPTY);
            if age <= 0. {
                continue;
            }
            let share = ((age / GROWS).min(1.) * 256.) as i32;
            let high = WORDS + ROOM.1 - TOP;
            canvas.faded(at, (PANEL.0, high), share, |canvas| {
                let (wide, tall) = PANEL;
                canvas.rect(0, 0, wide, tall, LEAF);
                canvas.border(0, 0, wide, tall, RIM);
                let time = if self.less_glitch { STILL } else { age };
                let drawn = |canvas: &mut Canvas, comic: Comic| {
                    let mut sketch = canvas::Canvas::default();
                    comic::draw(&mut sketch, comic, frame, you, time);
                    canvas.part((EDGE, EDGE), SIZE).sketch(&sketch.list);
                };
                match &opening.strip {
                    Strip::Drawn(comic) => drawn(canvas, *comic),
                    &Strip::Letter(land, pieces) if pieces[frame] => {
                        let home = self.world.home;
                        drawn(canvas, Comic::Letter { land, home });
                    }
                    Strip::Letter(..) => {
                        canvas.rect(EDGE, EDGE, SIZE.0, SIZE.1, BLANK);
                        center(canvas, PANEL.0 / 2, PANEL.1 / 2 - 14, 4, "?", MARK);
                    }
                    Strip::Lately(lately) => lately.draw(self, canvas, frame, time),
                }
                let (size, rows) = text::settle(words, 2, ROOM);
                canvas.rows((0, WORDS - TOP), size, &rows, TEXT);
            });
        }
    }
}
