//! Ложка Тиши: ею он отвечает по трубе на стук снизу.

use crate::{
    knock::CALL,
    lodge::Site,
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
};
use alloc::vec::Vec;
use core::mem::take;

/// Снизу отстучали — через столько секунд отвечает Тиша. И сколько секунд по трубе бегут дужки.
const ANSWER: f64 = 0.7;
const RING: f64 = 0.45;
/// Стемнело — через столько секунд он постучит сам, а потом будет стучать раз в столько.
const DUSK: f64 = 12.0;
const NIGHTLY: f64 = 40.0;

#[derive(Clone, Debug, Default, State)]
pub(super) struct Spoon {
    /// Удары, которые Тиша услышал снизу, и те, которыми он сейчас отвечает: когда и длинный ли.
    heard: Vec<(f64, bool)>,
    taps: Vec<(f64, bool)>,
    /// Когда он в последний раз ударил по трубе и через сколько секунд постучит сам.
    tapped: Option<f64>,
    calls: f64,
}

impl Spoon {
    pub fn is_quiet(&self) -> bool {
        self.taps.is_empty()
    }

    /// Сколько секунд назад ударили по трубе, пока она ещё звенит.
    pub fn rings(&self, now: f64) -> Option<f64> {
        let age = now - self.tapped?;
        (age < RING).then_some(age)
    }
}

impl GameWorld {
    /// Два раза коротко, один длинно — как стучат снизу.
    pub(super) fn take_spoon(&mut self) {
        let from = self.lodge.time + ANSWER;
        let knocks = CALL.iter().map(|hit| (from + hit.at, hit.is_long));
        self.lodge.spoon.taps = knocks.collect();
    }

    /// Снизу постучали — Тиша дослушает и повторит ложкой по трубе, с теми же промежутками. А ночью он стучит и сам: вдруг
    /// там не спят.
    pub(super) fn answer_with_spoon(&mut self, site: Site) {
        let now = self.lodge.time;
        let is_free = self.lodge.is_out && self.lodge.play.is_none();
        let strikes = self.knock.strikes.iter().filter(|hit| hit.knocks);
        let strikes = strikes.map(|hit| (now, hit.is_long));
        let spoon = &mut self.lodge.spoon;
        spoon.heard.extend(strikes);
        if !self.knock.is_ringing() && !spoon.heard.is_empty() {
            let heard = take(&mut spoon.heard);
            let first = heard[0].0;
            if is_free {
                let echo = heard.into_iter();
                let echo = echo.map(|(at, is_long)| (now + ANSWER + at - first, is_long));
                spoon.taps = echo.collect();
            }
        }
        if !self.lodge.is_out {
            self.lodge.spoon.taps.clear();
        }
        if !self.is_awake_below() {
            self.lodge.spoon.calls = DUSK;
        } else if is_free && !self.knock.is_ringing() {
            self.lodge.spoon.calls -= STEP;
            if self.lodge.spoon.calls <= 0.0 && self.lodge.spoon.is_quiet() {
                self.lodge.spoon.calls = NIGHTLY;
                self.take_spoon();
            }
        }
        while let Some(&(_, is_long)) = self.lodge.spoon.taps.first().filter(|(at, _)| *at <= now) {
            self.lodge.spoon.taps.remove(0);
            self.lodge.spoon.tapped = Some(now);
            let (sound, pitch) = if is_long {
                (Sound::KnockDong, 1.5)
            } else {
                (Sound::KnockDing, 1.7)
            };
            self.hear_from(site.pipe(), sound, -15.0, pitch);
        }
    }
}
