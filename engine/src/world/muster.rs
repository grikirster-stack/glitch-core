//! Котики одного мира как команда (`NetTeam`, ADR-002 § 4.8). На перекличке один зовёт, остальные отзываются
//! зелёным огоньком на макушке. Двойник отозваться не может, и огонёк у него красный. А удар лапой по другу
//! ему не вредит, только лапа потом секунду отдыхает.

use super::{GameWorld, Input, STEP};
use crate::{
    catalog::balance::{MP_FRIENDLY_SLASH_CD, MP_ROLLCALL_COOLDOWN, MP_ROLLCALL_LIGHT},
    math::ceil,
    paws::REACH,
    sound::Sound,
    state::State,
};
use alloc::format;

/// Столько секунд ждут ответа.
const WINDOW: f64 = 6.0;
/// Ближе стольких точек от друга удар приходится по нему.
const NEAR: f64 = 20.0;

/// Что котик помнит о перекличке.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Answer {
    given: bool,
    /// Сколько секунд ещё горит его зелёный огонёк.
    lit: f64,
    /// Через сколько можно звать самому.
    rest: f64,
}

impl GameWorld {
    /// Огонёк на макушке котика, чей ход: отозвался он или молчит. `None` — огонёк не горит.
    pub fn lamp(&self) -> Option<bool> {
        let answered = self.answer.lit > 0.0;
        let burns = !self.hero.is_dead() && (answered || self.roll_call > 0.0);
        burns.then_some(answered)
    }

    /// Сколько секунд ещё гореть зелёному огоньку и сколько нельзя звать самому.
    pub fn roll_call_clock(&self) -> (f64, f64) {
        (self.answer.lit, self.answer.rest)
    }

    /// Позвать всех, а если уже зовут — отозваться.
    pub(super) fn answer_roll_call(&mut self) {
        if !self.is_open_to_friends() || self.hero.is_dead() {
            return;
        }
        let Answer { given, rest, .. } = self.answer;
        let rest = if self.roll_call > 0.0 {
            if given {
                return;
            }
            rest
        } else if rest > 0.0 {
            return self
                .said
                .push(format!("Перекличка — через {} с", ceil(rest)));
        } else {
            self.each_cat(|world| world.answer.given = false);
            self.roll_call = WINDOW;
            self.tell_all(&format!("{}: перекличка! G - ответить", self.shown_nick()));
            MP_ROLLCALL_COOLDOWN
        };
        self.answer = Answer {
            given: true,
            lit: MP_ROLLCALL_LIGHT,
            rest,
        };
    }

    /// Прошёл шаг. Зовём после хода котиков и теней: лапа, которая уже ударила тень, по другу не попадёт.
    pub(super) fn mind_friends(&mut self, inputs: &[Input]) {
        if !self.is_open_to_friends() {
            return;
        }
        self.talk.time += STEP;
        let wait = |left: &mut f64| *left = (*left - STEP).max(0.0);
        wait(&mut self.roll_call);
        self.each_cat(|world| {
            wait(&mut world.answer.lit);
            wait(&mut world.answer.rest);
        });
        for (who, input) in inputs.iter().enumerate().take(self.players()) {
            self.as_cat(who, |world| world.pat_friend(input));
        }
    }

    fn pat_friend(&mut self, input: &Input) {
        let at = input.hands.at;
        let swings = input.hands.dig && !input.busy && self.hero.claws <= 0.0;
        if !swings || self.hero.is_dead() || at.distance_to(self.hero.position) > REACH {
            return;
        }
        let near = |&who: &usize| {
            let friend = self.cat(who);
            !friend.is_dead() && friend.position.distance_to(at) < NEAR
        };
        let mut friends = (0..self.players()).filter(|&who| who != self.seated());
        let Some(friend) = friends.find(near) else {
            return;
        };
        let nick = self.as_cat(friend, |world| world.shown_nick());
        self.said.push(format!("Свой: {nick}"));
        self.hero.claws = MP_FRIENDLY_SLASH_CD;
        self.hear(Sound::Place, -4.0, 1.7);
    }
}
