//! Адрес мира, каким его набирают: числами или именем (`MainMenu.parse_address`, scripts/ui/main_menu.gd).

use crate::PORT;
use std::{
    net::{Ipv4Addr, SocketAddr, SocketAddrV4, ToSocketAddrs},
    sync::mpsc::{channel, Receiver, TryRecvError},
    thread::spawn,
};

#[derive(Clone, Debug, PartialEq)]
pub enum Place {
    At(SocketAddr),
    /// Имя, по которому адрес ещё надо узнать, и порт.
    Name(String, u16),
}

impl Place {
    /// Разобрать адрес: `192.168.1.5`, `имя:порт` или ссылку целиком. Порт игры можно не писать.
    pub fn read(typed: &str) -> Option<Self> {
        let typed = typed.split_once("://").map_or(typed, |(_, rest)| rest);
        let typed = typed.split('/').next()?.trim();
        let home = typed
            .parse()
            .map(|ip: Ipv4Addr| SocketAddrV4::new(ip, PORT));
        if let Ok(at) = home.or_else(|_| typed.parse()) {
            return (at.port() > 0).then(|| Self::At(at.into()));
        }
        let (name, port) = match typed.split_once(':') {
            Some((name, port)) => (name, port.parse().ok().filter(|&port| port > 0)?),
            None => (typed, PORT),
        };
        let fits = |letter: u8| letter.is_ascii_alphanumeric() || letter == b'-';
        let is_part = |part: &str| {
            (1..64).contains(&part.len())
                && part.bytes().all(fits)
                && !part.starts_with('-')
                && !part.ends_with('-')
        };
        let is_number = name.split('.').all(|part| part.parse::<u32>().is_ok());
        let is_name = name.len() < 254 && !is_number && name.split('.').all(is_part);
        is_name.then(|| Self::Name(name.to_ascii_lowercase(), port))
    }

    /// Найти адрес в письме: слово с точкой внутри.
    pub fn find(text: &str) -> Option<String> {
        let words = text.split_whitespace().map(|word| {
            let is_edge = |letter: char| !letter.is_ascii_alphanumeric();
            word.trim_matches(is_edge)
        });
        let mut words = words.filter(|word| word.contains('.') && Self::read(word).is_some());
        words.next().map(str::to_owned)
    }
}

/// Вопрос «какой адрес у этого имени?». Ответ идёт и по нескольку секунд, поэтому ждёт его отдельный поток.
pub struct Lookup(Receiver<Option<SocketAddr>>);

impl Lookup {
    pub fn new(name: String, port: u16) -> Self {
        let (tell, answer) = channel();
        spawn(move || {
            let found = (name.as_str(), port).to_socket_addrs().ok();
            // Ответа могли уже и не ждать.
            let _ = tell.send(found.and_then(|mut found| found.find(SocketAddr::is_ipv4)));
        });
        Self(answer)
    }

    /// `None` — ответа ещё нет, `Some(None)` — такого имени тоже.
    pub fn answer(&self) -> Option<Option<SocketAddr>> {
        match self.0.try_recv() {
            Ok(answer) => Some(answer),
            Err(TryRecvError::Empty) => None,
            Err(TryRecvError::Disconnected) => Some(None),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn an_address_is_numbers_a_name_or_a_link() {
        let at = |at: &str| Some(Place::At(at.parse().unwrap()));
        let name = |name: &str, port| Some(Place::Name(name.into(), port));
        for (typed, place) in [
            ("192.168.1.5", at("192.168.1.5:24662")),
            (" 10.0.0.7:5 ", at("10.0.0.7:5")),
            ("udp://26.1.2.3:24663/", at("26.1.2.3:24663")),
            (
                "Woody-Vie.tun.ply.gg:51164",
                name("woody-vie.tun.ply.gg", 51164),
            ),
            ("https://mur.example/join?x=1", name("mur.example", PORT)),
            ("DESKTOP-7", name("desktop-7", PORT)),
            ("", None),
            ("192.168.1", None),
            ("192.168.1.256", None),
            ("10.0.0.7:0", None),
            ("10.0.0.7:65536", None),
            ("mur.example:порт", None),
            ("-mur.example", None),
            ("mur..example", None),
            (":24662", None),
            ("::1", None),
            ("мур.рф", None),
        ] {
            assert_eq!(Place::read(typed), place, "{typed}");
        }
        let letter = "Привет. Мой мир: mur.example:24663, заходи!";
        assert_eq!(Place::find(letter).as_deref(), Some("mur.example:24663"));
        assert_eq!(Place::find("просто слова. И ещё."), None);
    }

    #[test]
    fn a_name_turns_into_an_address() {
        let lookup = Lookup::new("localhost".into(), 5);
        let answer = (0..1000).find_map(|_| {
            std::thread::sleep(Duration::from_millis(10));
            lookup.answer()
        });
        assert_eq!(answer, Some(Some(([127, 0, 0, 1], 5).into())));
    }
}
