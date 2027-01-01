//! Игра вместе, какой её видит клиент: всё равно, хозяин он или гость.

use crate::{Host, Traffic, Visit};
use mur_glitch_core::world::{Command, GameWorld, Input, Pending, Turn};

/// Что делать с миром дальше.
#[derive(Debug)]
pub enum Next {
    /// Взять мир из снимка: `GameWorld::from_snapshot`, а во время игры — `GameWorld::renew`.
    World(Vec<u8>),
    /// Сыграть ход: `GameWorld::take_turn`.
    Turn(Turn),
}

pub enum Link {
    Host(Host),
    Visit(Visit),
}

impl Link {
    /// Прошёл шаг. `input` и `deeds` — что сделал свой котик, `unix` — который час на этом устройстве.
    pub fn step(&mut self, input: Input, deeds: Vec<Command>, unix: i64) {
        match self {
            Self::Host(host) => host.step(input, deeds, unix),
            Self::Visit(visit) => visit.step(input, deeds),
        }
    }

    /// Что пора сыграть на этом шаге. Спрашивают, пока отвечает.
    pub fn due(&mut self) -> Option<Next> {
        match self {
            Self::Host(host) => host.due(),
            Self::Visit(visit) => visit.due(),
        }
    }

    /// Мир сделал то, что велел [`Link::due`].
    pub fn played(&mut self, world: &mut GameWorld) {
        match self {
            Self::Host(host) => host.played(world),
            Self::Visit(visit) => visit.played(world),
        }
    }

    /// Свой ввод, до которого мир ещё не дошёл: по нему своего котика показывают впереди.
    pub fn ahead(&self) -> impl Iterator<Item = &Pending> {
        match self {
            Self::Host(_) => None,
            Self::Visit(visit) => Some(visit.ahead()),
        }
        .into_iter()
        .flatten()
    }

    /// Номер профиля своего котика в мире.
    pub fn uid(&self) -> i64 {
        match self {
            Self::Host(_) => 0,
            Self::Visit(visit) => visit.uid(),
        }
    }

    /// Пожаловаться серверу. У хозяина мира жалобу некому передать: дома взрослый рядом.
    pub fn report(&mut self, report: &crate::Report) {
        if let Self::Visit(visit) = self {
            visit.report(report);
        }
    }

    /// Попрощаться: остальные узнают сразу, а не через десять секунд тишины.
    pub fn leave(&mut self) {
        match self {
            Self::Host(host) => host.close(),
            Self::Visit(visit) => visit.leave(),
        }
    }

    pub fn traffic(&self) -> Traffic {
        match self {
            Self::Host(host) => host.traffic(),
            Self::Visit(visit) => visit.traffic(),
        }
    }
}
