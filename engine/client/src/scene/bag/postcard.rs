//! Открытка: снимок того места, где стоит котик, с подписью и маркой, — чтобы отправить другу (docs/adr/0039-answer-me.md, сорок
//! шестой проход). Плашек и кнопок на снимке нет, имени игрока — тоже. Подпись выбирают стрелками, и среди них — позывной истории:
//! «Я здесь, отзовись!» Открывают её со страницы «Мир» журнала.
//!
//! В том же окне листают альбом истории (пятьдесят четвёртый проход): его снимки сделала сама игра ([`crate::scene::keepsake`]), и
//! подпись у каждого своя. Открывают альбом со страницы «История», на последнем снимке.
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press,
    score::{INK, LEAF, PALE, RIM},
    sending::{Parcel, Photo, Sending, SEND, WRITES},
    steer::nearest,
    Area, Scene,
};
use crate::{
    album::Snap,
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::terrain::Biome;
use std::sync::Arc;

const NAME: &str = "Открытка";
pub(super) const ALBUM: &str = "Альбом";
/// Страница альбома, файл которой испорчен.
const TORN: &str = "Этот снимок не открылся";
const COPIED: &str = "Открытка скопирована. Вставь её в чат другу или в папку: Ctrl+V";
/// Подписи, которые годятся где угодно. Первой стоит привет из этого края, а в Новый год — поздравление.
const WORDS: [&str; 3] = [
    "Я здесь, отзовись!",
    "Смотри, как у меня тут!",
    "Прилетай в гости!",
];
const HOLIDAY: &str = "С Новым годом!";

/// Размер открытки, снимок на ней и марка. Друг получит её втрое крупнее: пиксели останутся ровными.
const CARD: (i32, i32) = (430, 262);
const VIEW: Area = Area(8, 8, 414, 196);
pub(in crate::scene) const SNAPSHOT: (i32, i32) = (VIEW.2, VIEW.3);
const STAMP: Area = Area(364, 180, 54, 68);
const ZOOM: usize = 3;
/// Котик на снимке стоит ниже середины: над ним видно небо.
const HORIZON: i32 = 128;
/// Где подпись, сколько ей места и где под ней мелкие слова.
const LINE: (i32, i32) = (14, 210);
const ROOM: (i32, i32) = (344, 32);
const NOTE: i32 = 249;
/// Марка: бумага, небо на ней, зубчики и просвет между ними.
const SNOWY: u32 = 0xfffdf6;
const SKY: u32 = 0x9fd6ee;
const TOOTH: (i32, i32) = (4, 7);
/// Штемпель: середина, радиус, краска и насколько она густая из 256.
const MARK: (i32, i32) = (352, 196);
const ROUND: i32 = 16;
const STAIN: (u32, i32) = (0x2b3f78, 200);

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Plan {
    big: i32,
    frame: Area,
    close: Area,
    head: (i32, i32),
    /// Листать подписи, а между стрелками — которая это.
    back: Area,
    next: Area,
    card: (i32, i32),
    send: Area,
}

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (8, 14),
    back: Area(360, 4, 40, 34),
    next: Area(494, 4, 40, 34),
    card: (105, 46),
    send: Area(166, 316, 308, 38),
};

/// Окно под мышь.
static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    head: (62, 18),
    back: Area(414, 14, 15, 15),
    next: Area(494, 14, 15, 15),
    card: (105, 36),
    send: Area(194, 306, 252, 22),
};

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Send,
    /// Прежняя подпись и следующая.
    Turn(i32),
    Close,
}

/// Что в окне листают.
enum Pages {
    /// Снимок мира в ту секунду, когда окно открыли: к нему выбирают подпись.
    Here(Vec<u32>),
    /// Альбом: снимок на открытой странице. `None` — файл испорчен.
    Album(Option<Arc<Snap>>),
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Postcard {
    pages: Pages,
    /// Которая из подписей или страниц альбома.
    page: usize,
    pub(super) sending: Sending,
}

impl Postcard {
    pub(in crate::scene) fn is_album(&self) -> bool {
        matches!(self.pages, Pages::Album(_))
    }
}

/// Что на открытке напечатано.
struct Leaflet<'a> {
    view: &'a [u32],
    words: String,
    /// Мелким шрифтом под подписью.
    note: String,
    /// День на штемпеле.
    day: Option<i64>,
}

/// Привет из этого края.
fn hello(land: Biome) -> &'static str {
    match land {
        Biome::Meadow => "Привет из Мурграда!",
        Biome::Snow => "Привет из Снега!",
        Biome::Mushroom => "Привет из Грибного леса!",
        Biome::City => "Привет из Города котиков!",
        Biome::Mountains => "Привет с Гор!",
        Biome::Hell => "Привет из Адского края!",
        Biome::Forest => "Привет из Ёлочного леса!",
        Biome::Bones => "Привет из Костяного края!",
    }
}

impl Scene {
    fn postcard_plan(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    pub(in crate::scene) fn open_postcard(&mut self) {
        let view = self.snapshot();
        self.show_postcard(Pages::Here(view), 0);
    }

    /// Альбом истории, на последнем снимке.
    pub(in crate::scene) fn open_album(&mut self) {
        let count = self.album.borrow().count();
        if let Some(last) = count.checked_sub(1) {
            self.show_postcard(self.album_page(last), last);
        }
    }

    /// Страница альбома. Снимок другого размера сделала не игра.
    fn album_page(&self, page: usize) -> Pages {
        let snap = self.album.borrow_mut().snap(page);
        Pages::Album(snap.filter(|snap| snap.wide == VIEW.2 as usize))
    }

    fn show_postcard(&mut self, pages: Pages, page: usize) {
        self.close_window();
        self.end_touch();
        self.postcard = Some(Postcard {
            pages,
            page,
            sending: Sending::new(COPIED),
        });
        self.chirp(1.1);
    }

    /// Мир вокруг котика, каким его видно сейчас, но без плашек и кнопок.
    pub(in crate::scene) fn snapshot(&self) -> Vec<u32> {
        let (wide, tall) = self.shape.size;
        let mut dots = vec![0; (wide * tall) as usize];
        let mut canvas = Canvas::new(&mut dots, (wide, tall));
        canvas.lang = self.lang;
        self.draw_land(&mut canvas);
        let hero = self.world.hero.position;
        let (x, y) = self.onto((hero.x.round() as i32, hero.y.round() as i32));
        let Area(_, _, across, down) = VIEW;
        let left = (x - across / 2).clamp(0, (wide - across).max(0));
        let top = (y - HORIZON).clamp(0, (tall - down).max(0));
        // Кадр уже открытки — по краям останется бумага.
        let dot = |u: i32, v: i32| match u < wide && v < tall {
            true => dots[(v * wide + u) as usize],
            false => LEAF,
        };
        let rows = top..top + down;
        rows.flat_map(|v| (left..left + across).map(move |u| (u, v)))
            .map(|(u, v)| dot(u, v) | 0xff00_0000)
            .collect()
    }

    /// Все подписи для этого места.
    fn postcard_words(&self) -> Vec<String> {
        let world = &self.world;
        let hello = match world.star_name() {
            Some(name) => self.lang.fill(
                "Привет со звезды «{name}»!",
                &[("name", &self.lang.shown(&name.title()))],
            ),
            None if world.is_cradle() => self.lang.text("Привет из нового мира!").into(),
            None => self.lang.text(hello(world.land.biome)).into(),
        };
        let holiday = self.new_year.is_some().then_some(HOLIDAY);
        let words = holiday.into_iter().chain(WORDS);
        let words = words.map(|words| self.lang.text(words).to_owned());
        [hello].into_iter().chain(words).collect()
    }

    /// Номер этого мира, если в такой же может заглянуть и друг: не в гостях, не на звезде и не в новом мире.
    pub(in crate::scene) fn postcard_seed(&self) -> Option<i64> {
        let world = &self.world;
        let is_own = self.party.is_none() && !world.is_workshop();
        (is_own && !world.is_beyond()).then_some(world.land.seed)
    }

    /// Чем открытка похвастается мелким шрифтом: игра и номер мира.
    fn postcard_note(&self, seed: Option<i64>) -> String {
        let brand = self.lang.text("Мур-Глитч");
        match seed {
            Some(seed) => {
                let number = self.lang.fill("мир {n}", &[("n", &seed.to_string())]);
                format!("{brand} · {number}")
            }
            None => brand.into(),
        }
    }

    /// Сколько всего страниц можно листать.
    fn postcard_count(&self, card: &Postcard) -> usize {
        match card.pages {
            Pages::Here(_) => self.postcard_words().len(),
            Pages::Album(_) => self.album.borrow().count(),
        }
    }

    fn leaflet<'a>(&self, card: &'a Postcard) -> Leaflet<'a> {
        match &card.pages {
            Pages::Here(view) => Leaflet {
                view,
                words: self.postcard_words().swap_remove(card.page),
                note: self.postcard_note(self.postcard_seed()),
                day: Some(self.world.clock.day),
            },
            Pages::Album(Some(snap)) => Leaflet {
                view: &snap.dots,
                words: self.lang.shown(&snap.words).into_owned(),
                note: self.postcard_note(snap.seed),
                day: Some(snap.day),
            },
            Pages::Album(None) => Leaflet {
                view: &[],
                words: self.lang.text(TORN).into(),
                note: self.postcard_note(None),
                day: None,
            },
        }
    }

    /// Какую страницу альбома открыли и что под ней написано: это читают вслух.
    pub(in crate::scene) fn album_place(&self) -> Option<usize> {
        let card = self.postcard.as_ref().filter(|card| card.is_album())?;
        Some(card.page)
    }

    pub(in crate::scene) fn album_words(&self) -> Option<String> {
        let card = self.postcard.as_ref().filter(|card| card.is_album())?;
        Some(self.leaflet(card).words)
    }

    fn postcard_spots(&self) -> Vec<(Spot, Area)> {
        let plan = self.postcard_plan();
        let count = self.postcard.as_ref();
        let count = count.map_or(0, |card| self.postcard_count(card));
        let mut spots = vec![(Spot::Send, plan.send)];
        if count > 1 {
            spots.extend([(Spot::Turn(-1), plan.back), (Spot::Turn(1), plan.next)]);
        }
        spots.push((Spot::Close, plan.close));
        spots
    }

    pub(super) fn postcard_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.postcard_spots())
    }

    pub(super) fn press_postcard(&mut self) {
        let at = self.cursor();
        let mut spots = self.postcard_spots().into_iter();
        let spot = spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot);
        let is_outside = !self.phone && !self.postcard_plan().frame.holds(at);
        match spot {
            Some(Spot::Send) => self.send_postcard(),
            Some(Spot::Turn(step)) => self.turn_postcard(step),
            Some(Spot::Close) => self.postcard = None,
            None if is_outside => self.postcard = None,
            None => {}
        }
    }

    pub(in crate::scene) fn turn_postcard(&mut self, step: i32) {
        let Some(card) = &self.postcard else {
            return;
        };
        let count = self.postcard_count(card).max(1) as i32;
        let page = (card.page as i32 + step).rem_euclid(count) as usize;
        let pages = card.is_album().then(|| self.album_page(page));
        if let Some(card) = &mut self.postcard {
            card.page = page;
            if let Some(pages) = pages {
                card.pages = pages;
            }
        }
        self.chirp(1.2);
    }

    fn send_postcard(&mut self) {
        let is_free = |card: &&Postcard| !card.sending.is_writing;
        let Some(card) = self.postcard.as_ref().filter(is_free) else {
            return;
        };
        let mut dots = vec![0; (CARD.0 * CARD.1) as usize];
        let mut canvas = Canvas::new(&mut dots, CARD);
        canvas.lang = self.lang;
        self.draw_leaflet(&mut canvas, &self.leaflet(card));
        let (brand, name) = (self.lang.text("Мур-Глитч"), self.lang.text(NAME));
        let parcel = Parcel::Card {
            photo: Photo {
                dots,
                wide: CARD.0 as usize,
                zoom: ZOOM,
            },
            name: format!("{brand} - {name}"),
        };
        if let Some(card) = &mut self.postcard {
            card.sending.ask(Some(parcel));
        }
        self.chirp(1.2);
    }

    pub(super) fn steer_postcard(&mut self, way: (i32, i32)) {
        let spots = self.postcard_spots();
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at));
        let Some(&(_, from)) = now.filter(|_| self.window.steered) else {
            return self.point_to(self.postcard_plan().send);
        };
        if let Some((_, area)) = nearest(from, way, spots.into_iter()) {
            self.point_to(area);
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_postcard(&self, canvas: &mut Canvas, card: &Postcard) {
        let plan = self.postcard_plan();
        let Area(x, y, wide, tall) = plan.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let room = plan.back.0 - plan.head.0 - 8;
        match card.sending.told {
            Some((told, _)) => {
                let (size, rows) = text::settle(&self.tell(told), 1, (room, 20));
                canvas.rows((plan.head.0, plan.head.1 - 4), size, &rows, title::GOLD);
            }
            None => {
                let name = if card.is_album() { ALBUM } else { NAME };
                canvas.say(plan.head, plan.big, room, name, TITLE);
            }
        }
        let push = |canvas: &mut Canvas, area: Area, words: &str, live: bool| {
            let words = self.lang.text(words);
            self.draw_push(canvas, (area, plan.big), words, (CELL, EDGE), live);
        };
        push(
            canvas,
            plan.close,
            if self.phone { "Закрыть" } else { "×" },
            true,
        );
        let count = self.postcard_count(card);
        if count > 1 {
            push(canvas, plan.back, "←", true);
            push(canvas, plan.next, "→", true);
            let left = plan.back.0 + plan.back.2;
            let between = Area(left, plan.back.1, plan.next.0 - left, plan.back.3);
            let words = format!("{}/{count}", card.page + 1);
            canvas.centred(between, plan.big, &words, TEXT);
        }
        let is_free = !card.sending.is_writing;
        push(
            canvas,
            plan.send,
            if is_free { SEND } else { WRITES },
            is_free,
        );
        self.draw_leaflet(&mut canvas.part(plan.card, CARD), &self.leaflet(card));
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ if card.is_album() => "Стрелки вверху листают снимки. E - закрыть",
                _ => "Стрелки вверху меняют подпись. E - закрыть",
            });
            canvas.label(plan.head.0, y + tall - 14, 1, &way, DIM);
        }
    }

    /// Сама открытка: она же ляжет в файл.
    fn draw_leaflet(&self, canvas: &mut Canvas, leaflet: &Leaflet) {
        let (wide, tall) = CARD;
        canvas.rect(0, 0, wide, tall, LEAF);
        frame(canvas, Area(0, 0, wide, tall), RIM);
        let Area(x, y, across, down) = VIEW;
        frame(canvas, Area(x - 1, y - 1, across + 2, down + 2), INK);
        let rows = leaflet.view.chunks_exact(across as usize);
        for (v, row) in (y..y + down).zip(rows) {
            canvas.row(v)[x as usize..][..across as usize].copy_from_slice(row);
        }
        let (size, rows) = text::settle(&leaflet.words, 3, ROOM);
        let high = rows.len() as i32 * (7 * size + 4) - 4;
        let top = LINE.1 + (ROOM.1 - high) / 2;
        canvas.rows((LINE.0, top), size, &rows, INK);
        canvas.label(LINE.0, NOTE, 1, &leaflet.note, PALE);
        self.draw_stamp(canvas, leaflet.day);
    }

    /// Марка с котиком игрока и штемпель дня.
    fn draw_stamp(&self, canvas: &mut Canvas, day: Option<i64>) {
        let Area(x, y, wide, tall) = STAMP;
        let (tooth, step) = TOOTH;
        canvas.rect(x + 2, y + 2, wide - 4, tall - 4, SNOWY);
        for at in (0..wide - tooth).step_by(step as usize) {
            canvas.rect(x + 1 + at, y, tooth, 2, SNOWY);
            canvas.rect(x + 1 + at, y + tall - 2, tooth, 2, SNOWY);
        }
        for at in (0..tall - tooth).step_by(step as usize) {
            canvas.rect(x, y + 2 + at, 2, tooth, SNOWY);
            canvas.rect(x + wide - 2, y + 2 + at, 2, tooth, SNOWY);
        }
        canvas.rect(x + 6, y + 6, wide - 12, tall - 22, SKY);
        let middle = x + wide / 2;
        let sewn = Some(self.own_sewn().embroidery());
        title::kitty(canvas, (middle, y + tall - 33), self.look, sewn);
        // Выпускает марки сама планета.
        let planet = self.lang.text("Мурра");
        canvas.label(
            middle - (text::width(planet, 1) - 1) / 2,
            y + tall - 12,
            1,
            planet,
            INK,
        );
        let Some(day) = day else {
            return;
        };
        let (u, v) = MARK;
        let (stain, thick) = STAIN;
        let mut blot = |x: i32, y: i32| {
            let dot = &mut canvas.row(y)[x as usize];
            *dot = 0xff00_0000 | blend(*dot, stain, thick);
        };
        for y in -ROUND..=ROUND {
            for x in -ROUND..=ROUND {
                let away = x * x + y * y;
                if (ROUND * ROUND - ROUND..ROUND * ROUND + ROUND).contains(&away) {
                    blot(u + x, v + y);
                }
            }
        }
        for wave in 0..3 {
            for x in 0..26 {
                let y = [0, 1, 1, 0, -1, -1][(x / 2 % 6) as usize];
                blot(u - ROUND - 30 + x, v - 7 + 7 * wave + y);
            }
        }
        let day = day.to_string();
        for (row, words) in [self.lang.text("День"), day.as_str()]
            .into_iter()
            .enumerate()
        {
            let (words, half) = (words, (text::width(words, 1) - 1) / 2);
            canvas.label(u - half, v - 8 + 10 * row as i32, 1, words, stain);
        }
    }
}

/// Рамка в точку толщиной.
fn frame(canvas: &mut Canvas, Area(x, y, wide, tall): Area, color: u32) {
    canvas.rect(x, y, wide, 1, color);
    canvas.rect(x, y + tall - 1, wide, 1, color);
    canvas.rect(x, y, 1, tall, color);
    canvas.rect(x + wide - 1, y, 1, tall, color);
}
