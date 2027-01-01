//! Кто стучался, а в мир не попал. Гостю об этом говорят коротко, а причину узнаёт владелец сервера из журнала.

use crate::packet::Refusal;
use std::{
    collections::{BTreeMap, VecDeque},
    mem::take,
};

/// Почему гость не вошёл.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum Rebuff {
    /// Ему ответили, почему нельзя.
    Refused(Refusal),
    /// В дверях толпа, и его стук пропустили мимо ушей. Постучится ещё — может и войти.
    Crowd,
    /// Постучался, но представиться не успел: пропала связь.
    Vanished,
    /// Прислал то, чего игра этой версии не шлёт. За это вылетает и тот, кто уже играл.
    Garbled,
}

/// Счёт тех, кто не вошёл.
#[derive(Default)]
pub(crate) struct Rebuffs {
    counts: BTreeMap<Rebuff, u32>,
    /// Кого уже посчитали: ответ мог потеряться, и тот же гость постучится снова.
    last: VecDeque<u32>,
}

impl Rebuffs {
    pub fn note(&mut self, session: u32, why: Rebuff) {
        /// Скольких последних помним.
        const MEMORY: usize = 64;
        if self.last.contains(&session) {
            return;
        }
        if self.last.len() >= MEMORY {
            self.last.pop_front();
        }
        self.last.push_back(session);
        let count = self.counts.entry(why).or_default();
        *count = count.saturating_add(1);
    }

    /// Сколько их с прошлого раза, по причинам.
    pub fn take(&mut self) -> BTreeMap<Rebuff, u32> {
        take(&mut self.counts)
    }
}
