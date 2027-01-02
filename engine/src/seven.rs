//! Партитура Первой семёрки у Радужного ядра (scripts/entities/roll_call_fx.gd).
//! Семь мест по гамме: нет письма — слышна пауза. Восьмой сначала только повторяет позывной.

mod art;
mod portrait;
use crate::{knock::CALL, lore::letter_author, math::Vec2, state::State, terrain::Biome};
use alloc::{string::String, vec::Vec};

pub(crate) use art::notes;
pub(crate) use portrait::head;
pub use portrait::{Act, Friend, CALLED};

/// Высота нижнего «до» у колокольчика.
pub const BELL_DO: f64 = 0.66742;
/// Край автора на каждом месте круга, по гамме, а не по порядку полётов.
pub const LANDS: [Biome; 7] = [
    Biome::Hell,
    Biome::Mushroom,
    Biome::Bones,
    Biome::City,
    Biome::Mountains,
    Biome::Forest,
    Biome::Snow,
];

/// Место в гамме у того, кто написал письмо из этого края.
pub(crate) fn seat_at(land: u8) -> usize {
    let home = Biome::ALL[usize::from(land) + 1];
    LANDS.iter().position(|&seat| seat == home).unwrap_or(0)
}

/// И у котика с этой [ролью](crate::lore::ROLES).
fn seat_of(role: usize) -> usize {
    let mut lands = 0..LANDS.len() as u8;
    lands
        .find(|&land| letter_author(land) == role)
        .map_or(0, seat_at)
}

pub const ALL: u8 = 0x7f;
pub const SANG: u8 = 0x80;
pub(crate) const SING_BEAT: f64 = 0.62;
pub(crate) const JOIN_BEAT: f64 = 0.42;
const HUSH: f64 = 2.6;
pub(crate) const RISE: f64 = 1.3;

#[derive(Clone, Copy, Debug, PartialEq, Eq, State)]
pub enum Beat {
    Call(bool),
    Seat(u8),
    Twin(u8),
    Echo(bool),
    Say,
    Hush,
    Sing(u8),
    Join(u8),
    Ask,
    Eighth,
    Leave,
}

/// Время от отправки сигнала и то, что в этот момент происходит.
pub type Strike = (f64, Beat);

/// Голоса, двойник и слоги песни запоминаются в момент сигнала. Новое письмо посреди круга не меняет музыку.
pub fn score(bits: u8, notes: usize, twin: Option<u8>) -> Vec<Strike> {
    use Beat::*;
    let mut out = Vec::with_capacity(32);
    for hit in CALL {
        out.push((0.8 + hit.at, Call(hit.is_long)));
    }
    let mut t = out.last().unwrap().0 + 1.5;
    for seat in 0..7 {
        out.push((t, Seat(seat)));
        let here = bits >> seat & 1 == 1;
        if here && Some(seat) == twin {
            out.push((t + 0.95, Twin(seat)));
            t += 0.9;
        }
        t += if here { 1.15 } else { 0.5 };
    }
    t += 0.9;
    if notes == 0 {
        for hit in CALL {
            out.push((t + hit.at, Echo(hit.is_long)));
        }
        t = out.last().unwrap().0 + 1.3;
        out.extend([(t, Say), (t + 3.0, Leave)]);
    } else {
        out.push((t, Hush));
        t += HUSH;
        for i in 0..notes as u8 {
            out.push((t, Sing(i)));
            t += SING_BEAT;
        }
        t += SING_BEAT;
        for i in 0..notes as u8 {
            out.push((t, Join(i)));
            t += JOIN_BEAT;
        }
        t += JOIN_BEAT;
        out.extend([
            (t, Say),
            (t + 2.2, Ask),
            (t + 4.2, Eighth),
            (t + 10.2, Leave),
        ]);
    }
    out
}

/// Живой круг. Едет в снимке общих ходов; в обычном файле мира остаются только услышанные голоса.
#[derive(Debug, State)]
pub struct Concert {
    pub at: Vec2,
    pub voices: u8,
    pub tune: Vec<u8>,
    /// Голос двойника, если имя у него уже есть. Ноль — он только повторяет чужое.
    pub(crate) twin: u8,
    pub(crate) invite: bool,
    pub(crate) time: f64,
    score: Vec<Strike>,
    struck: usize,
    seats: [f64; 7],
    leave: f64,
    pub(crate) bubble: String,
    pub(crate) said: f64,
    pub(crate) until: f64,
    pub(crate) speaker: Option<u8>,
}

impl Concert {
    pub(crate) fn new(at: Vec2, voices: u8, tune: Vec<u8>, twin: Option<u8>, invite: bool) -> Self {
        let score = score(voices, tune.len(), twin);
        let mut seats = [0.0; 7];
        for &(when, beat) in &score {
            if let Beat::Seat(k) = beat {
                seats[usize::from(k)] = when;
            }
        }
        let leave = score.last().unwrap().0;
        Self {
            at,
            voices,
            tune,
            twin: 0,
            invite,
            time: 0.0,
            score,
            struck: 0,
            seats,
            leave,
            bubble: String::new(),
            said: 0.0,
            until: -1.0,
            speaker: None,
        }
    }

    pub(crate) fn next_beat(&mut self) -> Option<Beat> {
        let &(at, beat) = self.score.get(self.struck)?;
        if at > self.time {
            return None;
        }
        self.struck += 1;
        Some(beat)
    }

    /// Спросили ли уже: «А кто восьмой?»
    pub(crate) fn has_asked(&self) -> bool {
        let mut struck = self.score[..self.struck].iter();
        struck.any(|&(_, beat)| beat == Beat::Ask)
    }

    pub(crate) fn finished(&self) -> bool {
        self.time >= self.leave + RISE + 0.7
    }

    /// Насколько ещё видны те, кто пришёл послушать: огоньки улетают — и тени тают вместе с ними.
    pub(crate) fn fades(&self) -> f64 {
        1.0 - ((self.time - self.leave) / RISE).clamp(0.0, 1.0)
    }

    pub(crate) fn say(&mut self, words: String, duration: f64, speaker: Option<u8>) {
        self.bubble = words;
        self.said = self.time;
        self.until = (self.time + duration).min(self.leave);
        self.speaker = speaker;
    }

    /// Позывному одного голоса отводится широкое облачко; вопрос всех семерых читается в узком.
    pub fn is_solo_voice(&self) -> bool {
        self.speaker.is_some()
    }

    /// Надпись, низ облачка в мире, доля появления и видимость.
    pub fn speech(&self) -> Option<(&str, Vec2, f64, f64)> {
        if self.time >= self.until {
            return None;
        }
        let low = if self.speaker.is_some() { 8.0 } else { 25.0 };
        Some((
            &self.bubble,
            self.at.offset(0.0, -64.0 + low),
            self.time - self.said,
            self.until - self.time,
        ))
    }
}
