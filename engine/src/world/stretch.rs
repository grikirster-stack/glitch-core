//! Мурра потягивается во сне (docs/adr/0039-answer-me.md, тридцать седьмой проход). Последнее письмо сложено, и котик знает,
//! что живёт на боку у спящей кошки. С того утра раз в несколько дней она потягивается: снизу мурлычет, а деревья кланяются
//! одно за другим. Когда — решает мир, и у друзей это одно утро, а кто и как кланяется, рисует экран: [`bow`].
//!
//! Клеток, вещей и котиков это не трогает, разбудить её нельзя, и рыбок за это нет. На Godot она спит тихо, и сверки с ней
//! включают [`GameWorld::bell_only`].

use super::{GameWorld, STEP};
use crate::{hero::Hero, math::sin, sound::Sound};
use core::{f64::consts::TAU, ops::Range};

/// Столько секунд проходит от первого дерева до последнего листика.
pub const STRETCH: f64 = 5.0;
/// Потягивается она раз в столько дней.
const EVERY: i64 = 4;
/// Утро: до ночи осталось столько секунд. Котик уже встал, а далеко ещё не ушёл.
const MORNING: Range<f64> = 150.0..250.0;
/// За столько секунд дерево кланяется и встаёт, за столько его крона качнулась бы туда и обратно, и на столько точек она
/// клонится.
const BOWS: f64 = 1.6;
const SWING: f64 = 1.2;
const BEND: f64 = 6.0;

/// Поля раздела игры: с какого дня она потянется снова и сказали ли уже, кто это.
const NEXT: &str = "murra_stretch";
const TOLD: &str = "murra_told";

const FIRST: &str = "Деревья кланяются одно за другим. Это Мурра потягивается во сне!";

/// На сколько точек клонится крона через столько секунд после того, как её догнала волна: сперва туда, куда волна бежит,
/// потом назад.
pub fn bow(age: f64) -> f64 {
    if !(0.0..BOWS).contains(&age) {
        return 0.0;
    }
    BEND * (1.0 - age / BOWS) * sin(TAU * age / SWING)
}

impl GameWorld {
    /// Последнее письмо сложили: завтра утром она потянется в первый раз.
    pub(super) fn await_stretch(&mut self) {
        if self.letter_news().is_cat && self.tally(NEXT) == 0 {
            self.set_game(NEXT, (self.clock.day + 1).into());
        }
    }

    pub(super) fn step_stretch(&mut self) {
        if let Some(age) = self.stretch {
            let age = age + STEP;
            self.stretch = (age < STRETCH).then_some(age);
        } else if self.is_stretch_time() {
            self.stretch = Some(0.0);
            self.set_game(NEXT, (self.clock.day + EVERY).into());
            for ear in self.ears() {
                ear.hear(Sound::KnockPurr, -3.0, 0.7);
            }
            if self.tally(TOLD) == 0 {
                self.set_game(TOLD, 1.into());
                self.recite_all(FIRST);
            }
        }
    }

    /// Утро, срок вышел, вокруг спокойно и тихо, а увидеть есть кому.
    fn is_stretch_time(&self) -> bool {
        let is_morning = MORNING.contains(&self.clock.until_night());
        if !is_morning || self.clock.day < self.tally(NEXT) || !self.letter_news().is_cat {
            return false;
        }
        let is_quiet = !self.knock.is_ringing()
            && self.song_at().is_none()
            && !self.afar.horn.is_on()
            && !self.afar.theater.is_on();
        let sees = |cat: &Hero| cat.is_outside() && cat.nap.is_none() && !self.is_far_below(cat);
        self.has_saga()
            && !self.bell_only
            && !self.is_abandoned()
            && self.is_peaceful()
            && is_quiet
            && self.cats().any(sees)
    }
}
