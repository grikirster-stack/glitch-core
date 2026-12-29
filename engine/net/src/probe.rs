//! Карточка спрашивает игровой порт одного известного мира: обычный Ask/Here без профиля, ключа и места в игре.

use crate::{is_home, packet::Packet, wire::Post, Found, Lookup, Place, Wire, BUILD, SECOND};
use std::net::SocketAddr;

/// Дома хозяин ответит на любой вопрос. Чужому вопрос пришлось бы дополнить.
const ASK: Packet = Packet::Ask { spare: 0 };

/// Что написано на карточке. Ошибка поиска имени — не признак того, что выключен сервер.
#[derive(Clone, Debug, PartialEq)]
pub enum Answer {
    Waiting,
    NoAddress,
    NotLocal,
    Silent,
    Here(Found),
}

/// Одна короткая проба. Время идёт шагами меню, поэтому стоявшее приложение не тратит весь срок сразу.
pub struct Probe {
    post: Post,
    lookup: Option<Lookup>,
    at: Option<SocketAddr>,
    age: u32,
    answer: Answer,
}

impl Probe {
    pub fn new(wire: Box<dyn Wire>, place: Place) -> Self {
        let (at, lookup) = match place {
            Place::At(at) => (Some(at), None),
            Place::Name(name, port) => (None, Some(Lookup::new(name, port))),
        };
        Self {
            post: Post::new(wire),
            lookup,
            at,
            age: 0,
            answer: Answer::Waiting,
        }
    }

    pub fn answer(&self) -> &Answer {
        &self.answer
    }

    /// Как и игру, пробу двигают шестьдесят раз в секунду. Отвечает только тот порт, который просили.
    pub fn step(&mut self) {
        if self.answer != Answer::Waiting {
            return;
        }
        if let Some(lookup) = &self.lookup {
            self.age += 1;
            match lookup.answer() {
                Some(Some(at)) => {
                    self.at = Some(at);
                    self.lookup = None;
                    self.age = 0;
                }
                None if self.age < 6 * SECOND => return,
                _ => {
                    self.answer = Answer::NoAddress;
                    return;
                }
            }
        }
        let Some(at) = self.at else { return };
        // До выпуска для интернета — только свой сервер в доверенной сети. Сюда не переносят адреса Godot.
        if !is_home(at.ip()) || !at.is_ipv4() {
            self.answer = Answer::NotLocal;
            return;
        }
        // Прочитать уже пришедшее даже на последнем шаге срока. Чужие ответы не задерживают кадр надолго.
        for _ in 0..8 {
            let Some((from, bytes)) = self.post.receive() else {
                break;
            };
            if from != at {
                continue;
            }
            if let Some(Packet::Here { build, about }) = Packet::unpack(&bytes) {
                self.answer = Answer::Here(Found {
                    at,
                    about,
                    is_same: build == BUILD,
                });
                return;
            }
        }
        match self.age {
            0 | SECOND => self.post.send(at, &ASK),
            n if n == 3 * SECOND => self.post.send(at, &ASK),
            n if n >= 5 * SECOND => self.answer = Answer::Silent,
            _ => {}
        }
        self.age += 1;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        ether::{Air, Ether},
        About,
    };
    use mur_glitch_core::terrain::Biome;

    #[test]
    fn one_card_retries_without_joining_and_uses_only_its_answer() {
        let air = Ether::new(Air::default());
        let at = Ether::address(1);
        let mut server = air.wire(1);
        let mut card = Probe::new(air.wire(2), Place::At(at));
        let mut neighbour = air.wire(3);
        let about = About {
            id: 7,
            title: "Дом".into(),
            host: String::new(),
            biome: Biome::Snow,
            day: 3,
            players: 0,
            seats: 40,
        };
        let reply = Packet::Here {
            build: BUILD,
            about: Some(about.clone()),
        }
        .pack();
        card.step();
        assert_eq!(server.receive(), Some((Ether::address(2), ASK.pack())));
        neighbour.send(Ether::address(2), &reply);
        for _ in 0..SECOND {
            card.step();
        }
        assert_eq!(card.answer(), &Answer::Waiting);
        assert_eq!(server.receive(), Some((Ether::address(2), ASK.pack())));
        server.send(Ether::address(2), &reply);
        card.step();
        assert_eq!(
            card.answer(),
            &Answer::Here(Found {
                at,
                about: Some(about),
                is_same: true
            })
        );
        for _ in 0..6 * SECOND {
            card.step();
        }
        assert!(server.receive().is_none());
    }

    #[test]
    fn a_quiet_world_and_an_older_build_are_not_the_same() {
        let air = Ether::new(Air::default());
        let at = Ether::address(1);
        let mut server = air.wire(1);
        let mut card = Probe::new(air.wire(2), Place::At(at));
        for _ in 0..6 * SECOND {
            card.step();
        }
        assert_eq!(card.answer(), &Answer::Silent);
        assert_eq!(std::iter::from_fn(|| server.receive()).count(), 3);
        let mut card = Probe::new(air.wire(2), Place::At(at));
        server.send(
            Ether::address(2),
            &Packet::Here {
                build: !BUILD,
                about: None,
            }
            .pack(),
        );
        card.step();
        assert_eq!(
            card.answer(),
            &Answer::Here(Found {
                at,
                about: None,
                is_same: false
            })
        );
    }

    #[test]
    fn public_addresses_are_not_contacted() {
        let air = Ether::new(Air::default());
        let at = "192.0.2.7:24642".parse().unwrap();
        let mut there = air.wire_at(at);
        let mut card = Probe::new(air.wire(2), Place::At(at));
        card.step();
        assert_eq!(card.answer(), &Answer::NotLocal);
        assert!(there.receive().is_none());
    }
}
