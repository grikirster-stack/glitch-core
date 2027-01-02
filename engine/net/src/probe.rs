//! Карточка спрашивает игровой порт одного известного мира: обычный Ask/Here без профиля, ключа и места в игре.

use crate::{is_home, packet::Packet, wire::Post, Found, Lookup, Place, Wire, BUILD, SECOND};
use std::net::SocketAddr;

/// Дома хозяин ответит на любой вопрос, а из интернета — только на такой, который не короче ответа. Название мира из
/// 64 букв занимает до 256 байт, новая постройка соседа из 32 — до 128, остальное — ещё четыре десятка.
const FAR: usize = 448;

/// Что написано на карточке. Ошибка поиска имени — не признак того, что выключен сервер.
#[derive(Clone, Debug, PartialEq)]
pub enum Answer {
    Waiting,
    /// Имя не нашлось, или по такому адресу игра не ходит: сервер слушает только IPv4.
    NoAddress,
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
                None if self.age < 10 * SECOND => return,
                _ => {
                    self.answer = Answer::NoAddress;
                    return;
                }
            }
        }
        let Some(at) = self.at else { return };
        if !at.is_ipv4() {
            self.answer = Answer::NoAddress;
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
        let ask = Packet::Ask {
            spare: if is_home(at.ip()) { 0 } else { FAR },
        };
        match self.age {
            0 | SECOND => self.post.send(at, &ask),
            n if n == 3 * SECOND => self.post.send(at, &ask),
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
        host::THING,
        About,
    };
    use mur_glitch_core::{catalog::Item, terrain::Biome, world::Bulletin};

    const ASK: Packet = Packet::Ask { spare: 0 };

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
            news: Default::default(),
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

    /// Сервер отвечает из интернета, когда его владелец это разрешил, и ответ не длиннее вопроса даже с самым длинным
    /// названием.
    #[test]
    fn a_far_server_is_asked_with_a_question_longer_than_the_answer() {
        let air = Ether::new(Air::default());
        let (far, me) = (
            "93.184.216.34:24642".parse().unwrap(),
            "198.51.100.7:5000".parse().unwrap(),
        );
        let title = "Щ".repeat(64);
        let mut server = crate::Host::serve(air.wire_at(far), &title, 8);
        let ask = |server: &mut crate::Host| {
            let mut card = Probe::new(air.wire_at(me), Place::At(far));
            for _ in 0..6 * SECOND {
                card.step();
                server.step(Default::default(), Vec::new(), 0);
                air.tick();
            }
            card.answer().clone()
        };
        assert_eq!(ask(&mut server), Answer::Silent, "закрыт для интернета");
        server.open_worldwide();
        let Answer::Here(found) = ask(&mut server) else {
            panic!("открытый сервер молчит");
        };
        assert!(found.is_same && found.about.unwrap().title == title);

        // А самый длинный рассказ мира о себе вот такой.
        let longest = Packet::Here {
            build: BUILD,
            about: Some(About {
                id: u32::MAX,
                title: "🐱".repeat(64),
                host: String::new(),
                biome: Biome::Snow,
                day: i64::MAX,
                players: u8::MAX,
                seats: u8::MAX,
                news: Bulletin {
                    thing: "🐱".repeat(THING),
                    lacks: Some((Item::SCREEN, u32::MAX)),
                },
            }),
        };
        let question = Packet::Ask { spare: FAR }.pack();
        assert!(longest.pack().len() <= question.len());

        let six = Place::At("[2001:db8::7]:24642".parse().unwrap());
        let mut card = Probe::new(air.wire(2), six);
        card.step();
        assert_eq!(card.answer(), &Answer::NoAddress);
    }
}
