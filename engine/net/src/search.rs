//! Кто рядом играет: спрашиваем всю домашнюю сеть, а хозяева отвечают лично.

use crate::{
    packet::{About, Packet},
    wire::{own_address, Post, Wire},
    BUILD, PORT, PORTS, SECOND, SERVER,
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

impl Found {
    /// Отдельный мир в своей сети, а не открытая игра друга. Даже проба ему не занимает места.
    pub fn nearby_server(&self) -> bool {
        self.at.is_ipv4()
            && crate::is_home(self.at.ip())
            && self.about.as_ref().is_some_and(|a| a.host.is_empty())
    }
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
                for port in (PORT..PORT + PORTS).chain([SERVER]) {
                    self.post
                        .send((target, port).into(), &Packet::Ask { spare: 0 });
                }
            }
        }
        self.tick += 1;
        while let Some((at, packet)) = self.post.receive() {
            let Some(Packet::Here { build, about }) = Packet::unpack(&packet) else {
                continue;
            };
            let is_same = build == BUILD;
            // Мир на этом же устройстве отвечает и с `127.0.0.1`, и со своего адреса.
            let id = about.as_ref().map(|about| about.id);
            let is_known = |(known, _): &(Found, u32)| {
                let twin = known.about.as_ref().map(|about| about.id);
                known.at == at || id.is_some() && id == twin
            };
            let place = self.found.iter().position(is_known);
            let at = place.map_or(at, |i| self.found[i].0.at);
            let news = (Found { at, about, is_same }, self.tick);
            match place {
                Some(i) => self.found[i] = news,
                None => self.found.push(news),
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

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::terrain::Biome;

    struct Answers(Vec<(SocketAddr, Vec<u8>)>);

    impl Wire for Answers {
        fn send(&mut self, _: SocketAddr, _: &[u8]) {}

        fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
            self.0.pop()
        }
    }

    #[test]
    fn a_world_heard_from_two_addresses_is_one_world() {
        let answer = |at: &str, id: u32, build: u32| {
            let about = About {
                id,
                title: "Норка".into(),
                host: "Мура".into(),
                biome: Biome::Snow,
                day: 1,
                players: 1,
                seats: 4,
                news: Default::default(),
            };
            let about = Some(about);
            (at.parse().unwrap(), Packet::Here { build, about }.pack())
        };
        let answers = vec![
            answer("192.168.1.5:24662", 7, BUILD),
            answer("127.0.0.1:24662", 7, BUILD),
            answer("192.168.1.5:24663", 8, BUILD),
            answer("192.168.1.6:24662", 9, !BUILD),
        ];
        let mut search = Search::new(Box::new(Answers(answers)));
        search.step();
        let found: Vec<_> = search.found().iter().map(|found| found.at).collect();
        let seen = ["127.0.0.1:24662", "192.168.1.5:24663", "192.168.1.6:24662"];
        assert_eq!(found, seen.map(|at| at.parse().unwrap()));
    }
}
