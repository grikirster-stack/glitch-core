//! Адрес мира, каким его набирают: числами или именем (`MainMenu.parse_address`, scripts/ui/main_menu.gd).

use crate::PORT;
use std::{
    collections::BTreeMap,
    net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4, ToSocketAddrs},
    sync::{
        mpsc::{channel, Receiver, TryRecvError},
        Mutex, PoisonError,
    },
    thread::spawn,
    time::{Duration, Instant},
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

/// Адреса, которые уже узнали, и когда. Имя туннеля живёт в сети считаные секунды, и узнавать его приходится снова и снова, а
/// сервер имён отвечает не каждый раз. Мир от этого никуда не делся: он там же, где был.
type Known = BTreeMap<String, (IpAddr, Instant)>;
static KNOWN: Mutex<Known> = Mutex::new(BTreeMap::new());
/// Столько верим адресу, не переспрашивая.
const FRESH: Duration = Duration::from_secs(5 * 60);
/// Столько раз спрашиваем о незнакомом имени, прежде чем сказать, что такого нет.
const TRIES: usize = 3;

/// Узнать адрес: свежий помним, давний переспросим, а не ответили — он и сгодится.
fn seek(
    name: &str,
    known: &Mutex<Known>,
    now: Instant,
    mut ask: impl FnMut(&str) -> Option<IpAddr>,
) -> Option<IpAddr> {
    let lock = || known.lock().unwrap_or_else(PoisonError::into_inner);
    let old = lock().get(name).copied();
    if let Some((at, _)) = old.filter(|(_, when)| now.duration_since(*when) < FRESH) {
        return Some(at);
    }
    let tries = if old.is_some() { 1 } else { TRIES };
    let found = (0..tries).find_map(|_| ask(name));
    if let Some(at) = found {
        lock().insert(name.to_owned(), (at, now));
    }
    found.or(old.map(|(at, _)| at))
}

/// Спросить систему. Сервер слушает только IPv4.
fn ask_system(name: &str) -> Option<IpAddr> {
    let found = (name, PORT).to_socket_addrs().ok()?;
    found.map(|at| at.ip()).find(IpAddr::is_ipv4)
}

/// Вопрос «какой адрес у этого имени?». Ответ идёт и по нескольку секунд, поэтому ждёт его отдельный поток.
pub struct Lookup(Receiver<Option<SocketAddr>>);

impl Lookup {
    pub fn new(name: String, port: u16) -> Self {
        let (tell, answer) = channel();
        spawn(move || {
            let found = seek(&name, &KNOWN, Instant::now(), ask_system);
            // Ответа могли уже и не ждать.
            let _ = tell.send(found.map(|at| (at, port).into()));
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

    /// Сервер имён отвечает не каждый раз, а знакомый мир от этого не пропадает.
    #[test]
    fn a_known_world_is_found_even_when_the_name_server_is_silent() {
        let (known, start) = (Mutex::new(Known::new()), Instant::now());
        let later = |minutes: u64| start + Duration::from_secs(60 * minutes);
        let (home, moved) = (IpAddr::from([1, 2, 3, 4]), IpAddr::from([5, 6, 7, 8]));
        let asked = std::cell::Cell::new(0);
        // Отвечает с такого раза.
        let on = |turn: usize, at: IpAddr| {
            asked.set(0);
            let asked = &asked;
            move |_: &str| {
                asked.set(asked.get() + 1);
                (asked.get() >= turn).then_some(at)
            }
        };
        let never = usize::MAX;
        assert_eq!(seek("mur", &known, start, on(never, home)), None);
        assert_eq!(asked.get(), TRIES);
        assert_eq!(seek("mur", &known, start, on(2, home)), Some(home));
        assert_eq!(asked.get(), 2);
        // Только что узнали — не спрашиваем, а другое имя спросим.
        assert_eq!(seek("mur", &known, later(4), on(1, moved)), Some(home));
        assert_eq!(asked.get(), 0);
        assert_eq!(seek("glitch", &known, later(4), on(never, home)), None);
        // Давно: переспросили, но сервер молчит — мир там же, где был. Ответил — мир мог и переехать.
        assert_eq!(seek("mur", &known, later(9), on(never, moved)), Some(home));
        assert_eq!(asked.get(), 1);
        assert_eq!(seek("mur", &known, later(9), on(1, moved)), Some(moved));
        assert_eq!(seek("mur", &known, later(10), on(never, home)), Some(moved));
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
