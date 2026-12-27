//! Котик-птичка (ADR-025): взмахнул пером — и двадцать секунд летает, а погасло оно в небе —
//! опускается на пёрышке (`bird_begin`, `bird_end`, `_bird_tick` из scripts/entities/player.gd).

use super::Hero;
use crate::{
    body::{Space, Walker},
    catalog::{
        balance::{FEATHER_TIME, FEATHER_WARN},
        Tile,
    },
    state::State,
};

/// Кадр птички и кадр котика, когда перо вот-вот погаснет, секунды.
const BLINK: f64 = 0.15;
/// Земля не ниже стольких пикселей — птичка просто садится.
const PERCH: f64 = 3.;

/// Что стало с пером на последнем шаге.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Plume {
    /// Котик взмахнул им.
    Waved,
    /// Погасло у самой земли.
    Spent,
    /// Погасло в небе: дальше котик опускается на пёрышке.
    Floats,
}

impl Hero {
    /// Летает птичкой: лапы у него сейчас — крылья.
    pub fn is_bird(&self) -> bool {
        self.bird > 0.
    }

    /// Перо вот-вот погаснет: рисунок мигает, и сейчас виден котик.
    pub fn blinks(&self) -> bool {
        self.is_bird() && self.bird <= FEATHER_WARN && self.bird % (BLINK * 2.) < BLINK
    }

    /// Стал птичкой на столько секунд: лыжи и лиана отпущены, падение остановлено. `true` — при этом
    /// сложил крылья.
    pub(crate) fn turn_bird(&mut self, seconds: f64) -> bool {
        self.bird = seconds.min(FEATHER_TIME);
        (self.flying, self.floats) = (true, false);
        (self.climbing, self.on_liana, self.ledge) = (false, false, None);
        self.step_off();
        self.fall_from = None;
        self.velocity.y = self.velocity.y.min(0.);
        self.fold_wings()
    }

    /// Снова котик. С неба его поймает любой уступ.
    pub(crate) fn turn_cat(&mut self) {
        (self.bird, self.flying) = (0., false);
        self.fall_from = None;
        self.climber.forget();
    }

    /// Сколько ещё светится перо и держит ли пёрышко. Зовём перед ходом.
    pub fn hold_feather(&mut self, space: &Space, dt: f64) {
        if self.is_dead() {
            return;
        }
        let rests = self.nap.is_some() || self.ride.is_some() || self.indoors;
        let holds = self.on_ground || self.climbing || self.on_liana || self.glide.is_some();
        self.floats &= !rests && !holds && !self.in_tile(space, Tile::WATER);
        if !self.is_bird() {
            return;
        }
        self.bird -= dt;
        if self.is_bird() && !rests {
            return;
        }
        self.turn_cat();
        let under = (self.position - self.size() * 0.5).offset(0., PERCH);
        self.floats = !self.on_ground && !space.blocked_from(Walker::Hero, under, self.size());
        self.feats.plume = Some(if self.floats {
            Plume::Floats
        } else {
            Plume::Spent
        });
    }
}
