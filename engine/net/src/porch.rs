//! Крыльцо: кого из стучащихся пускать дальше.
//!
//! Адрес отправителя в пакете UDP пишут какой угодно. Поверь ему хозяин на слово — и выслал бы мир в сто килобайт на
//! чужой компьютер. Поэтому на первый стук он отвечает пропуском, числом из адреса и номера встречи, и ничего о госте не
//! запоминает. Кто вернул пропуск, до того ответ дошёл — значит, адрес его.

use crate::{sip, wire::is_home, SECOND};
use std::{
    collections::VecDeque,
    hash::{BuildHasher, RandomState},
    net::{IpAddr, SocketAddr},
};

/// Пропуск годится столько шагов и ещё столько же, пока не сменится следующий.
const LIFE: u32 = 10 * SECOND;
/// С одного чужого адреса входят столько раз за столько шагов. Из-за общего адреса мобильной сети это бывают и разные
/// игроки, поэтому с запасом.
const VISITS: usize = 16;
const VISITS_FOR: u32 = 60 * SECOND;
/// Скольких вошедших помним.
const MEMORY: usize = 1024;

pub(crate) struct Porch {
    key: [u64; 2],
    steps: u32,
    visits: VecDeque<(IpAddr, u32)>,
}

impl Porch {
    pub fn new() -> Self {
        Self {
            key: [1u8, 2].map(|half| RandomState::new().hash_one(half)),
            steps: 0,
            visits: VecDeque::new(),
        }
    }

    pub fn step(&mut self) {
        self.steps = self.steps.wrapping_add(1);
        let is_old = |at: u32| self.steps.wrapping_sub(at) > VISITS_FOR;
        while self.visits.front().is_some_and(|&(_, at)| is_old(at)) {
            self.visits.pop_front();
        }
    }

    pub fn pass(&self, to: SocketAddr, session: u32) -> u64 {
        self.pass_at(self.steps / LIFE, to, session)
    }

    pub fn fits(&self, pass: u64, from: SocketAddr, session: u32) -> bool {
        let now = self.steps / LIFE;
        let mut terms = [now, now.wrapping_sub(1)].into_iter();
        terms.any(|term| self.pass_at(term, from, session) == pass)
    }

    /// Ноль — это «пропуска ещё нет».
    fn pass_at(&self, term: u32, whose: SocketAddr, session: u32) -> u64 {
        let words = format!("{term} {session} {whose}");
        sip(self.key, words.as_bytes()).max(1)
    }

    /// Впустить с этого адреса ещё одного. Своих не считаем, а чужой, который входит и выходит без конца, подождёт.
    pub fn lets_in(&mut self, from: IpAddr) -> bool {
        if is_home(from) {
            return true;
        }
        let same = self.visits.iter().filter(|(known, _)| *known == from);
        if same.count() >= VISITS {
            return false;
        }
        if self.visits.len() >= MEMORY {
            self.visits.pop_front();
        }
        self.visits.push_back((from, self.steps));
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pass_belongs_to_one_address_and_one_knock_and_grows_old() {
        let mut porch = Porch::new();
        let at = |at: &str| at.parse::<SocketAddr>().unwrap();
        let here = at("5.6.7.8:1000");
        let pass = porch.pass(here, 7);
        assert!(porch.fits(pass, here, 7));
        for other in ["5.6.7.8:1001", "5.6.7.9:1000"] {
            assert!(!porch.fits(pass, at(other), 7));
        }
        assert!(!porch.fits(pass, here, 8) && !porch.fits(0, here, 7));
        assert!(
            !Porch::new().fits(pass, here, 7),
            "у каждого мира ключ свой"
        );
        (0..LIFE).for_each(|_| porch.step());
        assert!(porch.fits(pass, here, 7));
        (0..LIFE).for_each(|_| porch.step());
        assert!(!porch.fits(pass, here, 7));
    }

    #[test]
    fn one_strange_address_does_not_come_in_without_end() {
        let mut porch = Porch::new();
        let [stranger, other, own] =
            [[5, 6, 7, 8], [5, 6, 7, 9], [192, 168, 1, 5]].map(IpAddr::from);
        let count = |porch: &mut Porch, from| (0..100).filter(|_| porch.lets_in(from)).count();
        assert_eq!(count(&mut porch, stranger), VISITS);
        assert_eq!(count(&mut porch, other), VISITS);
        assert_eq!(count(&mut porch, own), 100);
        (0..=VISITS_FOR).for_each(|_| porch.step());
        assert!(porch.lets_in(stranger));
    }
}
