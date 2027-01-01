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
    sending::{Sending, SEND, WRITES},
    steer::nearest,
    Area, Scene,
};
use crate::{
    album::{self, Snap},
    leaflet::{note, Leaflet, Sitter, CARD, COPIED, LEAF, SNAPSHOT},
    render::Canvas,
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::terrain::Biome;
use std::sync::Arc;

const NAME: &str = "Открытка";
/// Подписи, которые годятся где угодно. Первой стоит привет из этого края, а в Новый год — поздравление.
const WORDS: [&str; 3] = [
    "Я здесь, отзовись!",
    "Смотри, как у меня тут!",
    "Прилетай в гости!",
];
const HOLIDAY: &str = "С Новым годом!";

/// Котик на снимке стоит ниже середины: над ним видно небо.
const HORIZON: i32 = 128;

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

    fn album_page(&self, page: usize) -> Pages {
        Pages::Album(self.album.borrow_mut().snap(page))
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
    pub(crate) fn snapshot(&self) -> Vec<u32> {
        let (wide, tall) = self.shape.size;
        let mut dots = vec![0; (wide * tall) as usize];
        let mut canvas = Canvas::new(&mut dots, (wide, tall));
        canvas.lang = self.lang;
        self.draw_land(&mut canvas);
        let hero = self.world.hero.position;
        let (x, y) = self.onto((hero.x.round() as i32, hero.y.round() as i32));
        let (across, down) = SNAPSHOT;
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

    /// Номер этого мира, если в такой же может заглянуть и друг: не в гостях, не в главе, не на звезде и не в новом мире.
    pub(in crate::scene) fn postcard_seed(&self) -> Option<i64> {
        let world = &self.world;
        let is_own = self.party.is_none() && !world.is_workshop() && !world.is_story();
        (is_own && !world.is_beyond()).then_some(world.land.seed)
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
                note: note(self.lang, self.postcard_seed()),
                day: Some(self.world.clock.day),
            },
            Pages::Album(snap) => Leaflet::of(snap.as_deref(), self.lang),
        }
    }

    fn sitter(&self) -> Sitter<'_> {
        (self.look, self.own_sewn().embroidery())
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
        let parcel = self.leaflet(card).parcel(self.lang, self.sitter());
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
                let name = if card.is_album() { album::NAME } else { NAME };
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
        self.leaflet(card)
            .draw(&mut canvas.part(plan.card, CARD), self.sitter());
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ if card.is_album() => "Стрелки вверху листают снимки. E - закрыть",
                _ => "Стрелки вверху меняют подпись. E - закрыть",
            });
            canvas.label(plan.head.0, y + tall - 14, 1, &way, DIM);
        }
    }
}
