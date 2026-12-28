//! «Наши миры»: открытка и состояние известного сервера. Список берём только из папки Rust либо из своей сети.
mod postcards;

use super::{panel, shade, Rect, BORDER, GOLD, LIGHT, MINT, TEXT};
use crate::{render::Canvas, text, title::land_name, tr::Lang};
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
    /// Только явно заданные игроком строки: не пропускаем их через словарь игры.
    title: Option<String>,
    about: Option<String>,
    biome: Biome,
    print: Option<&'static Print>,
    /// Рисунок из файла списка; если его нет, используем знакомую открытку или пейзаж края.
    drawing: Option<Box<[String; postcards::TALL]>>,
    route: Route,
}

impl Card {
    fn from_print(print: &'static Print) -> Self {
        Self {
            title: None,
            about: None,
            biome: print.biome,
            print: Some(print),
            drawing: None,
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

    fn name(&self, lang: Lang) -> &str {
        self.title
            .as_deref()
            .unwrap_or_else(|| self.print.map_or("", |p| lang.text(p.title)))
    }

    fn caption(&self, lang: Lang) -> String {
        if let Some(about) = &self.about {
            return about.clone();
        }
        let land = land_name(lang, self.biome);
        if matches!(self.route, Route::Nearby { .. }) {
            return lang.fill("Сервер в своей сети · {land}", &[("land", &land)]);
        }
        self.print.map_or(land, |p| lang.text(p.about).into())
    }

    fn status(&self, lang: Lang) -> (String, u32, Option<SocketAddr>) {
        let probe = match &self.route {
            Route::Postcard => return (lang.text("Пока в старой версии игры").into(), LIGHT, None),
            Route::Nearby {
                latest: Some(found),
                ..
            } => return Self::online(found, lang),
            Route::Nearby { latest: None, .. } => {
                return (lang.text("не отвечает").into(), LIGHT, None)
            }
            Route::Listed { probe: None, .. } => {
                return (lang.text("Сети нет").into(), LIGHT, None)
            }
            Route::Listed {
                probe: Some(probe), ..
            } => probe,
        };
        Self::answer(probe.answer(), lang)
    }

    fn answer(answer: &Answer, lang: Lang) -> (String, u32, Option<SocketAddr>) {
        let (words, ink) = match answer {
            Answer::Waiting => ("Спрашиваю…", LIGHT),
            Answer::NoAddress => ("Имя не найдено — проверь адрес", GOLD),
            Answer::NotLocal => ("Нужна своя сеть или VPN", GOLD),
            Answer::Silent => ("не отвечает", LIGHT),
            Answer::Here(found) => return Self::online(found, lang),
        };
        (lang.text(words).into(), ink, None)
    }

    fn online(found: &Found, lang: Lang) -> (String, u32, Option<SocketAddr>) {
        let Some(about) = found.about.as_ref().filter(|_| found.is_same) else {
            return (
                lang.text("В сети, но другая версия игры").into(),
                GOLD,
                None,
            );
        };
        if !about.host.is_empty() {
            return (
                lang.text("Мир друга — открой «Играть вместе»").into(),
                GOLD,
                None,
            );
        }
        if about.seats == 0 {
            return (lang.text("Вход закрыт").into(), GOLD, None);
        }
        if about.players >= about.seats {
            return (lang.text("В сети, но все места заняты").into(), GOLD, None);
        }
        let day = about.day.to_string();
        let words = if about.players == 0 {
            lang.fill("В сети · пока никого · день {day}", &[("day", &day)])
        } else {
            lang.fill(
                "В сети · котиков: {n}/{max} · день {day}",
                &[
                    ("n", &about.players.to_string()),
                    ("max", &about.seats.to_string()),
                    ("day", &day),
                ],
            )
        };
        (words, MINT, Some(found.at))
    }

    fn draw(&self, c: &mut Canvas<'_>, rect: Rect, on: bool, held: bool) {
        let (x, y, wide, _) = rect;
        let lang = c.lang;
        let (status, color, _) = self.status(lang);
        panel(c, rect, if on { MINT } else { BORDER }, shade(on, held));
        let dim = match &self.route {
            Route::Nearby { latest, .. } => latest.is_none(),
            Route::Listed {
                probe: Some(probe), ..
            } => matches!(probe.answer(), Answer::Silent | Answer::NoAddress),
            _ => false,
        };
        let rows = self
            .drawing
            .as_deref()
            .map(|art| art.each_ref().map(String::as_str))
            .or_else(|| self.print.map(|p| p.rows));
        postcards::paint(c, x + 7, y + 5, self.biome, rows.as_ref(), dim);
        let left = x + 114;
        let room = text::fit(wide - 122);
        c.label(left, y + 4, 2, &text::cut(self.name(lang), room / 2), TEXT);
        c.label(
            left,
            y + 22,
            1,
            &text::cut(&self.caption(lang), room),
            LIGHT,
        );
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
pub(super) fn server_address(words: &str) -> Option<Place> {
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

/// Открытка из локального файла. Проверяем размер и палитру до выделения памяти под копию.
fn drawing(world: &Variant) -> Option<Box<[String; postcards::TALL]>> {
    let rows = world.get("art")?.as_array()?;
    if rows.len() != postcards::TALL {
        return None;
    }
    let mut art = Vec::with_capacity(rows.len());
    for row in rows {
        let row = row.as_str()?;
        if row.len() != postcards::WIDE
            || !row
                .bytes()
                .all(|c| matches!(c, b'.' | b'1'..=b'9' | b'a'..=b'f' | b'A'..=b'F'))
        {
            return None;
        }
        art.push(row.to_ascii_lowercase());
    }
    art.into_boxed_slice().try_into().ok()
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
        let title = row
            .get("title")
            .and_then(Variant::as_str)
            .map(|name| clean(name.trim(), 24).text);
        if title.as_deref().map_or(print.is_none(), str::is_empty) {
            return Err("У мира нет названия");
        }
        let place = server_address(row.text("addr", "")).ok_or("Проверь адрес мира в списке")?;
        let biome = Biome::ALL
            .into_iter()
            .find(|b| b.id() == row.text("biome", ""))
            .unwrap_or_else(|| print.map_or(Biome::Meadow, |p| p.biome));
        let about = row
            .get("about")
            .and_then(Variant::as_str)
            .map(|note| clean(note.trim(), 90).text);
        cards.push(Card {
            title,
            about,
            biome,
            print,
            drawing: drawing(row),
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
            cards.iter().position(|card| {
                matches!(card.route, Route::Postcard)
                    && card.print.is_some_and(|p| p.title == about.title)
            })
        });
        let make = || Card {
            title: Some(clean(&about.title, 24).text),
            about: None,
            biome: about.biome,
            print,
            drawing: None,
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
    pub hint: &'static str,
    pub selected: Option<usize>,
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
            hint,
            selected: None,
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
        self.selected = Some(i);
        card.status(Lang::default()).2.map(Place::At)
    }

    pub fn note(&self, lang: Lang) -> String {
        if let Some(card) = self.selected.and_then(|i| self.cards.get(i)) {
            let (state, _, _) = card.status(lang);
            return format!("{}: {state}", card.name(lang));
        }
        lang.text(self.hint).into()
    }

    /// Прямой адрес проверяется так же, как адрес открытки, до отправки профиля.
    pub fn checked(answer: &Answer) -> Result<Option<SocketAddr>, String> {
        if *answer == Answer::Waiting {
            return Ok(None);
        }
        let (words, _, at) = Card::answer(answer, Lang::default());
        at.map(Some).ok_or(words)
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
