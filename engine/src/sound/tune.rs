//! Музыка имён (docs/adr/0039-answer-me.md, сороковой проход). Записей тут нет: мелодию складывают имена, которые дал
//! игрок, ведь у каждого слога своя нота. На имя — такт, а каждое новое прибавляет ещё и тихий слой: сперва одни
//! колокольчики, потом подклад, бас, арфа, второй голос и эхо. Семь имён — целая песня. Ни одного — тишина.
//!
//! Здесь ноты: что звучит и когда. Аккорды под любые имена подбирает [`harmony`], играет всё это [`band`], а когда песне
//! начаться и когда смолкнуть, решает экран.

pub mod band;
pub mod harmony;

use crate::{
    echo::song::{step_of, title, SCALE, SEMITONES},
    knock::name_notes,
    math::{pow, sin},
    rng::Rng,
};
use alloc::{string::String, vec, vec::Vec};
use core::f64::consts::PI;

/// Восьмых в такте на три четверти и тактов в самом длинном круге.
const BAR: u8 = 6;
const LONGEST: usize = 12;
/// С какого по счёту имени вступает каждый слой. Седьмое приносит целую песню: третий круг и колокольчики под потолком.
const PAD: usize = 2;
const BASS: usize = 3;
const HARP: usize = 4;
const SECOND: usize = 5;
const ECHO: usize = 6;
pub const WHOLE: usize = 7;
/// «До», с которого поют имена, и «до» баса, по клавишам рояля.
const SONG: f64 = 72.0;
const LOW: f64 = 48.0;
/// Мурлыкают на «соль»: она своя почти любому аккорду.
const PURR: f64 = 43.0;
/// Как бежит арфа по своим четырём струнам. В каждой следующей песне — по-другому.
const WALKS: [[usize; 5]; 3] = [[0, 1, 2, 1, 0], [1, 2, 3, 2, 1], [0, 2, 1, 3, 2]];
/// Играет не машинка: ноты вступают чуть раньше или позже, чуть тише или громче.
const SWAY: f64 = 0.008;
const TOUCH: f64 = 0.07;

/// Чем играют ноту.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Voice {
    /// Колокольчик: им поют имена.
    Bell,
    /// Долгий тихий аккорд.
    Pad,
    Bass,
    Harp,
    /// Мурлыканье: Мурра слышит песню во сне.
    Purr,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Note {
    /// С какой секунды песни она звучит и сколько секунд её держат.
    pub at: f64,
    pub long: f64,
    pub voice: Voice,
    /// Колебаний в секунду.
    pub pitch: f64,
    pub power: f32,
    /// Откуда её слышно: −1 — слева, 1 — справа.
    pub side: f32,
}

/// Имя на такт: ступени его слогов и сколько восьмых тянется каждый.
#[derive(Clone, Debug, PartialEq)]
pub struct Name(Vec<(usize, u8)>);

impl Name {
    /// Имя места: «ЛУ-у-лу» или «на-ми-на». `None` — такого имени не бывает.
    pub fn sung(notes: &[u8]) -> Option<Self> {
        let longs: &[u8] = match notes.len() {
            2 => &[4, 2],
            3 => &[2, 2, 2],
            _ => return None,
        };
        Self::with(notes, longs)
    }

    /// Имя, которое дали не слогами: «Мурград», «Пончик», ник котика. На такт — два слога или три, поэтому длинное занимает
    /// несколько тактов, а единственный слог тянут дважды.
    pub fn called(name: &str) -> Vec<Self> {
        let mut notes = name_notes(name);
        if let &[only] = &notes[..] {
            notes.push(only);
        }
        let (mut left, mut bars) = (&notes[..], Vec::new());
        while !left.is_empty() {
            let count = if matches!(left.len(), 2 | 4) { 2 } else { 3 };
            let (bar, rest) = left.split_at(count);
            bars.extend(Self::sung(bar));
            left = rest;
        }
        bars
    }

    /// Имя звезды: тянется так же, как она стучала.
    pub fn knocked(notes: [u8; 3], rhythm: [bool; 3]) -> Option<Self> {
        let longs = match rhythm {
            [false, false, false] => [1, 1, 4],
            [false, false, true] => [1, 2, 3],
            [false, true, false] => [1, 3, 2],
            [false, true, true] => [2, 3, 1],
            [true, false, false] => [4, 1, 1],
            [true, false, true] => [3, 1, 2],
            [true, true, false] => [3, 2, 1],
            [true, true, true] => [2, 2, 2],
        };
        Self::with(&notes, &longs)
    }

    /// Ступени слогов и сколько восьмых тянется каждый.
    pub fn steps(&self) -> &[(usize, u8)] {
        &self.0
    }

    /// Сами слоги: «На», «лу».
    pub fn syllables(&self) -> Vec<String> {
        let sung = self.voices().into_iter().enumerate();
        sung.map(|(i, voice)| match i {
            0 => title(&[voice]),
            _ => title(&[voice]).to_lowercase(),
        })
        .collect()
    }

    /// Голоса его слогов — цвета лепестков.
    pub fn voices(&self) -> Vec<u8> {
        self.0.iter().map(|&(step, _)| SCALE[step]).collect()
    }

    fn with(notes: &[u8], longs: &[u8]) -> Option<Self> {
        let steps: Option<Vec<usize>> = notes.iter().map(|&color| step_of(color)).collect();
        Some(Self(
            steps?.into_iter().zip(longs.iter().copied()).collect(),
        ))
    }
}

/// Какой быть песне.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Mood {
    /// Секунд в четверти.
    pub beat: f64,
    /// Песня кончается на «ля», а не на «до»: так она задумчивее.
    pub is_minor: bool,
    /// Ночью под неё мурлычут.
    pub is_night: bool,
}

/// Слог имени: чьё оно, который это слог и на какой секунде песни его поют. В эту секунду светится и то, что так зовут.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Beat {
    pub name: usize,
    pub syllable: usize,
    pub at: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Tune {
    /// Ноты и слоги — по порядку: кто вступает раньше, тот и первый.
    pub notes: Vec<Note>,
    pub beats: Vec<Beat>,
    /// Через сколько секунд смолкает и последний отзвук.
    pub long: f64,
}

/// Такт: чьё это имя, ноты и поёт ли его эхо — выше и тише.
#[derive(Clone, Debug, Default)]
struct Bar {
    name: Option<usize>,
    notes: Vec<(usize, u8)>,
    is_echo: bool,
}

/// Кто играет в этом круге.
#[derive(Clone, Copy)]
struct Players {
    pad: bool,
    bass: bool,
    harp: bool,
    second: bool,
    echo: bool,
    whole: bool,
}

impl Players {
    /// Первый круг вступает тихо, в среднем играют все, а последний снова прозрачный.
    fn of(names: usize, round: usize, rounds: usize) -> Self {
        let is_full = round == 1;
        let is_last = round + 1 == rounds;
        Self {
            pad: names >= PAD,
            bass: names >= BASS && (is_full || !is_last),
            harp: names >= HARP && round > 0,
            second: names >= SECOND && is_full,
            echo: names >= ECHO && round > 0,
            whole: names >= WHOLE && is_full,
        }
    }
}

/// Сколько колебаний в секунду у этой клавиши рояля. Шестьдесят девятая — «ля», 440.
fn hertz(key: f64) -> f64 {
    440.0 * pow(2.0, (key - 69.0) / 12.0)
}

/// Режут ли слух две ноты разом: между ними полтона, хотя бы и через октаву.
fn grate(a: f64, b: f64) -> bool {
    let apart = (a - b).abs() as i32 % 12;
    matches!(apart, 1 | 11)
}

/// Ноты трезвучия на этой ступени: каждая — самая низкая из тех, что не ниже клавиши `from`.
fn chord(root: usize, from: f64) -> [f64; 3] {
    [0, 2, 4].map(|up| {
        let mut key = SEMITONES[(root + up) % 7];
        while key < from {
            key += 12.0;
        }
        key
    })
}

/// Круг песни: имена по порядку, а чтобы вышло ровно, за ними эхо первых и последний такт дома.
struct Verse {
    bars: Vec<Bar>,
    /// Аккорды под такты.
    roots: Vec<usize>,
    /// Ступень, на которой песня кончается.
    home: usize,
    /// Сколько в песне имён.
    count: usize,
}

impl Verse {
    fn new(names: &[Name], first: usize, home: usize) -> Self {
        let count = names.len();
        // Имён много — каждая песня поёт свои, и длиннее от этого не становится.
        let bars = (count + 1).next_multiple_of(4).min(LONGEST);
        let sung = (0..bars - 1).map(|i| {
            let name = (first + i) % count;
            Bar {
                name: Some(name),
                notes: names[name].0.clone(),
                is_echo: i >= count && (i - count) % 2 == 0,
            }
        });
        let end = Bar {
            notes: vec![(home, BAR)],
            ..Bar::default()
        };
        let bars: Vec<Bar> = sung.chain([end]).collect();
        let notes: Vec<_> = bars.iter().map(|bar| bar.notes.clone()).collect();
        Self {
            roots: harmony::chords(&notes, home),
            bars,
            home,
            count,
        }
    }

    /// Сколько раз его споют: длинный — только дважды.
    fn rounds(&self) -> usize {
        if self.count >= WHOLE && self.bars.len() <= 8 {
            3
        } else {
            2
        }
    }
}

/// Куда пишут ноты: где начался такт и сколько секунд длится в нём восьмая.
struct Pen {
    notes: Vec<Note>,
    beats: Vec<Beat>,
    rng: Rng,
    at: f64,
    eighth: f64,
    /// Какая клавиша имени была последней.
    last: f64,
    /// Как бежит арфа: какая из её четырёх нот — на каждой восьмой после первой.
    walk: [usize; 5],
}

impl Pen {
    /// Нота: с какой восьмой такта вступает и сколько восьмых её держат.
    fn put(&mut self, voice: Voice, key: f64, (from, long): (f64, f64), power: f64, side: f32) {
        let sway = self.rng.between(-1.0, 1.0) * SWAY;
        let touch = 1.0 + self.rng.between(-1.0, 1.0) * TOUCH;
        self.notes.push(Note {
            at: (self.at + from * self.eighth + sway).max(0.0),
            long: long * self.eighth,
            voice,
            pitch: hertz(key),
            power: (power * touch) as f32,
            side,
        });
    }

    fn next_bar(&mut self) {
        self.at += f64::from(BAR) * self.eighth;
    }

    /// На каких клавишах поют этот такт. Дом — тот, до которого ближе.
    fn keys(&self, bar: &Bar) -> Vec<f64> {
        let lift = if bar.is_echo { 12.0 } else { 0.0 };
        let sung = bar.notes.iter();
        let mut keys: Vec<f64> = sung
            .map(|&(step, _)| SONG + SEMITONES[step] + lift)
            .collect();
        if bar.name.is_none() {
            let away = |key: &f64| (key - self.last).abs();
            let homes = [-12.0, 0.0, 12.0].map(|octave| keys[0] + octave);
            let homes = homes.into_iter().filter(|&key| key >= SONG - 3.0);
            let near = homes.min_by(|a, b| away(a).total_cmp(&away(b)));
            keys = near.into_iter().collect();
        }
        keys
    }

    /// Имя колокольчиками и его отзвуки.
    fn sing(&mut self, bar: &Bar, root: usize, players: Players, loud: f64) {
        let keys = self.keys(bar);
        let power = if bar.is_echo { 0.55 * loud } else { loud };
        let mut from = 0.0;
        for (syllable, (&(_, long), &key)) in bar.notes.iter().zip(&keys).enumerate() {
            let long = f64::from(long);
            let at = self.at + from * self.eighth;
            let beat = |name| Beat { name, syllable, at };
            self.beats.extend(bar.name.map(beat));
            self.put(Voice::Bell, key, (from, long + 2.0), 0.17 * power, 0.0);
            // Второй голос — ближайшая снизу нота аккорда.
            let below = chord(root, key - 9.0).into_iter();
            let below = below.filter(|low| key - low >= 3.0).reduce(f64::max);
            if let Some(low) = below.filter(|_| players.second && !bar.is_echo) {
                self.put(Voice::Bell, low, (from, long + 1.0), 0.07 * power, -0.3);
            }
            from += long;
        }
        if let (true, false, Some(&key)) = (players.echo, bar.is_echo, keys.first()) {
            let after = if bar.notes.len() == 2 { 2.0 } else { 1.0 };
            self.put(Voice::Bell, key + 12.0, (after, 2.0), 0.035 * loud, 0.5);
        }
        self.under(&keys, root, players, loud);
        self.last = keys.last().copied().unwrap_or(self.last);
    }

    /// Что звучит под именем: долгий аккорд, бас и арфа.
    fn under(&mut self, keys: &[f64], root: usize, players: Players, loud: f64) {
        let whole = f64::from(BAR);
        let is_soft = |key: &f64| !keys.iter().any(|&sung| grate(sung, *key));
        if players.pad {
            // Нота, что режет слух рядом с именем, молчит: аккорд станет просторнее.
            for key in chord(root, 60.0).into_iter().filter(is_soft) {
                self.put(Voice::Pad, key, (0.0, whole), 0.034 * loud, 0.0);
            }
        }
        let low = LOW + SEMITONES[root];
        let fifth = low + 7.0;
        if players.bass {
            self.put(Voice::Bass, low, (0.0, whole - 0.5), 0.12 * loud, 0.0);
        }
        if players.harp {
            let third = chord(root, low + 13.0).into_iter().filter(is_soft);
            let third = third.reduce(f64::min).unwrap_or(fifth + 12.0);
            let strings = [fifth, low + 12.0, third, fifth + 12.0];
            for (i, string) in self.walk.into_iter().enumerate() {
                let side = 0.5 - 0.25 * i as f32;
                let when = (i as f64 + 1.0, 1.6);
                self.put(Voice::Harp, strings[string], when, 0.062 * loud, side);
            }
        }
        if players.whole {
            // Под потолком рассыпается тот же аккорд.
            let mut high = chord(root, 84.0);
            high.sort_by(f64::total_cmp);
            for (i, key) in high.into_iter().enumerate() {
                let when = (4.0 + 0.5 * i as f64, 1.5);
                self.put(Voice::Bell, key, when, 0.014 * loud, 0.6);
            }
        }
    }

    /// Песня просыпается: такт одного аккорда.
    fn wake(&mut self, verse: &Verse) {
        if verse.count >= PAD {
            let players = Players {
                bass: false,
                ..Players::of(verse.count, 0, verse.rounds())
            };
            self.under(&[], verse.home, players, 0.7);
            self.next_bar();
        }
    }

    fn round(&mut self, verse: &Verse, round: usize, mood: Mood) {
        let (rounds, bars) = (verse.rounds(), verse.bars.len());
        let players = Players::of(verse.count, round, rounds);
        for (i, (bar, &root)) in verse.bars.iter().zip(&verse.roots).enumerate() {
            // К самому концу песня идёт медленнее.
            let slow = match (rounds - round) * bars - i {
                1 => 1.22,
                2 => 1.08,
                _ => 1.0,
            };
            self.eighth = mood.beat / 2.0 * slow;
            // К середине круга она крепнет, а к концу стихает.
            let swell = 0.88 + 0.16 * sin(PI * (i as f64 + 0.5) / bars as f64);
            let loud = swell * [0.85, 1.0, 0.8][round];
            self.sing(bar, root, players, loud);
            if mood.is_night && verse.count >= PAD && i % 2 == 0 {
                self.put(Voice::Purr, PURR, (0.5, 9.0), 0.03, 0.0);
            }
            self.next_bar();
        }
    }

    /// Последний аккорд рассыпается колокольчиками и гаснет.
    fn close(&mut self, verse: &Verse) {
        let low = chord(verse.home, SONG - 3.0)[0];
        let rolls = [0.0, 7.0, 12.0, 19.0].into_iter().take(verse.count + 1);
        for (i, up) in rolls.enumerate() {
            let side = 0.2 * i as f32 - 0.3;
            self.put(Voice::Bell, low + up, (0.4 * i as f64, 6.0), 0.09, side);
        }
        if verse.count >= PAD {
            for key in chord(verse.home, 60.0) {
                self.put(Voice::Pad, key, (0.0, 7.0), 0.03, 0.0);
            }
        }
        self.at += 12.0 * self.eighth;
    }
}

impl Tune {
    /// Песня из этих имён. `salt` — которая по счёту: каждая начинается со следующего имени, как хоровод. `None` — имён нет.
    pub fn of(names: &[Name], mood: Mood, salt: usize) -> Option<Self> {
        if names.is_empty() {
            return None;
        }
        let home = if mood.is_minor { 5 } else { 0 };
        let verse = Verse::new(names, salt % names.len(), home);
        let mut pen = Pen {
            notes: Vec::new(),
            beats: Vec::new(),
            rng: Rng::new(salt as i64 + 1),
            at: 0.0,
            eighth: mood.beat / 2.0,
            last: SONG,
            walk: WALKS[salt % WALKS.len()],
        };
        pen.wake(&verse);
        (0..verse.rounds()).for_each(|round| pen.round(&verse, round, mood));
        pen.close(&verse);
        pen.notes.sort_by(|a, b| a.at.total_cmp(&b.at));
        Some(Self {
            notes: pen.notes,
            beats: pen.beats,
            long: pen.at,
        })
    }
}

/// Между ударами истории столько секунд.
pub const KNOCK: f64 = 0.42;

/// Три ноты, с которых начинается каждая часть истории: тук, тук, ту-у-ук. Две зовут, третья приходит домой, и под ней
/// раскрывается аккорд.
pub fn motif(mood: Mood) -> Vec<Note> {
    let root = if mood.is_minor { 5 } else { 0 };
    let home = chord(root, SONG - 3.0)[0];
    let note = |voice: Voice, key: f64, (at, long): (f64, f64), power: f32, side: f32| Note {
        at,
        long,
        voice,
        pitch: hertz(key),
        power,
        side,
    };
    let last = 2.0 * KNOCK;
    let calls = [0.0, KNOCK].map(|at| note(Voice::Bell, home - 5.0, (at, 1.2), 0.2, 0.0));
    let arrival = [
        note(Voice::Bell, home, (last, 4.0), 0.22, 0.0),
        note(Voice::Bass, home - 24.0, (last, 2.6), 0.1, 0.0),
    ];
    let pad = chord(root, 60.0).map(|key| note(Voice::Pad, key, (last, 2.6), 0.034, 0.0));
    let dust = (0..3).zip(chord(root, 84.0)).map(|(i, key)| {
        let at = last + 0.6 + 0.13 * f64::from(i);
        note(Voice::Bell, key, (at, 1.5), 0.02, 0.5 - 0.5 * i as f32)
    });
    let notes = calls.into_iter().chain(arrival).chain(pad).chain(dust);
    notes.collect()
}

#[cfg(test)]
mod tests;
