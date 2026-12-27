//! Перо в лапах (`_wave_feather` и `_feather_dozen` из scripts/entities/player.gd, ADR-025): им
//! взмахивают, куда бы ни смотрел курсор, и пока котик птичка, лапы у него заняты.

use super::{GameWorld, Input};
use crate::{
    catalog::{
        balance::{ELYTRA_FEATHERS, FEATHER_TIME},
        Item,
    },
    hero::Plume,
    sound::Sound,
};

impl GameWorld {
    /// Взмахнуть пером из лапы.
    pub(super) fn wave_feather(&mut self) {
        self.spend_placed();
        if self.hero.turn_bird(FEATHER_TIME) {
            self.ear.hear_wings(false);
        }
        self.hero.feats.plume = Some(Plume::Waved);
        self.note_bird();
        self.hear(Sound::Pickup, -6.0, 1.9);
    }

    /// У птички вместо лап крылья, зато на Q у неё «Плюх». Кнопки, зажатые с самого взмаха, потом не
    /// считаются нажатыми заново: второе перо само не взмахнёт.
    pub(super) fn rest_paws(&mut self, input: Input) {
        if input.pulse && !self.pulsing && self.hero.reload <= 0.0 && !input.busy {
            self.drop_splash();
        }
        self.paws.release();
        self.paws.hold(input.hands.place);
        self.key.wait(input.touch);
        (self.taking, self.pulsing) = (input.take, input.pulse);
    }

    pub(super) fn feathers(&self) -> u32 {
        self.bag.count_of(Item::FEATHER)
    }

    /// Перьев набралась дюжина: из них можно сшить элитры. Говорим раз на набор и тому, у кого элитр
    /// нет. `before` — сколько перьев было до этой находки.
    pub(super) fn count_feathers(&mut self, before: u32) {
        let dozen = ELYTRA_FEATHERS as u32;
        let gathered = before < dozen && self.feathers() >= dozen;
        if gathered && !self.has_wings() && !self.is_workshop() {
            let words = "Дюжина перьев! Из них можно сшить элитры — открой рюкзак, рецепт уже там.";
            self.said.push(words.into());
        }
    }
}
