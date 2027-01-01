//! Картинки перед главой (docs/adr/0039-answer-me.md, пятьдесят седьмой проход): три рядом, под каждой одна строка. Их видит тот, кто
//! начинает главу впервые. Мир под ними стоит, и время главы ещё не идёт. Сами картинки рисует ядро: [`comic`].
#[cfg(test)]
mod tests;

use super::{center, About, Finale, Scene, STAGE};
use crate::{
    leaflet::{LEAF, RIM},
    render::Canvas,
    text,
    title::{MINT, TEXT},
    Action,
};
use mur_glitch_core::{
    campaign::{
        comic::{self, FRAMES, SIZE, STILL},
        Chapter,
    },
    canvas,
    sound::Cue,
};

/// Когда появляется первая картинка, через сколько секунд следующая и за сколько каждая проявляется.
const FIRST: f64 = 0.15;
const NEXT: f64 = 1.3;
const GROWS: f64 = 0.3;
/// Второе касание вдогонку за «Играть» картинок не закроет.
pub(super) const GUARD: f64 = 0.5;
/// Поля бумаги вокруг картинки и где стоит первая: остальные правее на столько же.
const EDGE: i32 = 3;
const PANEL: (i32, i32) = (SIZE.0 + 2 * EDGE, SIZE.1 + 2 * EDGE);
const PLACE: (i32, i32) = (10, 60);
const PITCH: i32 = 210;
/// Место под строку: между картинкой и кнопкой.
const WORDS: i32 = PLACE.1 + PANEL.1 + 8;
const ROOM: (i32, i32) = (PANEL.0, 108);
/// Рамка, которая ещё ждёт свою картинку.
const EMPTY: u32 = 0x3a3f52;

pub(super) struct Opening {
    chapter: Chapter,
    /// Первые слова главы: лента скажет их, когда картинки закроют.
    said: Vec<String>,
}

/// На какой секунде появляется картинка.
fn starts(frame: usize) -> f64 {
    FIRST + NEXT * frame as f64
}

/// Все ли картинки уже видны.
fn is_whole(shown: f64) -> bool {
    shown >= starts(FRAMES - 1) + GROWS
}

impl Opening {
    /// Что прозвучало между этими секундами.
    pub fn heard(&self, before: f64, now: f64) -> Vec<Cue> {
        let frames = (0..FRAMES).flat_map(|frame| {
            let notes = comic::notes(self.chapter, frame).iter();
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
        match chapter.filter(|_| self.party.is_none()) {
            Some(chapter) => self.conclude(About::Opening(Opening { chapter, said })),
            None => self.begin_story(said),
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
        let Some(finale) = &mut self.story.finale else {
            return;
        };
        match finale.shown {
            shown if shown < GUARD => {}
            shown if !is_button && !is_whole(shown) => finale.shown = starts(FRAMES - 1) + GROWS,
            _ => self.close_opening(),
        }
    }

    /// Картинки закрыли — глава пошла.
    pub(in crate::scene) fn close_opening(&mut self) {
        if !self.has_opening() {
            return;
        }
        if let Some(Finale {
            about: About::Opening(Opening { said, .. }),
            ..
        }) = self.story.finale.take()
        {
            self.chirp(1.2);
            self.begin_story(said);
        }
    }

    /// Имя главы и строки под картинками, на языке игрока.
    fn opening_words(&self, chapter: Chapter) -> (String, [String; FRAMES]) {
        let head = format!("Глава {}. {}", chapter.number(), chapter.book().title);
        let head = self.translated(&head).unwrap_or(head);
        let words = comic::words(chapter).map(|words| self.lang.text(words).to_owned());
        (head, words)
    }

    /// Всё это для чтения вслух.
    pub(super) fn opening_told(&self) -> Option<Vec<String>> {
        let (opening, _) = self.opening()?;
        let (head, words) = self.opening_words(opening.chapter);
        Some([head].into_iter().chain(words).collect())
    }

    pub(super) fn draw_opening(&self, canvas: &mut Canvas, opening: &Opening, shown: f64) {
        let (head, words) = self.opening_words(opening.chapter);
        let (size, head) = text::squeeze(&head, 3, STAGE.size.0 - 20);
        let middle = STAGE.size.0 / 2;
        center(canvas, middle, 30 - 7 * size / 2, size, &head, MINT);
        let sewn = self.own_sewn();
        let you = (self.look, Some(sewn.embroidery()));
        for (frame, words) in words.iter().enumerate() {
            let at = (PLACE.0 + PITCH * frame as i32, PLACE.1);
            let age = shown - starts(frame);
            canvas.border(at.0, at.1, PANEL.0, PANEL.1, EMPTY);
            if age <= 0. {
                continue;
            }
            let share = ((age / GROWS).min(1.) * 256.) as i32;
            let high = WORDS + ROOM.1 - PLACE.1;
            canvas.faded(at, (PANEL.0, high), share, |canvas| {
                let (wide, tall) = PANEL;
                canvas.rect(0, 0, wide, tall, LEAF);
                canvas.border(0, 0, wide, tall, RIM);
                let time = if self.less_glitch { STILL } else { age };
                let mut sketch = canvas::Canvas::default();
                comic::draw(&mut sketch, opening.chapter, frame, you, time);
                canvas.part((EDGE, EDGE), SIZE).sketch(&sketch.list);
                let (size, rows) = text::settle(words, 2, ROOM);
                canvas.rows((0, WORDS - PLACE.1), size, &rows, TEXT);
            });
        }
    }
}
