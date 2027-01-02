//! Страница «Письма» (docs/adr/0039-answer-me.md, шестьдесят четвёртый проход): письма Первой семёрки, в которые можно войти. Конверт
//! открывается, когда письмо сложено в любом из миров игрока: что внутри, он уже знает. Своих миров такое письмо не трогает.
#[cfg(test)]
mod tests;

use super::{
    centered, chapters::STAR, land_name, page, primary, shade, toggle, wide_button as button, Rect,
    BORDER, GOLD, LIGHT, MINT, TEXT,
};
use crate::{
    render::Canvas,
    text::{self, wrap},
    worlds::flights,
    Action, App,
};
use mur_glitch_core::{
    campaign::Chapter,
    canvas,
    letters::Envelope,
    lore::Lore,
    math::Vec2,
    world::{author, Author},
};

const LEAD: &str = "Сложи письмо — и сможешь войти в него: побудь тем, кто его написал";
const ALL_LIVED: &str = "Все семь писем прожиты. Первая семёрка ждёт тебя на краю карты!";
const CLOSED: &str = "Это письмо ещё не сложено. Его кусочки — в терминалах этого края.";
/// Сторона карточки с конвертом и верх их ряда.
const CARD: (i32, i32) = (70, 76);
const GAP: i32 = 5;
const TOP: i32 = 62;
/// Во сколько раз конверт на карточке крупнее, чем в мире, и где он на ней.
const ZOOM: f32 = 4.;
const SEAL: (i32, i32) = (8, 6);
/// Букв в строке под ним: длинное название края займёт две.
const CAPTION: usize = 11;
/// Где стоит тот, кто написал выбранное письмо, и во сколько раз он крупнее.
const FEET: (i32, i32) = (112, 258);
const BIG: f64 = 3.4;
/// Слова о письме: угол, ширина и сколько строк помещается.
const ABOUT: (i32, i32) = (196, 160);
const LETTERS: usize = 31;
const TOLD: i32 = 292;
const GO: Rect = (120, 312, 230, 34);
const BACK: Rect = (360, 312, 160, 34);

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Letter(Chapter),
    Go,
    Back,
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    Enter(Chapter),
}

/// Что известно о письме.
#[derive(Clone, Copy, Debug)]
struct Row {
    letter: Chapter,
    is_open: bool,
    /// В нём уже побывали, или в нём остановились посередине.
    is_lived: bool,
    is_kept: bool,
}

pub(super) struct Desk {
    lang: crate::tr::Lang,
    rows: Vec<Row>,
    chosen: usize,
    focus: Spot,
    lore: Lore,
    home: i64,
    /// Часы рисунка.
    time: f64,
    calm: bool,
}

impl Desk {
    fn row(&self) -> Row {
        self.rows[self.chosen]
    }

    /// Ряд карточек стоит посередине, сколько бы их ни было.
    fn card(&self, number: usize) -> Rect {
        let count = self.rows.len() as i32;
        let (wide, tall) = CARD;
        let left = (640 - count * (wide + GAP) + GAP) / 2;
        (left + number as i32 * (wide + GAP), TOP, wide, tall)
    }

    /// Все кнопки и их места. Войти можно только в сложенное письмо.
    fn spots(&self) -> Vec<(Spot, Rect)> {
        let cards = self.rows.iter().enumerate();
        let cards = cards.map(|(i, row)| (Spot::Letter(row.letter), self.card(i)));
        let go = self.row().is_open.then_some((Spot::Go, GO));
        cards.chain(go).chain([(Spot::Back, BACK)]).collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall))| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, _)| spot)
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        match spot {
            Spot::Letter(letter) => self.choose(letter),
            Spot::Go => return Some(Plea::Enter(self.row().letter)),
            Spot::Back => return Some(Plea::Close),
        }
        self.focus = spot;
        None
    }

    fn choose(&mut self, letter: Chapter) {
        let place = self.rows.iter().position(|row| row.letter == letter);
        self.chosen = place.unwrap_or(self.chosen);
    }

    /// Клавиши и геймпад. Рамка на конверте сразу его выбирает, второе нажатие — входит.
    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let (count, is_open) = (self.rows.len(), self.row().is_open);
        let step = |by: i32| (self.chosen as i32 + by).clamp(0, count as i32 - 1) as usize;
        let on_card = matches!(self.focus, Spot::Letter(_));
        let low = if is_open { Spot::Go } else { Spot::Back };
        self.focus = match action {
            Action::Close => return Some(Plea::Close),
            Action::Enter | Action::Jump | Action::Use if on_card && is_open => {
                return self.press(Spot::Go);
            }
            Action::Enter | Action::Jump | Action::Use => return self.press(self.focus),
            Action::Left if on_card => Spot::Letter(self.rows[step(-1)].letter),
            Action::Right if on_card => Spot::Letter(self.rows[step(1)].letter),
            Action::Left => low,
            Action::Right => Spot::Back,
            Action::Up => Spot::Letter(self.row().letter),
            Action::Down | Action::Save => low,
            _ => self.focus,
        };
        if let Spot::Letter(letter) = self.focus {
            self.choose(letter);
        }
        None
    }

    pub fn advance(&mut self, ms: u32) {
        self.time += f64::from(ms.min(250)) / 1000.;
    }

    fn label(&self) -> &'static str {
        match self.row() {
            Row { is_kept: true, .. } => "Продолжить",
            Row { is_lived: true, .. } => "Ещё раз",
            _ => "Войти в письмо",
        }
    }

    fn author(&self) -> Option<Author> {
        author(self.home, &self.lore.crew, self.row().letter.letter()?)
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        let lang = self.lang;
        page(c, lang.text("Письма Первой семёрки"), 2);
        let is_whole = self.rows.iter().all(|row| row.is_lived);
        let lead = if is_whole { ALL_LIVED } else { LEAD };
        centered(c, 320, 42, 1, lang.text(lead), LIGHT);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            match spot {
                Spot::Letter(letter) => self.draw_card(c, letter, rect, on),
                Spot::Go => button(c, rect, lang.text(self.label()), true, primary(on, held)),
                Spot::Back => button(c, rect, lang.text("Назад"), on, shade(on, held)),
            }
        }
        self.draw_about(c);
    }

    fn draw_card(&self, c: &mut Canvas<'_>, letter: Chapter, rect: Rect, on: bool) {
        let rows = self.rows.iter().enumerate();
        let Some((number, row)) = rows.into_iter().find(|(_, row)| row.letter == letter) else {
            return;
        };
        toggle(c, rect, number == self.chosen, on);
        let (x, y, wide, tall) = rect;
        let mut sketch = canvas::Canvas::default();
        sketch.enlarged(ZOOM, |sketch| Envelope::Lore.icon(sketch));
        // Чего ещё не сложили, то видно едва.
        let share = if row.is_open { 256 } else { 70 };
        c.faded((x + SEAL.0 - 4, y + SEAL.1 - 6), (64, 52), share, |c| {
            c.sketch(&sketch.list);
        });
        if row.is_lived {
            c.symbol(x + wide - 18, y + 5, 2, &STAR, 7, GOLD);
        }
        let land = letter.letter().map(|land| land_name(self.lang, land));
        let land = land.unwrap_or_default();
        let ink = if row.is_open { TEXT } else { BORDER };
        let rows = wrap(&land, CAPTION);
        let mut low = y + tall - 3 - 9 * rows.len() as i32;
        for line in rows {
            centered(c, x + wide / 2, low, 1, &line, ink);
            low += 9;
        }
    }

    /// О выбранном письме: кто его написал и что там случилось.
    fn draw_about(&self, c: &mut Canvas<'_>) {
        let (lang, row) = (self.lang, self.row());
        let book = row.letter.book();
        let (x, mut y) = ABOUT;
        let ink = if row.is_open { MINT } else { BORDER };
        let (size, title) = text::squeeze(lang.text(book.title), 2, 620 - x);
        c.label(x, y, size, &title, ink);
        y += 24;
        let words = if row.is_open { book.brief } else { CLOSED };
        let ink = if row.is_open { TEXT } else { LIGHT };
        for line in wrap(lang.text(words), LETTERS) {
            c.label(x, y, 2, &line, ink);
            y += 18;
        }
        let Some(author) = self.author().filter(|_| row.is_open) else {
            return;
        };
        let mut sketch = canvas::Canvas::default();
        let feet = Vec2::new(FEET.0.into(), FEET.1.into());
        author.draw(&mut sketch, feet, BIG, self.time, self.calm);
        c.sketch(&sketch.list);
        let name = lang.quote(lang.text(author.cat.callsign));
        let (size, name) = text::squeeze(&name, 2, 2 * FEET.0 - 20);
        centered(c, FEET.0, FEET.1 + 14, size, &name, TEXT);
        centered(c, FEET.0, FEET.1 + 32, 1, lang.text(author.role), LIGHT);
        if row.is_lived && !row.is_kept {
            centered(
                c,
                400,
                TOLD,
                1,
                lang.text("Это письмо уже прожито. Войти можно и снова!"),
                GOLD,
            );
        }
    }
}

impl App {
    /// Открыть «Письма». Выбрано первое, в котором ещё не были.
    pub(crate) fn open_letters(&mut self) {
        let profile = &self.profile;
        let found = profile.letters;
        let rows = Chapter::LETTERS.map(|letter| Row {
            letter,
            is_open: letter.letter().is_some_and(|land| found.lands.has(land)),
            is_lived: profile.has_passed(letter),
            is_kept: flights::path(&self.worlds, letter).is_file(),
        });
        let rows = Vec::from(rows);
        let waits = |row: &Row| row.is_open && (row.is_kept || !row.is_lived);
        let chosen = rows.iter().position(waits);
        let chosen = chosen.or_else(|| rows.iter().position(|row| row.is_open));
        let chosen = chosen.unwrap_or(0);
        if let Some(menu) = &mut self.menu {
            menu.letters = Some(Desk {
                lang: crate::tr::Lang::from_code(&profile.language),
                focus: Spot::Letter(rows[chosen].letter),
                rows,
                chosen,
                lore: Lore::generate(found.home, found.home),
                home: found.home,
                time: 0.,
                calm: profile.less_glitch,
            });
        }
    }

    /// Сделать то, о чём просит эта страница.
    pub(super) fn heed_letters(&mut self, plea: Option<Plea>) {
        let Some(menu) = &mut self.menu else { return };
        match plea {
            None => {}
            Some(Plea::Close) => menu.letters = None,
            Some(Plea::Enter(letter)) => {
                (menu.letters, menu.chapters) = (None, None);
                self.fly(letter, true);
            }
        }
    }
}
