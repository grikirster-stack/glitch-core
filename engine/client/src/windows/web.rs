//! Сеть и браузер для кнопки «Обновить»: короткий вопрос о версии, загрузка пакета и ссылка для браузера.
//! Ходит WinHTTP: шифрование, сертификаты и прокси — у Windows, своих библиотек для этого в игре нет.
use super::{wide, Handle};
use std::{
    ffi::c_void,
    ptr::{null, null_mut},
    sync::mpsc::{channel, Receiver, TryRecvError},
    thread,
};

#[link(name = "winhttp")]
extern "system" {
    fn WinHttpOpen(
        agent: *const u16,
        access: u32,
        proxy: *const u16,
        bypass: *const u16,
        flags: u32,
    ) -> Handle;
    fn WinHttpSetTimeouts(
        session: Handle,
        resolve: i32,
        connect: i32,
        send: i32,
        receive: i32,
    ) -> i32;
    fn WinHttpConnect(session: Handle, host: *const u16, port: u16, reserved: u32) -> Handle;
    fn WinHttpOpenRequest(
        connection: Handle,
        verb: *const u16,
        path: *const u16,
        version: *const u16,
        referrer: *const u16,
        accept: *const *const u16,
        flags: u32,
    ) -> Handle;
    fn WinHttpSendRequest(
        request: Handle,
        headers: *const u16,
        headers_length: u32,
        body: *const c_void,
        body_length: u32,
        total: u32,
        context: usize,
    ) -> i32;
    fn WinHttpReceiveResponse(request: Handle, reserved: *mut c_void) -> i32;
    fn WinHttpQueryHeaders(
        request: Handle,
        level: u32,
        name: *const u16,
        value: *mut c_void,
        length: *mut u32,
        index: *mut u32,
    ) -> i32;
    fn WinHttpReadData(request: Handle, part: *mut c_void, room: u32, read: *mut u32) -> i32;
    fn WinHttpCloseHandle(handle: Handle) -> i32;
}

#[link(name = "shell32")]
extern "system" {
    fn ShellExecuteW(
        window: Handle,
        verb: *const u16,
        file: *const u16,
        arguments: *const u16,
        folder: *const u16,
        show: i32,
    ) -> isize;
}

/// Прокси, как его настроили в Windows. До Windows 8.1 такого слова нет, там берём общий прокси системы.
const AUTOMATIC_PROXY: u32 = 4;
const DEFAULT_PROXY: u32 = 0;
const SECURE: u32 = 0x0080_0000;
/// Код ответа числом.
const STATUS: u32 = 19 | 0x2000_0000;
/// Каждый шаг запроса ждём не дольше стольких миллисекунд. Загрузке — больше: сеть бывает и медленной, лишь бы шла.
const PATIENCE: i32 = 8_000;
const LONG_PATIENCE: i32 = 30_000;
/// Файл канала занимает меньше килобайта. Длиннее — это не он.
const LONGEST: usize = 1 << 16;
/// Игра называет себя, как и версия на Godot. Больше в запросе ничего нет (docs/privacy.md).
const AGENT: &str = "glitch-core-update-check";

/// Дескриптор WinHTTP закроется сам, на каком бы шаге запрос ни оборвался.
struct Net(Handle);

impl Net {
    fn new(handle: Handle) -> Option<Self> {
        (!handle.is_null()).then_some(Self(handle))
    }
}

impl Drop for Net {
    fn drop(&mut self) {
        unsafe { WinHttpCloseHandle(self.0) };
    }
}

/// «https://имя:порт/путь» по частям: защищено ли, имя, порт и путь.
fn split(address: &str) -> Option<(bool, &str, u16, &str)> {
    let (scheme, rest) = address.split_once("://")?;
    let secure = match scheme {
        "https" => true,
        "http" => false,
        _ => return None,
    };
    let (place, path) = rest.split_at(rest.find('/').unwrap_or(rest.len()));
    let (host, port) = match place.split_once(':') {
        Some((host, port)) => (host, port.parse().ok()?),
        None => (place, if secure { 443 } else { 80 }),
    };
    let path = if path.is_empty() { "/" } else { path };
    (!host.is_empty()).then_some((secure, host, port, path))
}

/// Файл канала. `None` — сети нет или ответ не тот.
fn get(address: &str) -> Option<Vec<u8>> {
    load(address, LONGEST, PATIENCE, |_| {})
}

/// Пакет целиком. `arrived` узнаёт, сколько байт уже пришло.
pub fn download(address: &str, size: usize, arrived: impl FnMut(usize)) -> Option<Vec<u8>> {
    load(address, size, LONG_PATIENCE, arrived)
}

/// Страница целиком. `None` — сети нет, ответ не «200» или он длиннее `most`. Переадресацию проходит сама WinHTTP,
/// с https на http она не пускает.
fn load(
    address: &str,
    most: usize,
    patience: i32,
    mut arrived: impl FnMut(usize),
) -> Option<Vec<u8>> {
    let (secure, host, port, path) = split(address)?;
    let (agent, host, path) = (wide(AGENT), wide(host), wide(path));
    unsafe {
        let open = |access| Net::new(WinHttpOpen(agent.as_ptr(), access, null(), null(), 0));
        let session = open(AUTOMATIC_PROXY).or_else(|| open(DEFAULT_PROXY))?;
        WinHttpSetTimeouts(session.0, patience, patience, patience, patience);
        let connection = Net::new(WinHttpConnect(session.0, host.as_ptr(), port, 0))?;
        let request = Net::new(WinHttpOpenRequest(
            connection.0,
            wide("GET").as_ptr(),
            path.as_ptr(),
            null(),
            null(),
            null(),
            if secure { SECURE } else { 0 },
        ))?;
        if WinHttpSendRequest(request.0, null(), 0, null(), 0, 0, 0) == 0
            || WinHttpReceiveResponse(request.0, null_mut()) == 0
        {
            return None;
        }
        let (mut status, mut length) = (0u32, 4u32);
        let value = (&raw mut status).cast();
        if WinHttpQueryHeaders(request.0, STATUS, null(), value, &mut length, null_mut()) == 0
            || status != 200
        {
            return None;
        }
        let mut body = Vec::new();
        let mut part = vec![0u8; 1 << 16];
        loop {
            let mut read = 0;
            let room = part.len() as u32;
            if WinHttpReadData(request.0, part.as_mut_ptr().cast(), room, &mut read) == 0 {
                return None;
            }
            if read == 0 {
                return Some(body);
            }
            body.extend_from_slice(&part[..read as usize]);
            if body.len() > most {
                return None;
            }
            arrived(body.len());
        }
    }
}

/// Запросы, на которые ещё не ответили. Каждый живёт в своём потоке, и игра их не ждёт.
#[derive(Default)]
pub struct Requests(Vec<Receiver<Option<Vec<u8>>>>);

impl Requests {
    pub fn ask(&mut self, address: &'static str) {
        let (answer, wait) = channel();
        // Окно закрыли раньше ответа — отдавать его некому.
        let ask = move || drop(answer.send(get(address)));
        if thread::Builder::new().spawn(ask).is_ok() {
            self.0.push(wait);
        }
    }

    /// Один готовый ответ. Внутри `None` — спросить не вышло.
    pub fn answer(&mut self) -> Option<Option<Vec<u8>>> {
        for i in 0..self.0.len() {
            let body = match self.0[i].try_recv() {
                Ok(body) => body,
                Err(TryRecvError::Disconnected) => None,
                Err(TryRecvError::Empty) => continue,
            };
            self.0.remove(i);
            return Some(body);
        }
        None
    }
}

/// Открыть ссылку в браузере игрока. `false` — не вышло.
pub fn open(window: Handle, address: &str) -> bool {
    let (verb, address) = (wide("open"), wide(address));
    // Ответ больше 32 — программа для ссылок нашлась и открывается.
    unsafe {
        ShellExecuteW(
            window,
            verb.as_ptr(),
            address.as_ptr(),
            null(),
            null(),
            1, // SW_SHOWNORMAL
        ) > 32
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::{Read, Write},
        net::TcpListener,
        time::{Duration, Instant},
    };

    #[test]
    fn an_address_is_split_into_its_parts() {
        let channel = "https://github.com/a/b.json";
        assert_eq!(split(channel), Some((true, "github.com", 443, "/a/b.json")));
        let local = "http://127.0.0.1:8080";
        assert_eq!(split(local), Some((false, "127.0.0.1", 8080, "/")));
        for bad in [
            "github.com/a",
            "ftp://github.com/",
            "https://",
            "http://a:b/",
        ] {
            assert_eq!(split(bad), None, "{bad}");
        }
    }

    /// Свой маленький сайт на этом же компьютере: отвечает по пути запроса и помнит, что ему прислали.
    fn site(visits: usize) -> (String, thread::JoinHandle<Vec<String>>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://{}", listener.local_addr().unwrap());
        let serve = move || {
            let mut asked = Vec::new();
            for _ in 0..visits {
                let (mut guest, _) = listener.accept().unwrap();
                guest
                    .set_read_timeout(Some(Duration::from_secs(5)))
                    .unwrap();
                let mut words = Vec::new();
                let mut part = [0; 1024];
                while !words.ends_with(b"\r\n\r\n") {
                    let read = guest.read(&mut part).unwrap();
                    assert!(read > 0, "запрос оборвался");
                    words.extend_from_slice(&part[..read]);
                }
                let words = String::from_utf8(words).unwrap();
                let (code, extra, body) = match words.split(' ').nth(1).unwrap() {
                    "/moved" => ("302 Found", "Location: /channel\r\n", Vec::new()),
                    "/channel" => ("200 OK", "", b"{}".to_vec()),
                    "/long" => ("200 OK", "", vec![b' '; LONGEST + 1]),
                    _ => ("404 Not Found", "", b"{}".to_vec()),
                };
                let head = format!(
                    "HTTP/1.1 {code}\r\n{extra}Content-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                guest.write_all(head.as_bytes()).unwrap();
                // Слишком длинный ответ игра бросает на полпути.
                let _ = guest.write_all(&body);
                asked.push(words);
            }
            asked
        };
        (address, thread::spawn(serve))
    }

    #[test]
    fn the_answer_comes_whole_or_not_at_all() {
        let (address, server) = site(6);
        assert_eq!(get(&format!("{address}/moved")).unwrap(), b"{}");
        assert_eq!(get(&format!("{address}/missing")), None);
        assert_eq!(get(&format!("{address}/long")), None);
        let mut parts = Vec::new();
        let long = download(&format!("{address}/long"), LONGEST + 1, |got| {
            parts.push(got)
        });
        assert_eq!(long.unwrap().len(), LONGEST + 1);
        assert!(parts.is_sorted() && parts.last() == Some(&(LONGEST + 1)));
        // Тот же ответ приходит и из своего потока.
        let mut requests = Requests::default();
        requests.ask(format!("{address}/channel").leak());
        let start = Instant::now();
        let body = loop {
            if let Some(body) = requests.answer() {
                break body;
            }
            assert!(start.elapsed() < Duration::from_secs(20), "ответа нет");
            thread::sleep(Duration::from_millis(5));
        };
        assert_eq!(body.unwrap(), b"{}");
        assert!(requests.answer().is_none());
        let asked = server.join().unwrap();
        // О себе игра говорит только имя проверки: ни версии, ни ника, ни номера профиля.
        for words in asked {
            assert!(
                words.contains(&format!("User-Agent: {AGENT}\r\n")),
                "{words}"
            );
            let known = ["GET ", "Connection:", "User-Agent:", "Host:"];
            let lines = words.lines().filter(|line| !line.is_empty());
            for line in lines {
                assert!(known.iter().any(|start| line.starts_with(start)), "{line}");
            }
        }
        // Сайта больше нет.
        assert_eq!(get(&address), None);
    }
}
