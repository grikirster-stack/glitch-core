//! «Наши миры»: открытка и состояние известного сервера. Список берём только из папки Rust либо из своей сети.
mod postcards;

use super::{panel, shade, Rect, BORDER, GOLD, LIGHT, MINT, TEXT};
use crate::{atlas, render::Canvas, text};
use mur_glitch_core::{chat::clean, godot::Variant, terrain::Biome};
use mur_glitch_net::{Answer, Found, Place, Probe, Search, Udp, SERVER};
use postcards::{Print, PRINTS};
use std::{
    fs::{self, File},
    io::{self, Read},
    net::SocketAddr,
    path::Path,
};

const LIST: &str = "rust_worlds.json";
const LIMIT: usize = 12;
const MAX_BYTES: u64 = 64 * 1024;
pub(super) const PAGE: usize = 4;
const REFRESH: u32 = 20 * 60;

/// Издание с другим протоколом, мир, найденный поиском, или адрес, который взрослый записал сам.
enum Route {
    Postcard,
    Nearby {
        at: SocketAddr,
        latest: Option<Found>,
    },
    Listed {
        place: Place,
        probe: Option<Probe>,
    },
}

struct Card {
    title: String,
    about: String,
    biome: Biome,
    print: Option<&'static Print>,
    route: Route,
}

impl Card {
    fn from_print(print: &'static Print) -> Self {
        Self {
            title: print.title.into(),
            about: print.about.into(),
            biome: print.biome,
            print: Some(print),
            route: Route::Postcard,
        }
    }

    fn refresh(&mut self) {
        if let Route::Listed { place, probe } = &mut self.route {
            *probe = Udp::anywhere()
                .ok()
                .map(|wire| Probe::new(Box::new(wire), place.clone()));
        }
    }

    fn status(&self) -> (String, u32, Option<SocketAddr>) {
        let probe = match &self.route {
            Route::Postcard => return ("Пока в старой версии игры".into(), LIGHT, None),
            Route::Nearby {
                latest: Some(found),
                ..
            } => return Self::online(found),
            Route::Nearby { latest: None, .. } => return ("Не отвечает".into(), LIGHT, None),
            Route::Listed { probe: None, .. } => return ("Сети нет".into(), LIGHT, None),
            Route::Listed {
                probe: Some(probe), ..
            } => probe,
        };
        let (words, color) = match probe.answer() {
            Answer::Waiting => ("Спрашиваю…", LIGHT),
            Answer::NoAddress => ("Имя не найдено — проверь адрес", GOLD),
            Answer::NotLocal => ("Нужна своя сеть или VPN", GOLD),
            Answer::Silent => ("Не отвечает", LIGHT),
            Answer::Here(found) => return Self::online(found),
        };
        (words.into(), color, None)
    }

    fn online(found: &Found) -> (String, u32, Option<SocketAddr>) {
        // Незнакомая сборка может иначе писать ответ. Нельзя входить, даже если часть сведений читается.
        let Some(about) = found.about.as_ref().filter(|_| found.is_same) else {
            return ("В сети, но другая версия игры".into(), GOLD, None);
        };
        if !about.host.is_empty() {
            return ("Мир друга — открой «Играть вместе»".into(), GOLD, None);
        }
        if about.seats == 0 {
            return ("Вход закрыт".into(), GOLD, None);
        }
        if about.players >= about.seats {
            return ("В сети, но все места заняты".into(), GOLD, None);
        }
        let who = if about.players == 0 {
            "пока никого".into()
        } else {
            format!("котиков: {}/{}", about.players, about.seats)
        };
        (
            format!("В сети · {who} · день {}", about.day),
            MINT,
            Some(found.at),
        )
    }

    fn draw(&self, c: &mut Canvas<'_>, rect: Rect, on: bool, held: bool) {
        let (x, y, wide, _) = rect;
        let (status, color, _) = self.status();
        panel(c, rect, if on { MINT } else { BORDER }, shade(on, held));
        let dim = match &self.route {
            Route::Nearby { latest, .. } => latest.is_none(),
            Route::Listed {
                probe: Some(probe), ..
            } => matches!(probe.answer(), Answer::Silent | Answer::NoAddress),
            _ => false,
        };
        postcards::paint(c, x + 7, y + 5, self.biome, self.print, dim);
        let left = x + 114;
        let room = text::fit(wide - 122);
        c.label(left, y + 4, 2, &text::cut(&self.title, room / 2), TEXT);
        c.label(left, y + 22, 1, &text::cut(&self.about, room), LIGHT);
        c.rect(left, y + 37, 5, 5, color);
        c.label(
            left + 10,
            y + 36,
            1,
            &text::cut(&status, room.saturating_sub(2)),
            color,
        );
    }
}

/// В каталоге указан порт сервера. Ручной вход к другу без порта по-прежнему использует порт хозяина.
fn server_address(words: &str) -> Option<Place> {
    let words = words.trim();
    if words.is_empty()
        || words.len() > 259
        || words.contains('/')
        || words.chars().any(char::is_whitespace)
    {
        return None;
    }
    if words.contains(':') {
        Place::read(words)
    } else {
        Place::read(&format!("{words}:{SERVER}"))
    }
}

/// Подмножество glitch-servers/1: для знакомого мира хватает id и addr. Плохой список не подменяем другим.
fn parse(bytes: &str) -> Result<Vec<Card>, &'static str> {
    let doc = Variant::from_json(bytes).ok_or("Не удалось прочитать список миров")?;
    if doc.text("format", "") != "glitch-servers/1" {
        return Err("Незнакомый формат списка миров");
    }
    let rows = doc
        .get("worlds")
        .and_then(Variant::as_array)
        .ok_or("В списке нет миров")?;
    if rows.len() > LIMIT {
        return Err("В списке должно быть не больше 12 миров");
    }
    let mut cards = Vec::new();
    let mut ids = Vec::new();
    for row in rows {
        let id = row.text("id", "");
        if id.is_empty() || id.len() > 48 || ids.contains(&id) {
            return Err("У каждого мира должно быть своё имя id");
        }
        ids.push(id);
        let print = PRINTS.iter().find(|print| print.id == id);
        let title = clean(row.text("title", print.map_or("", |p| p.title)).trim(), 24).text;
        if title.is_empty() {
            return Err("У мира нет названия");
        }
        let place = server_address(row.text("addr", "")).ok_or("Проверь адрес мира в списке")?;
        let biome = Biome::ALL
            .into_iter()
            .find(|b| b.id() == row.text("biome", ""))
            .unwrap_or_else(|| print.map_or(Biome::Meadow, |p| p.biome));
        let about = clean(
            row.text("about", print.map_or(atlas::name(biome), |p| p.about)),
            90,
        )
        .text;
        cards.push(Card {
            title,
            about,
            biome,
            print,
            route: Route::Listed { place, probe: None },
        });
    }
    Ok(cards)
}

/// Нет файла — это не ошибка: есть открытки из игры и серверы, которых уже нашёл поиск рядом.
fn load(folder: &Path) -> Result<Option<Vec<Card>>, &'static str> {
    let path = folder.join(LIST);
    let meta = match fs::metadata(&path) {
        Ok(meta) => meta,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err("Не удалось открыть список миров"),
    };
    if !meta.is_file() || meta.len() > MAX_BYTES {
        return Err("Слишком большой список миров");
    }
    let mut bytes = String::new();
    File::open(path)
        .and_then(|f| f.take(MAX_BYTES + 1).read_to_string(&mut bytes))
        .map_err(|_| "Не удалось прочитать список миров")?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err("Слишком большой список миров");
    }
    parse(&bytes).map(Some)
}

/// Слоты на открытой странице не сдвигаются под пальцем. Пропавший сервер остаётся в своём слоте,
/// но больше не пускает. Одно название у двух серверов — не один и тот же адрес.
fn hear_neighbours(cards: &mut Vec<Card>, nearby: Vec<&Found>) {
    for card in cards.iter_mut() {
        if let Route::Nearby { latest, .. } = &mut card.route {
            *latest = None;
        }
    }
    for found in nearby.into_iter().filter(|found| found.nearby_server()) {
        let Some(about) = &found.about else { continue };
        let print = PRINTS.iter().find(|print| print.title == about.title);
        let slot = cards
            .iter()
            .position(|card| matches!(card.route, Route::Nearby { at, .. } if at == found.at));
        let slot = slot.or_else(|| {
            cards
                .iter()
                .position(|card| matches!(card.route, Route::Postcard) && card.title == about.title)
        });
        let make = || Card {
            title: clean(&about.title, 24).text,
            about: format!("Сервер в своей сети · {}", atlas::name(about.biome)),
            biome: about.biome,
            print,
            route: Route::Nearby {
                at: found.at,
                latest: Some(found.clone()),
            },
        };
        match slot {
            Some(i) => cards[i] = make(),
            None if cards.len() < LIMIT => cards.push(make()),
            _ => {}
        }
    }
}

pub(super) struct Worlds {
    cards: Vec<Card>,
    listen: bool,
    pub page: usize,
    age: u32,
    pub hint: String,
}

impl Worlds {
    pub fn open(folder: Option<&Path>, nearby: Vec<&Found>) -> Self {
        let (cards, hint, listen) = match folder.map_or(Ok(None), load) {
            Ok(Some(cards)) if cards.is_empty() => (cards, "В списке пока нет миров", false),
            Ok(Some(cards)) => (cards, "Выбери открытку мира в сети", false),
            Ok(None) => {
                let mut cards = PRINTS.iter().map(Card::from_print).collect();
                hear_neighbours(&mut cards, nearby);
                (cards, "Сервер в твоей сети появится здесь сам", true)
            }
            Err(why) => (Vec::new(), why, false),
        };
        let mut worlds = Self {
            cards,
            listen,
            hint: hint.into(),
            page: 0,
            age: 0,
        };
        worlds.refresh();
        worlds
    }

    fn refresh(&mut self) {
        for card in &mut self.cards {
            card.refresh();
        }
        self.age = 0;
    }

    pub fn can_refresh(&self) -> bool {
        // Кнопка не должна каждое касание заново открывать сокет и запускать поиск имени.
        self.age >= 60 && !self.cards.iter().any(|card| {
            matches!(&card.route, Route::Listed { probe: Some(p), .. } if p.answer() == &Answer::Waiting)
        })
    }

    pub fn step(&mut self, search: Option<&Search>) {
        self.age += 1;
        if self.listen && self.age.is_multiple_of(60) {
            if let Some(search) = search {
                hear_neighbours(&mut self.cards, search.found());
            }
        }
        if self.age == REFRESH {
            self.refresh();
        }
        for card in &mut self.cards {
            if let Route::Listed {
                probe: Some(probe), ..
            } = &mut card.route
            {
                probe.step();
            }
        }
    }

    /// Нажатие не запускает игру, если проба не разрешила вход. При входе используем тот адрес, который ответил.
    pub fn choose(&mut self, i: usize) -> Option<Place> {
        let card = self.cards.get(i)?;
        let (state, _, at) = card.status();
        self.hint = format!("{}: {state}", card.title);
        at.map(Place::At)
    }

    pub fn pages(&self) -> usize {
        self.cards.len().div_ceil(PAGE).max(1)
    }

    pub fn range(&self) -> std::ops::Range<usize> {
        self.page * PAGE..((self.page + 1) * PAGE).min(self.cards.len())
    }

    pub fn draw_card(&self, i: usize, c: &mut Canvas<'_>, rect: Rect, on: bool, held: bool) {
        self.cards[i].draw(c, rect, on, held);
    }
}

#[cfg(test)]
mod tests;
