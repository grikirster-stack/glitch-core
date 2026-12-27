//! Кто рядом играет: спрашиваем всю домашнюю сеть, а хозяева отвечают лично.

use crate::{
    packet::{About, Packet},
    wire::{own_address, Post, Wire},
    BUILD, PORT, PORTS, SECOND,
};
use std::net::{Ipv4Addr, SocketAddr};

/// Спрашиваем раз в столько шагов. Кто за столько не ответил, того больше нет.
const AGAIN: u32 = SECOND * 3 / 2;
const GONE: u32 = 4 * SECOND;

/// Мир, в который пускают.
#[derive(Clone, Debug, PartialEq)]
pub struct Found {
    pub at: SocketAddr,
    /// `None` — такая сборка рассказывает о себе иначе.
    pub about: Option<About>,
    /// Та ли там сборка, что и здесь.
    pub is_same: bool,
}

pub struct Search {
    post: Post,
    targets: Vec<Ipv4Addr>,
    /// Миры и шаг, на котором о них слышали.
    found: Vec<(Found, u32)>,
    tick: u32,
}

impl Search {
    pub fn new(wire: Box<dyn Wire>) -> Self {
        // Второй мир на этом же устройстве тоже считается.
        let mut targets = vec![Ipv4Addr::BROADCAST, Ipv4Addr::LOCALHOST];
        if let Some(own) = own_address() {
            // Маску система не отдаёт. Дома она такая.
            let [a, b, c, _] = own.octets();
            targets.push(Ipv4Addr::new(a, b, c, 255));
        }
        Self {
            post: Post::new(wire),
            targets,
            found: Vec::new(),
            tick: 0,
        }
    }

    /// Прошёл шаг.
    pub fn step(&mut self) {
        // Первый вопрос мог потеряться, поэтому второй идёт скоро.
        if self.tick.is_multiple_of(AGAIN) || self.tick == SECOND / 2 {
            for &target in &self.targets {
                for port in PORT..PORT + PORTS {
                    self.post.send((target, port).into(), &Packet::Ask);
                }
            }
        }
        self.tick += 1;
        while let Some((at, packet)) = self.post.receive() {
            let Some(Packet::Here { build, about }) = Packet::unpack(&packet) else {
                continue;
            };
            let is_same = build == BUILD;
            let found = Found { at, about, is_same };
            let mut known = self.found.iter_mut();
            match known.find(|(known, _)| known.at == at) {
                Some(known) => *known = (found, self.tick),
                None => self.found.push((found, self.tick)),
            }
        }
        self.found.retain(|(_, heard)| self.tick - heard <= GONE);
    }

    /// Миры рядом. Сначала те, где можно поиграть.
    pub fn found(&self) -> Vec<&Found> {
        let mut found: Vec<_> = self.found.iter().map(|(found, _)| found).collect();
        found.sort_by_key(|found| (!found.is_same, found.at));
        found
    }
}
