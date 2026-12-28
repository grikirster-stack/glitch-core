//! Дверь в интернет: просим роутер пускать к нам друзей из других домов (UPnP, scripts/net/port_opener.gd).
//! Роутер отвечает не сразу, а иногда и никогда, поэтому разговор идёт в своём потоке.

use crate::{is_home, own_address, PORT, PORTS};
use std::{
    io::{Read, Write},
    net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4, TcpStream, UdpSocket},
    sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender},
    thread::spawn,
    time::{Duration, Instant},
};

/// Столько ищем роутер и столько ждём каждого его ответа.
const SEARCH: Duration = Duration::from_millis(if cfg!(test) { 500 } else { 3000 });
const ANSWER: Duration = Duration::from_secs(3);
/// На столько секунд просим дверь и как часто о ней напоминаем. Игра упадёт — роутер закроет её сам.
const LEASE: u32 = 60 * 60;
const REMIND: Duration = Duration::from_secs(10 * 60);
/// Дольше этого за собой не закрываем: игрок уже уходит.
const GOODBYE: Duration = Duration::from_secs(1);
/// Длиннее этого роутеры не отвечают.
const LONGEST: u64 = 1 << 18;
/// Здесь роутеры слушают, кто их ищет.
const SEEK: SocketAddr = SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::new(239, 255, 255, 250), 1900));

/// Чем кончился разговор с роутером.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Passage {
    Asking,
    Open(Gate),
    Shut(Trouble),
}

/// Открытая дверь.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Gate {
    /// По этому адресу мир видно из интернета.
    pub at: SocketAddrV4,
    /// Адрес роутера дома. Иной подписывает им всех, кто пришёл через дверь.
    pub router: Ipv4Addr,
}

impl Gate {
    /// Порт на роутере взрослый открыл сам, а игре назвал внешний адрес дома. `None` — это домашний адрес,
    /// снаружи по нему не войти.
    pub fn by_hand(ip: Ipv4Addr, port: u16) -> Option<Self> {
        let [a, b, c, _] = own_address().unwrap_or(Ipv4Addr::LOCALHOST).octets();
        is_public(ip).then(|| Self {
            at: SocketAddrV4::new(ip, port),
            // Какой адрес у роутера, спросить некого. Обычно он первый в своей сети.
            router: Ipv4Addr::new(a, b, c, 1),
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Trouble {
    /// Роутер не отзывается: UPnP в нём выключен, или его нет.
    Silent,
    /// Отозвался, но дверь не открыл.
    Refused,
    /// Открыл, а толку нет: у провайдера один адрес на много домов.
    Shared,
}

pub struct Door {
    news: Receiver<Passage>,
    passage: Passage,
    /// Пока он цел, дверь открыта.
    stop: Option<Sender<()>>,
}

impl Door {
    /// Попросить роутер пускать друзей на этот порт.
    pub fn open(port: u16) -> Self {
        Self::ask(port, SEEK, REMIND)
    }

    /// Дверь, о которой уже всё известно: роутера за ней нет. Нужна тестам и картинкам.
    pub fn known(passage: Passage) -> Self {
        Self {
            news: channel().1,
            passage,
            stop: None,
        }
    }

    fn ask(port: u16, seek: SocketAddr, remind: Duration) -> Self {
        let (tell, news) = channel();
        let (stop, stopped) = channel();
        spawn(move || {
            // Ответа могли уже и не ждать, поэтому ошибки отправки не важны.
            let (mut gate, router) = match unlock(port, seek) {
                Ok(open) => open,
                Err(trouble) => {
                    let _ = tell.send(Passage::Shut(trouble));
                    return;
                }
            };
            let _ = tell.send(Passage::Open(gate));
            while stopped.recv_timeout(remind) == Err(RecvTimeoutError::Timeout) {
                let _ = router.unlock(port, gate.at.port());
                // Провайдер мог сменить адрес, и прежний код уже никуда не ведёт.
                if let Some(ip) = router.address().filter(|&ip| is_public(ip)) {
                    gate.at.set_ip(ip);
                    let _ = tell.send(Passage::Open(gate));
                }
            }
            router.lock(gate.at.port());
        });
        Self {
            news,
            passage: Passage::Asking,
            stop: Some(stop),
        }
    }

    pub fn passage(&mut self) -> Passage {
        if let Some(passage) = self.news.try_iter().last() {
            self.passage = passage;
        }
        self.passage
    }
}

impl Drop for Door {
    /// Закрыть за собой. Роутер ещё не ответил — поток закроет дверь без нас.
    fn drop(&mut self) {
        self.stop = None;
        if self.passage() != Passage::Asking {
            // Новостей больше не будет: так узнаём, что поток кончился.
            while self.news.recv_timeout(GOODBYE).is_ok() {}
        }
    }
}

fn unlock(port: u16, seek: SocketAddr) -> Result<(Gate, Router), Trouble> {
    let mut trouble = Trouble::Silent;
    for router in Routers::new(seek).flatten() {
        if trouble == Trouble::Silent {
            trouble = Trouble::Refused;
        }
        // Тот же порт мог занять ещё один мир в этом доме.
        let ports = (0..PORTS).map(|i| PORT + (port.wrapping_sub(PORT) + i) % PORTS);
        let mut answers = ports.map(|outside| (outside, router.unlock(port, outside)));
        let free = answers.find(|(_, answer)| *answer != Err(TAKEN));
        let Some((outside, Ok(()))) = free else {
            continue;
        };
        match router.address() {
            Some(ip) if is_home(ip.into()) => trouble = Trouble::Shared,
            Some(ip) if is_public(ip) => {
                let gate = Gate {
                    at: SocketAddrV4::new(ip, outside),
                    router: *router.at.ip(),
                };
                return Ok((gate, router));
            }
            _ => {}
        }
        router.lock(outside);
    }
    Err(trouble)
}

/// Можно ли войти по этому адресу из интернета. Нули роутер называет, когда сам без сети.
fn is_public(ip: Ipv4Addr) -> bool {
    !is_home(ip.into()) && !ip.is_unspecified()
}

/// Роутеры, которые отозвались: у каждого его службы.
struct Routers {
    socket: Option<UdpSocket>,
    until: Instant,
    known: Vec<String>,
}

impl Routers {
    fn new(seek: SocketAddr) -> Self {
        let own = if seek.ip().is_loopback() {
            Ipv4Addr::LOCALHOST
        } else {
            Ipv4Addr::UNSPECIFIED
        };
        let socket = UdpSocket::bind((own, 0)).ok();
        let mut places = vec![seek];
        if let (SEEK, Some(own)) = (seek, own_address()) {
            // Вопрос ко всем мог уйти не в ту сеть. Дома роутер обычно первый или последний.
            let [a, b, c, _] = own.octets();
            places.extend([1, 254].map(|last| SocketAddr::from(([a, b, c, last], seek.port()))));
        }
        for (socket, version) in socket.iter().flat_map(|socket| [(socket, 1), (socket, 2)]) {
            let question = format!(
                "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n\
                 ST: urn:schemas-upnp-org:device:InternetGatewayDevice:{version}\r\n\r\n"
            );
            for place in &places {
                let _ = socket.send_to(question.as_bytes(), place);
            }
        }
        Self {
            socket,
            until: Instant::now() + SEARCH,
            known: Vec::new(),
        }
    }
}

impl Iterator for Routers {
    type Item = Vec<Router>;

    fn next(&mut self) -> Option<Vec<Router>> {
        let socket = self.socket.as_ref()?;
        let mut buffer = [0; 2048];
        loop {
            let left = self.until.checked_duration_since(Instant::now())?;
            let wait = left.max(Duration::from_millis(1));
            socket.set_read_timeout(Some(wait)).ok()?;
            let Ok((count, _)) = socket.recv_from(&mut buffer) else {
                continue;
            };
            let answer = String::from_utf8_lossy(&buffer[..count]);
            let Some(place) = header(&answer, "location") else {
                continue;
            };
            // На оба вопроса роутер отвечает одинаково.
            if !self.known.iter().any(|known| known == place) {
                self.known.push(place.into());
                return Some(Router::meet(place).unwrap_or_default());
            }
        }
    }
}

/// Служба роутера, которая открывает порты.
struct Router {
    at: SocketAddrV4,
    path: String,
    service: String,
    /// Наш адрес, каким его видит роутер.
    own: Ipv4Addr,
}

/// Этот порт уже отдан другому.
const TAKEN: u32 = 718;
/// Роутер умеет открывать только насовсем.
const FOREVER: u32 = 725;

impl Router {
    /// Прочесть, что роутер рассказывает о себе. Служб с дверями бывает две, а работает одна из них.
    fn meet(place: &str) -> Option<Vec<Self>> {
        let (at, path) = split(place)?;
        let (status, about, own) = exchange(at, &format!("GET {path} HTTP/1.1\r\n"), "")?;
        if status != 200 {
            return None;
        }
        let base = tag(&about, "URLBase").and_then(split);
        let base = base.map_or(at, |(base, _)| base);
        let services = about.split("<service>").skip(1);
        let services = services.filter_map(|service| {
            let kind = tag(service, "serviceType")?;
            let opens = kind.contains(":WANIPConnection:") || kind.contains(":WANPPPConnection:");
            let control = tag(service, "controlURL").filter(|_| opens)?;
            let (at, path) = match split(control) {
                Some(place) => place,
                None => (base, format!("/{}", control.trim_start_matches('/'))),
            };
            Some(Self {
                at,
                path,
                service: kind.into(),
                own,
            })
        });
        Some(services.collect())
    }

    /// Отдать порт роутера нашему. Отказал — в ответе номер ошибки.
    fn unlock(&self, port: u16, outside: u16) -> Result<(), u32> {
        let own = self.own;
        let ask = |lease: u32| {
            let wish = format!(
                "<NewRemoteHost></NewRemoteHost><NewExternalPort>{outside}</NewExternalPort>\
                 <NewProtocol>UDP</NewProtocol><NewInternalPort>{port}</NewInternalPort>\
                 <NewInternalClient>{own}</NewInternalClient><NewEnabled>1</NewEnabled>\
                 <NewPortMappingDescription>Mur-Glitch</NewPortMappingDescription>\
                 <NewLeaseDuration>{lease}</NewLeaseDuration>"
            );
            self.ask("AddPortMapping", &wish).map(drop)
        };
        match ask(LEASE) {
            Err(FOREVER) => ask(0),
            answer => answer,
        }
    }

    fn lock(&self, outside: u16) {
        let wish = format!(
            "<NewRemoteHost></NewRemoteHost><NewExternalPort>{outside}</NewExternalPort>\
             <NewProtocol>UDP</NewProtocol>"
        );
        let _ = self.ask("DeletePortMapping", &wish);
    }

    /// Каким нас видит интернет.
    fn address(&self) -> Option<Ipv4Addr> {
        let answer = self.ask("GetExternalIPAddress", "").ok()?;
        tag(&answer, "NewExternalIPAddress")?.parse().ok()
    }

    fn ask(&self, action: &str, wish: &str) -> Result<String, u32> {
        let service = &self.service;
        let body = format!(
            "<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
             s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>\
             <u:{action} xmlns:u=\"{service}\">{wish}</u:{action}></s:Body></s:Envelope>"
        );
        let head = format!(
            "POST {} HTTP/1.1\r\nSOAPAction: \"{service}#{action}\"\r\n\
             Content-Type: text/xml; charset=\"utf-8\"\r\n",
            self.path
        );
        let (status, answer, _) = exchange(self.at, &head, &body).ok_or(0_u32)?;
        if status == 200 {
            return Ok(answer);
        }
        let error = tag(&answer, "errorCode").and_then(|code| code.parse().ok());
        Err(error.unwrap_or(status.into()))
    }
}

/// `http://адрес:порт/путь`. Адреса вне дома роутер назвать не должен.
fn split(url: &str) -> Option<(SocketAddrV4, String)> {
    let rest = url.strip_prefix("http://")?;
    let (host, path) = rest.split_at(rest.find('/').unwrap_or(rest.len()));
    let at = host.parse().ok();
    let at = at.or_else(|| Some(SocketAddrV4::new(host.parse().ok()?, 80)))?;
    let path = if path.is_empty() { "/" } else { path };
    is_home((*at.ip()).into()).then(|| (at, path.into()))
}

/// Что написано между `<name>` и `</name>`. У первого бывают ещё и свойства.
fn tag<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    let (_, rest) = text.split_once(&format!("<{name}"))?;
    let (_, rest) = rest.split_once('>')?;
    let (value, _) = rest.split_once(&format!("</{name}>"))?;
    Some(value.trim())
}

/// Строка заголовка с этим именем.
fn header<'a>(head: &'a str, name: &str) -> Option<&'a str> {
    head.lines().find_map(|line| {
        let (key, value) = line.split_once(':')?;
        key.trim().eq_ignore_ascii_case(name).then(|| value.trim())
    })
}

/// Один вопрос и один ответ по HTTP: номер, тело и наш адрес в этом разговоре.
fn exchange(at: SocketAddrV4, head: &str, body: &str) -> Option<(u16, String, Ipv4Addr)> {
    let mut stream = TcpStream::connect_timeout(&at.into(), ANSWER).ok()?;
    stream.set_read_timeout(Some(ANSWER)).ok()?;
    stream.set_write_timeout(Some(ANSWER)).ok()?;
    let IpAddr::V4(own) = stream.local_addr().ok()?.ip() else {
        return None;
    };
    let length = body.len();
    let question =
        format!("{head}Host: {at}\r\nConnection: close\r\nContent-Length: {length}\r\n\r\n{body}");
    stream.write_all(question.as_bytes()).ok()?;
    let mut answer = Vec::new();
    let mut part = [0; 4096];
    let mut stream = stream.take(LONGEST);
    // Одни роутеры после ответа кладут трубку, другие молчат: тогда смотрим на обещанную длину.
    while !is_whole(&answer) {
        match stream.read(&mut part) {
            Ok(count) if count > 0 => answer.extend(&part[..count]),
            _ => break,
        }
    }
    let (head, body) = open_letter(&answer)?;
    let status = head.split_whitespace().nth(1)?.parse().ok()?;
    let in_pieces = header(&head, "transfer-encoding").is_some_and(|how| how.contains("chunked"));
    let body = if in_pieces { join(body) } else { body.to_vec() };
    Some((status, String::from_utf8_lossy(&body).into(), own))
}

/// Заголовок и тело ответа.
fn open_letter(answer: &[u8]) -> Option<(String, &[u8])> {
    let end = answer.windows(4).position(|four| four == b"\r\n\r\n")?;
    let head = String::from_utf8_lossy(&answer[..end]).into();
    Some((head, &answer[end + 4..]))
}

/// Пришло ли всё тело, если роутер назвал его длину.
fn is_whole(answer: &[u8]) -> bool {
    let Some((head, body)) = open_letter(answer) else {
        return false;
    };
    let length = header(&head, "content-length").and_then(|length| length.parse().ok());
    length.is_some_and(|length: usize| body.len() >= length)
}

/// Тело, которое прислали кусками: перед каждым его длина.
fn join(mut pieces: &[u8]) -> Vec<u8> {
    let mut body = Vec::new();
    while let Some(end) = pieces.windows(2).position(|two| two == b"\r\n") {
        let size = std::str::from_utf8(&pieces[..end]).unwrap_or("");
        let size = usize::from_str_radix(size.split(';').next().unwrap_or("").trim(), 16);
        let rest = &pieces[end + 2..];
        match size {
            Ok(size) if (1..=rest.len()).contains(&size) => {
                body.extend(&rest[..size]);
                pieces = rest.get(size + 2..).unwrap_or(&[]);
            }
            _ => break,
        }
    }
    body
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        net::TcpListener,
        sync::{
            atomic::{AtomicUsize, Ordering},
            Arc, Mutex,
        },
    };

    const LOCAL: Ipv4Addr = Ipv4Addr::LOCALHOST;
    /// Служба, с которой толку нет, и настоящая.
    const ABOUT: &str = "<root><device><friendlyName>Роутер</friendlyName><serviceList>\
        <service><serviceType>urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1</serviceType>\
        <controlURL>/common</controlURL></service>\
        <service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>\
        <controlURL>asleep</controlURL></service>\
        <service><serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType>\
        <controlURL>/ppp</controlURL></service></serviceList></device></root>";

    /// Подставной роутер: отвечает на поиск и помнит, о чём его просили.
    struct Fake {
        seek: SocketAddr,
        asked: Arc<Mutex<Vec<String>>>,
    }

    impl Fake {
        /// `answer` — что ответить на просьбу: номер ошибки или слова.
        fn new(answer: fn(&str) -> Result<String, u32>) -> Self {
            let ears = UdpSocket::bind((LOCAL, 0)).unwrap();
            let desk = TcpListener::bind((LOCAL, 0)).unwrap();
            let (seek, at) = (ears.local_addr().unwrap(), desk.local_addr().unwrap());
            spawn(move || {
                let mut buffer = [0; 2048];
                while let Ok((_, from)) = ears.recv_from(&mut buffer) {
                    let here = format!(
                        "HTTP/1.1 200 OK\r\nST: igd\r\nLocation: http://{at}/about.xml\r\n\r\n"
                    );
                    ears.send_to(here.as_bytes(), from).unwrap();
                }
            });
            let asked = Arc::new(Mutex::new(Vec::new()));
            let notes = asked.clone();
            spawn(move || {
                for stream in desk.incoming() {
                    Self::serve(stream.unwrap(), answer, &notes);
                }
            });
            Self { seek, asked }
        }

        fn serve(
            mut stream: TcpStream,
            answer: fn(&str) -> Result<String, u32>,
            notes: &Mutex<Vec<String>>,
        ) {
            let mut question = Vec::new();
            let mut part = [0; 512];
            while !is_whole(&question) {
                let count = stream.read(&mut part).unwrap();
                question.extend(&part[..count]);
            }
            let (head, body) = open_letter(&question).unwrap();
            let body = String::from_utf8_lossy(body);
            let letter = if head.starts_with("GET /about.xml ") {
                // Кусками, как отвечают некоторые роутеры.
                let (one, two) = ABOUT.split_at(100);
                format!(
                    "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n\
                     {:x}\r\n{one}\r\n{:x};a=b\r\n{two}\r\n0\r\n\r\n",
                    one.len(),
                    two.len()
                )
            } else {
                let action = header(&head, "soapaction").unwrap();
                let action = action.trim_matches('"').split_once('#').unwrap().1;
                let port = tag(&body, "NewExternalPort").unwrap_or("");
                let lease = tag(&body, "NewLeaseDuration").unwrap_or("");
                let words = format!("{action} {port} {lease}").trim_end().to_owned();
                let told = if head.starts_with("POST /ppp ") {
                    notes.lock().unwrap().push(words.clone());
                    answer(&words)
                } else {
                    Err(501)
                };
                let (status, told) = match told {
                    Ok(told) => ("200 OK", told),
                    Err(error) => ("500 Oops", format!("<errorCode>{error}</errorCode>")),
                };
                // Трубку не кладёт: конец видно по длине.
                format!(
                    "HTTP/1.1 {status}\r\nCONTENT-LENGTH: {}\r\n\r\n{told}",
                    told.len()
                )
            };
            stream.write_all(letter.as_bytes()).unwrap();
        }

        /// Попросить дверь и дождаться ответа.
        fn passage(&self, port: u16) -> (Door, Passage) {
            let mut door = Door::ask(port, self.seek, REMIND);
            for _ in 0..500 {
                if door.passage() != Passage::Asking {
                    break;
                }
                std::thread::sleep(Duration::from_millis(10));
            }
            let passage = door.passage();
            (door, passage)
        }

        fn asked(&self) -> Vec<String> {
            self.asked.lock().unwrap().clone()
        }
    }

    fn address(ip: &str) -> Result<String, u32> {
        Ok(format!(
            "<NewExternalIPAddress xmlns:dt=\"x\">{ip}</NewExternalIPAddress>"
        ))
    }

    #[test]
    fn a_router_opens_a_free_port_and_closes_it_behind_us() {
        let fake = Fake::new(|ask| match ask {
            "AddPortMapping 24665 3600" => Err(TAKEN),
            "AddPortMapping 24662 3600" => Err(FOREVER),
            "GetExternalIPAddress" => address("93.184.216.34"),
            _ => Ok(String::new()),
        });
        let (door, passage) = fake.passage(PORT + 3);
        let gate = Gate {
            at: SocketAddrV4::new([93, 184, 216, 34].into(), PORT),
            router: LOCAL,
        };
        assert_eq!(passage, Passage::Open(gate));
        drop(door);
        let asked = [
            "AddPortMapping 24665 3600",
            "AddPortMapping 24662 3600",
            "AddPortMapping 24662 0",
            "GetExternalIPAddress",
            "DeletePortMapping 24662",
        ];
        assert_eq!(fake.asked(), asked);
    }

    #[test]
    fn a_new_address_of_the_home_is_noticed() {
        static CALLS: AtomicUsize = AtomicUsize::new(0);
        let fake = Fake::new(|ask| match ask {
            "GetExternalIPAddress" => match CALLS.fetch_add(1, Ordering::Relaxed) {
                0 => address("93.184.216.34"),
                1 => address("0.0.0.0"),
                _ => address("93.184.216.35"),
            },
            _ => Ok(String::new()),
        });
        let mut door = Door::ask(PORT, fake.seek, Duration::from_millis(20));
        let mut seen = Vec::new();
        for _ in 0..500 {
            if let Passage::Open(gate) = door.passage() {
                seen.push(gate.at.ip().octets()[3]);
            }
            if seen.ends_with(&[35]) {
                break;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        assert_eq!(seen.last(), Some(&35));
        drop(door);
        assert_eq!(fake.asked().last().unwrap(), "DeletePortMapping 24662");
    }

    #[test]
    fn one_address_for_many_homes_is_no_door() {
        for ip in ["100.72.0.9", "192.168.0.10"] {
            let fake = Fake::new(match ip {
                "100.72.0.9" => |ask| match ask {
                    "GetExternalIPAddress" => address("100.72.0.9"),
                    _ => Ok(String::new()),
                },
                _ => |ask| match ask {
                    "GetExternalIPAddress" => address("192.168.0.10"),
                    _ => Ok(String::new()),
                },
            });
            assert_eq!(fake.passage(PORT).1, Passage::Shut(Trouble::Shared));
            assert_eq!(fake.asked().last().unwrap(), "DeletePortMapping 24662");
        }
    }

    #[test]
    fn a_router_may_refuse_or_keep_silent() {
        let strict = Fake::new(|_| Err(606));
        assert_eq!(strict.passage(PORT).1, Passage::Shut(Trouble::Refused));
        // Все четыре порта заняты.
        let busy = Fake::new(|_| Err(TAKEN));
        assert_eq!(busy.passage(PORT).1, Passage::Shut(Trouble::Refused));
        assert_eq!(busy.asked().len(), 4);
        // Роутер сам без интернета.
        let lost = Fake::new(|ask| match ask {
            "GetExternalIPAddress" => address("0.0.0.0"),
            _ => Ok(String::new()),
        });
        assert_eq!(lost.passage(PORT).1, Passage::Shut(Trouble::Refused));
        let nobody = UdpSocket::bind((LOCAL, 0)).unwrap();
        let mut door = Door::ask(PORT, nobody.local_addr().unwrap(), REMIND);
        assert_eq!(door.passage(), Passage::Asking);
        std::thread::sleep(SEARCH + Duration::from_millis(300));
        assert_eq!(door.passage(), Passage::Shut(Trouble::Silent));
    }

    #[test]
    fn a_port_opened_by_hand_needs_an_address_outside() {
        let gate = Gate::by_hand([93, 184, 216, 34].into(), PORT).unwrap();
        assert_eq!(gate.at, "93.184.216.34:24662".parse().unwrap());
        for home in [[192, 168, 1, 5], [100, 64, 0, 1], [0, 0, 0, 0]] {
            assert_eq!(Gate::by_hand(home.into(), PORT), None);
        }
    }

    #[test]
    fn a_router_never_sends_us_out_of_home() {
        assert!(split("http://192.168.1.1:5000/igd.xml").is_some());
        assert_eq!(split("http://10.0.0.1").unwrap().1, "/");
        for url in [
            "http://93.184.216.34/x",
            "https://192.168.1.1/",
            "http://evil.example/",
        ] {
            assert_eq!(split(url), None, "{url}");
        }
    }
}
