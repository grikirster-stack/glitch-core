//! Разговор в ночной линзе (scripts/ui/answer_back.gd). Состояние принадлежит открытому окну, а не файлу мира.
use crate::{
    echo::song::{pitch, step_of, Shape, Song, SCALE},
    seven::{ALL, BELL_DO},
    sound::{Cue, Sound},
};
use alloc::vec::Vec;

pub const BEAT: f64 = 0.43;
pub const RESEND: &str = "Письмо сложено. Пошли ещё один сигнал из ядра!";

/// Что прочитано и кого слышали на последней перекличке. Разговор не пишет ни в одно из этих полей.
pub struct Voices<'a> {
    pub letters: u8,
    pub heard: u8,
    pub together: bool,
    pub one_planet: bool,
    pub song: &'a Song,
}

/// Есть ли сейчас кнопка ответа. У старого мира все письма могут быть прочитаны после первого сигнала.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gate {
    Closed,
    SendAgain,
    Open,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Line {
    #[default]
    Welcome,
    SendAgain,
    Letter,
    Lap,
    Unnamed,
    YourTurn,
    Place(Shape),
    CallAgain,
    Wave,
}

/// Последовательность слогов, которую начал автор. Результат каждого нажатия/такта — не больше одного звука.
#[derive(Default, Debug)]
pub struct Conversation {
    pub selected: Option<usize>,
    pub cursor: Option<usize>,
    pub expected: Option<usize>,
    pub completed: u8,
    pub shape: Option<Shape>,
    pub line: Line,
    pub waving: bool,
    pub sounding: Option<usize>,
    pub pulse: f64,
    heard_at_start: bool,
    notes: Vec<u8>,
    sung: usize,
    echo: usize,
    repeats: usize,
    wave_due: bool,
    next: f64,
}

impl Conversation {
    /// Чей позывной в заголовке. У ещё не услышанного автора он не раскрывается.
    pub fn speaker(&self) -> Option<usize> {
        self.selected.filter(|_| self.heard_at_start)
    }
    pub fn phrase(&self) -> &[u8] {
        &self.notes[..self.sung]
    }

    pub fn focus_first(&mut self, heard: u8) {
        if let Some(first) = (0..7).find(|seat| heard >> seat & 1 != 0) {
            self.cursor = Some(first);
        }
    }

    pub fn move_cursor(&mut self, step: i32, heard: u8) {
        if let Some(seat) = self.cursor.or(self.selected) {
            self.cursor = Some((seat as i32 + step.signum()).rem_euclid(7) as usize);
        } else {
            self.focus_first(heard);
        }
    }

    pub fn confirm(&mut self, voices: &Voices<'_>) -> Option<Cue> {
        if self.cursor.is_none() {
            self.focus_first(voices.heard);
        }
        let seat = self.cursor?;
        let sound = self.press(seat, voices);
        self.cursor = Some(seat);
        sound
    }

    /// Не тот слог начинает разговор с другим автором. Нужный слог может спеть и молчащая звезда.
    pub fn press(&mut self, seat: usize, voices: &Voices<'_>) -> Option<Cue> {
        let &mask = SCALE.get(seat)?;
        self.cursor = None;
        self.repeats = 0;
        self.waving = false;
        if self.expected != Some(seat) {
            self.selected = Some(seat);
            self.sung = 0;
            self.expected = None;
            self.shape = None;
            self.notes.clear();
            self.heard_at_start = voices.heard >> seat & 1 != 0;
            if !self.heard_at_start {
                self.line = if voices.letters >> seat & 1 != 0 {
                    Line::SendAgain
                } else if voices.one_planet {
                    Line::Lap
                } else {
                    Line::Letter
                };
                return None;
            }
            self.shape = voices.song.shape_of(mask);
            self.notes = voices.song.tune(mask);
        }
        let cue = self.chime(seat, false);
        if self.notes.is_empty() {
            self.line = Line::Unnamed;
            return Some(cue);
        }
        self.sung += 1;
        self.expected = self.notes.get(self.sung).and_then(|&color| step_of(color));
        if self.expected.is_some() {
            self.line = Line::YourTurn;
        } else {
            let before = self.completed;
            self.completed |= 1 << self.selected.expect("имя начато");
            self.line = Line::Place(self.shape.expect("у напева есть место"));
            if before != ALL && self.completed == ALL {
                if voices.together {
                    self.wave_due = true;
                } else {
                    self.line = Line::CallAgain;
                }
            }
            self.echo = 0;
            self.repeats = self.notes.len() + usize::from(self.wave_due);
            self.next = BEAT * 1.5;
        }
        Some(cue)
    }

    fn chime(&mut self, seat: usize, reply: bool) -> Cue {
        self.pulse = 1.;
        self.sounding = Some(seat);
        let (sound, volume, factor) = if reply {
            (Sound::CatMeow, -6., 1.)
        } else {
            (Sound::KnockDing, -5., BELL_DO)
        };
        Cue {
            sound,
            volume,
            at: None,
            pitch: (factor * pitch(SCALE[seat])).into(),
        }
    }

    pub fn tick(&mut self, dt: f64) -> Option<Cue> {
        self.pulse = (self.pulse - 2.5 * dt).max(0.);
        if self.repeats == 0 {
            return None;
        }
        self.next -= dt;
        if self.next > 0. {
            return None;
        }
        self.next = BEAT;
        self.repeats -= 1;
        if self.echo == self.notes.len() {
            self.wave_due = false;
            self.waving = true;
            self.line = Line::Wave;
            Some(Cue {
                sound: Sound::KnockPurr,
                volume: -6.,
                pitch: 1.0.into(),
                at: None,
            })
        } else {
            let seat = step_of(self.notes[self.echo])?;
            self.echo += 1;
            Some(self.chime(seat, true))
        }
    }
}
