//! «Точка сбора» (scripts/ui/meeting_place.gd). Прогулка у каждой линзы своя; единственная
//! просьба к общему миру — посадка выбранного семечка. Уйти со страницы можно и в полёте.
use crate::{
    echo::song::{pitch, Song, SCALE},
    knock::CALL,
    math::move_toward,
    seven::BELL_DO,
    sound::{Cue, Sound},
};
use alloc::vec::Vec;

pub const LANDING: f64 = 2.2;
pub const FLOWER: f64 = 2.;
pub const KITTEN: f64 = FLOWER + 16.;
pub const PLACES: [f64; 7] = [-196., -142., -88., 55., 104., 153., 202.];
const SPEED: f64 = 174.;
const HUSH: f64 = 6.;

/// `None` — грядка. После разговора котик возвращается к ней с выбранной песенкой.
pub fn stop_at(seat: Option<usize>) -> f64 {
    seat.map_or(FLOWER - 18., |s| PLACES[s] + if s < 3 { 22. } else { -22. })
}
pub fn mate_at(seat: Option<usize>, i: usize) -> f64 {
    let back = 11. * i as f64;
    let Some(s) = seat else {
        return stop_at(None) - 17. - back;
    };
    let side = if s < 3 { -1. } else { 1. };
    if s == 0 || s == 6 {
        stop_at(seat) - side * (13. + back)
    } else {
        PLACES[s] + side * (21. + back)
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    ToFriends,
    ToBed,
    Plant,
    Duet,
}

pub struct Meeting {
    pub chosen: Option<usize>,
    pub spot: Option<usize>,
    pub x: f64,
    pub landing: f64,
    pub bloom: f64,
    pub time: f64,
    pub voice: f64,
    pub reply: f64,
    pub knocks: usize,
    pub arrived: bool,
    pub planted: bool,
    pub duet: bool,
    pub heard: bool,
    asked: bool,
    tune: Vec<u8>,
    beat: f64,
    quiet: f64,
}

fn cue(sound: Sound, volume: f32, pitch: f64) -> Cue {
    Cue {
        sound,
        volume,
        pitch: pitch.into(),
        at: None,
    }
}

impl Meeting {
    pub fn new(song: &Song, calm: bool, online: bool, heard: bool) -> Self {
        Self {
            chosen: None,
            spot: None,
            x: stop_at(None),
            landing: if calm { 0.25 } else { LANDING },
            bloom: if song.gift != 0 { 1. } else { 0. },
            time: 0.,
            voice: 0.,
            reply: 0.,
            knocks: 0,
            arrived: true,
            planted: song.gift != 0 && online && !heard,
            duet: false,
            heard: false,
            asked: false,
            tune: Vec::new(),
            beat: 0.,
            quiet: 0.,
        }
    }
    pub fn opening_sound() -> Cue {
        cue(Sound::KnockDing, -7., 0.8)
    }
    pub fn mask(&self, song: &Song) -> u8 {
        if self.spot.is_none() && song.gift != 0 {
            song.gift
        } else {
            self.chosen.map_or(song.color, |s| SCALE[s])
        }
    }
    fn sing(&mut self, song: &Song, together: bool) {
        self.duet = together;
        self.knocks = 0;
        self.quiet = if together { -0.75 } else { -HUSH };
        self.tune = song.tune(self.mask(song));
        self.tune.reverse();
        self.beat = 0.;
    }
    pub fn walk(&mut self, spot: Option<usize>, song: &Song) {
        if self.landing > 0. || spot.is_some_and(|s| s >= PLACES.len()) {
            return;
        }
        self.spot = spot;
        self.chosen = spot.or(self.chosen);
        self.duet = false;
        self.knocks = 0;
        self.voice = 0.;
        self.reply = 0.;
        self.tune.clear();
        self.arrived = false;
        self.walk_step(0., song);
    }
    fn walk_step(&mut self, dt: f64, song: &Song) {
        let goal = stop_at(self.spot);
        self.x = move_toward(self.x, goal, SPEED * dt);
        if self.x == goal {
            self.arrived = true;
            self.sing(song, false);
        }
    }
    pub fn turn(&mut self, side: i32, song: &Song) {
        if side == 0 {
            return;
        }
        let start = self.spot.unwrap_or(if side < 0 { 3 } else { 2 });
        self.walk(
            Some((start as i32 + side.signum()).rem_euclid(7) as usize),
            song,
        );
    }
    pub fn action(&self, song: &Song) -> Option<Action> {
        if !self.arrived || self.landing > 0. {
            None
        } else if self.spot.is_some() {
            Some(Action::ToBed)
        } else if self.asked {
            None
        } else if song.gift != 0 {
            Some(Action::Duet)
        } else if self.chosen.is_none() {
            Some(Action::ToFriends)
        } else {
            Some(Action::Plant)
        }
    }
    /// Только отдельное подтверждение на грядке возвращает цвет для общей команды.
    pub fn act(&mut self, song: &Song) -> Option<u8> {
        match self.action(song)? {
            Action::ToBed => self.walk(None, song),
            Action::ToFriends => self.walk(crate::echo::song::step_of(song.color), song),
            Action::Duet => self.sing(song, true),
            Action::Plant => {
                self.asked = true;
                return Some(self.mask(song));
            }
        }
        None
    }
    pub fn sown(&mut self, song: &Song) {
        self.asked = false;
        if song.gift != 0 && !self.planted {
            self.sprout(song);
        }
    }
    fn sprout(&mut self, song: &Song) {
        self.planted = true;
        if self.arrived && self.spot.is_none() && self.landing == 0. {
            self.sing(song, false);
        }
    }
    pub fn tick(&mut self, dt: f64, song: &Song, calm: bool, sounds: &mut Vec<Cue>) {
        if !calm {
            self.time += dt;
        }
        if song.gift != 0 && self.bloom == 0. && !self.planted {
            self.sprout(song);
        }
        if self.landing > 0. {
            self.landing = (self.landing - dt).max(0.);
            if self.landing == 0. {
                self.sing(song, false);
            }
        } else if !self.arrived {
            self.walk_step(dt, song);
        }
        if self.bloom < 1. && self.planted {
            self.bloom = (self.bloom + dt * 0.75).min(1.);
            if self.bloom == 1. {
                sounds.push(cue(Sound::KnockPurr, -4., 1.));
            }
        }
        self.reply = (self.reply - dt).max(0.);
        self.voice = (self.voice - dt).max(0.);
        if self.landing == 0.
            && self.tune.is_empty()
            && (self.duet || self.planted && !self.heard && self.arrived && self.spot.is_none())
        {
            self.quiet += dt;
            if let Some(hit) = CALL.get(self.knocks).filter(|hit| self.quiet >= hit.at) {
                self.knocks += 1;
                self.heard |= self.knocks == CALL.len();
                self.reply = if hit.is_long { 1.1 } else { 0.32 };
                sounds.push(cue(
                    if hit.is_long {
                        Sound::KnockPurr
                    } else {
                        Sound::KnockDeep
                    },
                    -2.,
                    1.,
                ));
            }
        }
        if !self.tune.is_empty() {
            self.beat -= dt;
            if self.beat <= 0. {
                let p = pitch(self.tune.pop().unwrap());
                self.beat = 0.38;
                self.voice = 0.26;
                if self.spot.is_none() {
                    sounds.push(cue(Sound::CatMeow, -6., p));
                } else {
                    sounds.push(cue(Sound::KnockDing, -6., BELL_DO * p));
                }
                if self.duet {
                    sounds.push(cue(Sound::KnockDing, -9., BELL_DO * p));
                }
            }
        }
    }
}
