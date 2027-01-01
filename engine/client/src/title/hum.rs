//! Котик в главном меню напевает песню, которую сложил игрок (docs/adr/0039-answer-me.md, сорок четвёртый проход). Имена своей
//! рощи лежат в профиле, и открывать мир ради них не нужно. Туда же попадают «Наши миры», которые поют его самого: о них
//! помнит паспорт. Пока имён нет, в меню тихо.

use crate::render::{blend, Canvas};
use mur_glitch_core::{
    echo::note,
    sound::tune::{Beat, Mood, Name, Note, Tune},
};
use std::collections::VecDeque;

/// Тишина, секунды: сперва меню просто открылось, а между песнями — подольше.
const HELLO: f64 = 2.5;
const REST: f64 = 45.;
/// Поют не торопясь.
const MOOD: Mood = Mood {
    beat: 0.74,
    is_minor: false,
    is_night: false,
};
/// Нотка вылетает справа от мордочки, летит столько секунд вверх и в сторону, каждая вторая — чуть ниже.
const MOUTH: (i32, i32) = (244, 104);
const FLIES: f64 = 1.6;
const AWAY: (f64, f64) = (34., -34.);
const LOWER: i32 = 12;
const DOT: i32 = 2;

/// Песня, которая звучит: слоги впереди и голоса имён.
struct Singing {
    beats: VecDeque<Beat>,
    voices: Vec<Vec<u8>>,
    time: f64,
    long: f64,
}

#[derive(Default)]
pub(super) struct Hum {
    /// Песня мира, из которого вышли, уже смолкла.
    is_hushed: bool,
    /// Сколько секунд тихо и сколько раз уже спели.
    quiet: f64,
    rounds: usize,
    song: Option<Singing>,
    /// Нотки: чьим голосом, которая по счёту и сколько секунд летит.
    notes: Vec<(u8, usize, f64)>,
}

impl Hum {
    /// Прошло столько секунд. Имена спрашивают, только когда пора запеть. Ответ — что сыграть оркестру, а пустая песня —
    /// смолкнуть.
    pub fn step(
        &mut self,
        seconds: f64,
        names: impl FnOnce() -> Vec<Name>,
        is_on: bool,
    ) -> Option<Vec<Note>> {
        self.notes.iter_mut().for_each(|note| note.2 += seconds);
        self.notes.retain(|note| note.2 < FLIES);
        if !std::mem::replace(&mut self.is_hushed, true) {
            return Some(Vec::new());
        }
        if !is_on {
            // Включат музыку — котик запоёт почти сразу.
            (self.quiet, self.rounds) = (0., 0);
            return self.song.take().map(|_| Vec::new());
        }
        let Some(song) = &mut self.song else {
            self.quiet += seconds;
            let waits = if self.rounds == 0 { HELLO } else { REST };
            if self.quiet < waits {
                return None;
            }
            let notes = self.start(names());
            if notes.is_none() {
                // Петь не о ком: снова спросим не скоро.
                self.quiet = -REST;
            }
            return notes;
        };
        song.time += seconds;
        while let Some(beat) = song.beats.front().filter(|beat| beat.at <= song.time) {
            let voice = song.voices[beat.name][beat.syllable];
            self.notes.push((voice, song.beats.len(), 0.));
            song.beats.pop_front();
        }
        if song.time >= song.long {
            (self.song, self.quiet) = (None, 0.);
        }
        None
    }

    /// Каждая песня начинается со следующего имени.
    fn start(&mut self, names: Vec<Name>) -> Option<Vec<Note>> {
        let tune = Tune::of(&names, MOOD, self.rounds)?;
        self.rounds += 1;
        self.song = Some(Singing {
            beats: tune.beats.into(),
            voices: names.iter().map(|name| name.voices()).collect(),
            time: 0.,
            long: tune.long,
        });
        Some(tune.notes)
    }

    /// Поёт ли он сейчас.
    pub fn is_on(&self) -> bool {
        self.song.is_some()
    }

    /// Нотки над котиком. `calm` — они не летят, а просто появляются.
    pub fn draw(&self, canvas: &mut Canvas, calm: bool) {
        for &(voice, number, age) in &self.notes {
            let way = age / FLIES;
            let flown = if calm { 0.4 } else { way };
            let x = MOUTH.0 + (AWAY.0 * flown) as i32;
            let y = MOUTH.1 + (AWAY.1 * flown) as i32 + LOWER * (number % 2) as i32;
            let share = (5. * way).min(3. * (1. - way)).clamp(0., 1.);
            note::draw(voice, share as f32, &mut |dx, dy, ink, share| {
                let [r, g, b] = [ink.r, ink.g, ink.b].map(|part| (part * 255.).round() as u8);
                let (ink, share) = (u32::from_be_bytes([0, r, g, b]), (share * 256.) as i32);
                let left = (x + dx * DOT) as usize;
                for row in 0..DOT {
                    let dots = &mut canvas.row(y + dy * DOT + row)[left..][..DOT as usize];
                    for dot in dots {
                        *dot = 0xff000000 | blend(*dot, ink, share);
                    }
                }
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::Trip, screen::Device};
    use mur_glitch_core::{
        echo::song::{compose, Shape, Song, SCALE},
        world::tune::far_choir,
    };

    /// Столько имён дал игрок.
    fn grove(count: usize) -> Song {
        let mut song = Song::default();
        (song.color, song.beats, song.awake) = (SCALE[0], 2, true);
        for i in 1..count {
            song.remember(Shape::ALL[i]);
            song.learn(Shape::ALL[i], SCALE[i], &compose(SCALE[i], SCALE[0], 2));
        }
        song
    }

    fn names(grove: &Song) -> Vec<Name> {
        let choir = far_choir(grove).into_iter();
        choir.map(|(_, name)| name).collect()
    }

    /// Сколько секунд пройдёт до новой песни, но не больше `most`.
    fn wait(hum: &mut Hum, grove: &Song, most: f64) -> Option<f64> {
        let mut passed = 0.;
        while passed < most {
            passed += 0.05;
            let notes = hum.step(0.05, || names(grove), true);
            if notes.is_some_and(|notes| !notes.is_empty()) {
                return Some(passed);
            }
        }
        None
    }

    /// Имён нет — котик молчит. А с первого же имени напевает, потом отдыхает и поёт снова.
    #[test]
    fn the_cat_hums_the_names_the_player_gave() {
        let mut hum = Hum::default();
        let hushed = hum.step(0.05, Vec::new, true);
        assert_eq!(hushed, Some(Vec::new()), "песня мира смолкла");
        assert_eq!(wait(&mut Hum::default(), &Song::default(), 120.), None);
        for count in [1, 7] {
            let (mut hum, grove) = (Hum::default(), grove(count));
            hum.step(0.05, Vec::new, true);
            let first = wait(&mut hum, &grove, 10.).unwrap();
            assert!((HELLO - 0.1..HELLO + 0.1).contains(&first), "{first}");
            let long = hum.song.as_ref().unwrap().long;
            let mut most = 0;
            let next = (0..).find(|_| {
                let is_new = hum.step(0.05, || names(&grove), true).is_some();
                most = most.max(hum.notes.len());
                is_new
            });
            let next = f64::from(next.unwrap()) * 0.05;
            assert!((next - long - REST).abs() < 1., "{next} после {long}");
            assert!(most > 0, "нотки летят");
        }
    }

    /// Выключили музыку — смолкает сразу, включили — запевает почти сразу.
    #[test]
    fn it_heeds_the_music_switch() {
        let (mut hum, grove) = (Hum::default(), grove(3));
        hum.step(0.05, Vec::new, true);
        wait(&mut hum, &grove, 10.).unwrap();
        assert_eq!(hum.step(0.05, Vec::new, false), Some(Vec::new()));
        assert_eq!(hum.step(60., Vec::new, false), None);
        assert!(wait(&mut hum, &grove, HELLO + 0.2).is_some());
    }

    /// Своих имён ещё нет, а Мурград котика уже поёт: в меню он напевает Мурград. Мир без нотки в паспорте молчит.
    #[test]
    fn the_cat_hums_the_worlds_that_sing_him() {
        let mut trip = Trip::new("menu-hum-worlds", Device::Keys);
        let passport = &mut trip.app.profile.passport;
        assert!(passport.stamp("murgrad", 1) && passport.stamp("kosmosklon", 1));
        assert_eq!(trip.app.singing_worlds(), []);
        assert!(trip.app.profile.passport.sing("murgrad", 2));
        assert_eq!(trip.app.singing_worlds(), Name::called("Мурград"));
        let mut voices = Vec::new();
        for _ in 0..300 {
            trip.live(0.05);
            let notes = &trip.app.menu.as_ref().unwrap().hum.notes;
            voices.extend(notes.last().map(|note| note.0));
        }
        voices.dedup();
        assert_eq!(voices[..2], Name::called("Мурград")[0].voices());
    }

    /// Нотки видно над котиком в самом меню, а в мире котик из меню не поёт.
    #[test]
    fn the_notes_fly_over_the_menu_cat() {
        for (is_calm, home) in [(false, Device::Keys), (true, Device::Touch)] {
            let mut trip = Trip::new(&format!("menu-hum-{is_calm}"), home);
            trip.app.profile.less_glitch = is_calm;
            trip.app.profile.grove = grove(3);
            let sings = |trip: &Trip| !trip.app.menu.as_ref().unwrap().hum.notes.is_empty();
            let sung = (0..200).any(|_| {
                trip.live(0.05);
                sings(&trip)
            });
            assert!(sung);
            trip.live(0.3);
            let size = trip.app.frame.size;
            let draw = |trip: &mut Trip| {
                let mut dots = vec![0; (size.0 * size.1) as usize];
                trip.app.render(&mut dots);
                dots
            };
            let with = draw(&mut trip);
            trip.app.menu.as_mut().unwrap().hum.notes.clear();
            assert_ne!(with, draw(&mut trip));
            trip.app.menu_pick(super::super::Pick::Free, 0);
            trip.live(1.);
            assert!(trip.app.scene.is_some() && !sings(&trip));
        }
    }
}
