//! Перо и зелье в лапах (`_wave_hand`, `_wave_feather` и `_feather_dozen` из
//! scripts/entities/player.gd, ADR-025): пером взмахивают, а зелье пьют, куда бы ни смотрел курсор.
//! Птичке, мышке, улитке и мячику держать лапами нечего.

use super::{GameWorld, Input, Potion};
use crate::{
    catalog::{
        balance::{ELYTRA_FEATHERS, FEATHER_TIME},
        Form, Item, Place as Use,
    },
    hero::Plume,
    sound::Sound,
};

impl GameWorld {
    /// Взмахнуть пером или выпить зелье из лапы.
    pub(super) fn wave_held(&mut self) {
        let held = self.catalog.item(self.bag.selected_stack().item).place;
        match held {
            Use::Wave(Form::Bird) => self.wave_feather(),
            Use::Wave(form) => self.drink(form),
            _ => {}
        }
    }

    fn wave_feather(&mut self) {
        if let Some(body) = self.hero.shape.body {
            self.potions.push(Potion::Feather(body));
            return;
        }
        self.spend_placed();
        if self.hero.turn_bird(FEATHER_TIME) {
            self.hear_wings(false);
        }
        self.hero.feats.plume = Some(Plume::Waved);
        self.note_bird();
        self.hear(Sound::Pickup, -6.0, 1.9);
    }

    /// У птички вместо лап крылья, зато на Q у неё «Плюх». Мышка, улитка и мячик могут выпить ещё одно
    /// зелье, а с чужой головой — рычать и чихать. Заколдованные склянкой копают и бросают: иначе
    /// «Расколдунчик» им не собрать. Кнопки, зажатые с самого взмаха, потом не считаются нажатыми
    /// заново: второе перо само не взмахнёт.
    pub(super) fn rest_paws(&mut self, input: Input) {
        let is_bird = self.hero.is_bird();
        if is_bird {
            let presses = input.pulse && !core::mem::replace(&mut self.pulsing, input.pulse);
            if presses && !input.busy && self.hero.reload <= 0.0 {
                self.drop_splash();
            }
        }
        let is_free = !is_bird && !input.busy && self.hero.ride.is_none() && !self.hero.indoors;
        let works = is_free && self.hero.shape.curse.is_some();
        let drinks = input.hands.place && !self.paws.is_holding();
        if works {
            self.use_hands(input);
        } else {
            self.paws.release();
            self.paws.hold(input.hands.place);
        }
        self.key.wait(input.touch);
        self.taking = input.take;
        if is_free && input.pulse && self.hero.voice().is_some() {
            self.reply = self.pulse();
        }
        if drinks && is_free && !works {
            self.wave_held();
        }
    }

    /// Перьев набралась дюжина: из них можно сшить элитры. Говорим раз на набор и тому, у кого элитр
    /// нет.
    pub(super) fn count_feathers(&mut self) {
        let dozen = ELYTRA_FEATHERS as u32;
        let found = self.picked().filter(|stack| stack.item == Item::FEATHER);
        let found: u32 = found.map(|stack| stack.count).sum();
        let feathers = self.bag.count_of(Item::FEATHER);
        let gathered = feathers >= dozen && feathers - found < dozen;
        if gathered && !self.has_wings() && !self.is_workshop() {
            let words = "Дюжина перьев! Из них можно сшить элитры — открой рюкзак, рецепт уже там.";
            self.said.push(words.into());
        }
    }
}
