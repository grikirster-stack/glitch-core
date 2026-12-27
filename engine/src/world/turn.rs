//! Ход сетевой игры (ADR-041). Хост, гости и сервер играют одни и те же ходы по порядку, поэтому мир у
//! всех один. Своего котика клиент показывает впереди мира: ввод ещё в пути, а куда он приведёт, видно и
//! сейчас.

use super::{Command, GameWorld, Guest, Input, Outcome, STEP};
use crate::{
    hero::{Hero, Traits},
    state::State,
};
use alloc::{boxed::Box, vec::Vec};

/// Кто пришёл играть и кто вышел.
#[derive(Clone, Debug, State)]
pub enum Crossing {
    Join(Box<Guest>),
    /// Номер профиля.
    Part(i64),
}

/// Всё, что случилось с игроками за один шаг мира.
#[derive(Clone, Debug, Default)]
pub struct Turn {
    /// Который час у хозяина мира, секунды Unix.
    pub unix: i64,
    pub crossings: Vec<Crossing>,
    /// Что держал каждый, по местам. Места считаем уже с теми, кто вошёл.
    pub inputs: Vec<Input>,
    /// Дела из окон по порядку и место того, кто о них просил.
    pub deeds: Vec<(usize, Command)>,
}

impl GameWorld {
    /// Сыграть ход. В ответе — чем кончились дела.
    pub fn take_turn(&mut self, turn: &Turn) -> Vec<(usize, Command, Outcome)> {
        self.unix = turn.unix;
        for crossing in &turn.crossings {
            match crossing {
                Crossing::Join(guest) => drop(self.join(Guest::clone(guest))),
                Crossing::Part(uid) => self.part(*uid),
            }
        }
        self.play_turn(&turn.inputs);
        // Окно ждёт ответа, а новости шага он бы стёр. Поэтому дела идут за ним.
        let deeds = turn.deeds.iter().filter(|(who, _)| *who < self.players());
        let deeds: Vec<_> = deeds.copied().collect();
        let fulfil = |(who, command)| {
            let outcome = self.as_cat(who, |world| world.fulfil(command));
            (who, command, outcome)
        };
        deeds.into_iter().map(fulfil).collect()
    }

    /// Где окажется котик, чей ход, когда мир дойдёт до этого ввода. Мир при этом стоит, поэтому ямы
    /// и блоки берутся нынешние.
    pub fn foresee<'a>(&self, inputs: impl IntoIterator<Item = &'a Input>) -> Hero {
        let mut hero = self.hero;
        for input in inputs {
            hero.recover(&self.traits, STEP);
            self.stride(&mut hero, input);
        }
        hero
    }

    /// Один шаг тела под этим вводом.
    pub(super) fn stride(&self, hero: &mut Hero, input: &Input) {
        // Пока он копает, на ступеньки сам не запрыгивает.
        let digs = input.hands.dig || self.paws.progress > 0.;
        let traits = Traits {
            auto_step: self.traits.auto_step && !digs,
            lives: self.has_spare_life(),
            gear: self.bag.selected_stack().item.ski_gear(),
            wings: self.has_wings(),
            ..self.traits
        };
        hero.hold_feather(&self.space(), STEP);
        hero.go(&self.space(), self, &traits, input.keys, STEP);
    }
}
