//! Общее у настольных систем: замена игры новой версией, ответы из сети и чтение файла мира.
pub mod door;
pub mod renew;

use crate::Client;
use mur_renew::web;
use renew::Place;
use std::{
    fs::File,
    io::{self, Read},
    path::Path,
    sync::mpsc::{channel, Receiver, TryRecvError},
    thread,
};

/// Мир с восемью краями занимает около мегабайта. Больше этого — не наш файл.
const LARGEST: u64 = 64 << 20;

/// Байты файла и его имя. Из огромного берём столько, чтобы игра узнала в нём чужой.
pub fn read(path: &Path) -> io::Result<(Vec<u8>, String)> {
    let mut bytes = Vec::new();
    File::open(path)?
        .take(LARGEST + 1)
        .read_to_end(&mut bytes)?;
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    Ok((bytes, name.into_owned()))
}

/// Запросы, на которые ещё не ответили. Каждый живёт в своём потоке, и игра их не ждёт.
#[derive(Default)]
pub struct Requests(Vec<Receiver<Option<Vec<u8>>>>);

impl Requests {
    pub fn ask(&mut self, address: &'static str) {
        let (answer, wait) = channel();
        // Окно закрыли раньше ответа — отдавать его некому.
        let ask = move || drop(answer.send(web::get(address)));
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

/// Поменять программы местами и открыть новую. `true` — эту пора закрывать.
pub fn restart(client: &mut Client, place: Option<&Place>) -> bool {
    let Some(place) = place else { return false };
    if place.swap().is_err() {
        client.app.package_ready(false);
        return false;
    }
    // Новая уже на месте: закрытие игры менять ничего не должно.
    client.renewed = true;
    // Мир, с которым открыли эту игру, уже принят, а другой версией просили назваться только её.
    let once = ["--version=", "--channel="];
    let is_kept = |key: &str| key.starts_with("--") && !once.iter().any(|one| key.starts_with(one));
    if let Err(error) = place.again(is_kept).spawn() {
        crate::system::show_error(&io::Error::other(format!(
            "Новая игра на месте, но сама не открылась. {error}"
        )));
    }
    true
}

/// Новую версию скачали, но перезапускать не стали: в следующий раз откроется уже она.
pub fn settle(client: &Client, place: Option<Place>) {
    if client.app.has_package() && !client.renewed {
        if let Some(place) = place {
            let _ = place.swap();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::Write,
        net::TcpListener,
        time::{Duration, Instant},
    };

    #[test]
    fn a_file_is_read_with_its_name() {
        let path = std::env::temp_dir().join(format!("мир-{}.mgw", std::process::id()));
        std::fs::write(&path, b"MGRW").unwrap();
        let (bytes, name) = read(&path).unwrap();
        std::fs::remove_file(&path).unwrap();
        assert_eq!(bytes, b"MGRW");
        assert!(name.starts_with("мир-") && name.ends_with(".mgw"), "{name}");
        assert!(read(&path).is_err());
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
                    "/long" => ("200 OK", "", vec![b' '; web::LONGEST + 1]),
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
        assert_eq!(web::get(&format!("{address}/moved")).unwrap(), b"{}");
        assert_eq!(web::get(&format!("{address}/missing")), None);
        assert_eq!(web::get(&format!("{address}/long")), None);
        let mut parts = Vec::new();
        let long = web::download(&format!("{address}/long"), web::LONGEST + 1, |got| {
            parts.push(got)
        });
        assert_eq!(long.unwrap().len(), web::LONGEST + 1);
        assert!(parts.is_sorted() && parts.last() == Some(&(web::LONGEST + 1)));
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
                words.contains(&format!("User-Agent: {}\r\n", web::AGENT)),
                "{words}"
            );
            let known = ["GET ", "Connection:", "User-Agent:", "Host:", "Accept"];
            let lines = words.lines().filter(|line| !line.is_empty());
            for line in lines {
                assert!(known.iter().any(|start| line.starts_with(start)), "{line}");
            }
        }
        // Сайта больше нет.
        assert_eq!(web::get(&address), None);
    }
}
