//! Страница «Главы» (scripts/ui/main_menu.gd): пять глав «Первого рейса», о чём каждая и сколько звёзд котик за
//! неё уже получил.
#[cfg(test)]
mod tests;

use super::{
    centered,
    lobby::{button, shade},
    panel, Rect, BORDER, GOLD, LIGHT, MINT, TEXT,
};
use crate::{
    render::Canvas,
    text::{self, wrap},
    worlds::flights,
    Action, App,
};
use mur_glitch_core::campaign::Chapter;

const LEAD: &str = "Первый рейс Мурграда. Проведи почтовый котолёт к троим котикам в Снегу";
/// Строка первой главы и шаг до следующей.
const ROW: Rect = (60, 54, 520, 28);
const STEP: i32 = 32;
const GO: Rect = (60, 312, 210, 34);
const ANEW: Rect = (280, 312, 160, 34);
const BACK: Rect = (450, 312, 130, 34);
/// Букв в строке о главе, крупной и мелкой.
const LETTERS: (usize, usize) = (43, 86);
const STAR: [u8; 7] = [8, 28, 127, 62, 28, 54, 34];
/// «Начать» — главная кнопка, как «Играть» в меню.
const MAIN: [u32; 3] = [0x176858, 0x208771, 0x0e504b];

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Chapter(Chapter),
    /// Начать выбранную главу или продолжить её с места, которое помнит журнал.
    Go,
    /// Забыть журнал и начать её сначала.
    Anew,
    Back,
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    Fly(Chapter),
    Restart(Chapter),
}

/// Что известно о главе.
#[derive(Clone, Copy, Debug)]
struct Row {
    is_open: bool,
    /// Лучший результат. `None` — ещё не проходили.
    stars: Option<u8>,
    /// Её ждёт путевой журнал.
    is_kept: bool,
}

pub(super) struct List {
    rows: [Row; Chapter::ALL.len()],
    chosen: Chapter,
    focus: Spot,
    /// «Сначала» уже нажали. Со второго раза глава и правда начнётся сначала.
    is_sure: bool,
    /// Почему глава не открылась.
    told: String,
}

impl List {
    fn row(&self, chapter: Chapter) -> Row {
        self.rows[chapter as usize]
    }

    /// Номер выбранной главы.
    pub fn chosen(&self) -> usize {
        self.chosen.number()
    }

    /// Все кнопки и их места.
    fn spots(&self) -> Vec<(Spot, Rect)> {
        let (x, y, wide, tall) = ROW;
        let rows = Chapter::ALL.map(|chapter| {
            let place = (x, y + STEP * chapter as i32, wide, tall);
            (Spot::Chapter(chapter), place)
        });
        let is_kept = self.row(self.chosen).is_kept;
        let anew = is_kept.then_some((Spot::Anew, ANEW));
        let spots = rows.into_iter().chain([(Spot::Go, GO)]).chain(anew);
        spots.chain([(Spot::Back, BACK)]).collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall))| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, _)| spot)
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        let is_sure = std::mem::take(&mut self.is_sure);
        self.told.clear();
        match spot {
            Spot::Chapter(chapter) if !self.row(chapter).is_open => {
                self.told = format!("Сначала пройди главу {}", chapter.number() - 1);
                return None;
            }
            Spot::Chapter(chapter) => self.chosen = chapter,
            Spot::Go => return Some(Plea::Fly(self.chosen)),
            Spot::Anew if is_sure => return Some(Plea::Restart(self.chosen)),
            Spot::Anew => self.is_sure = true,
            Spot::Back => return Some(Plea::Close),
        }
        self.focus = spot;
        None
    }

    /// Клавиши и геймпад. Рамка на строке сразу выбирает главу, второе нажатие её открывает.
    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let spots = self.spots();
        let now = spots.iter().position(|&(spot, _)| spot == self.focus);
        let now = now.unwrap_or(0);
        let next = match (action, self.focus) {
            (Action::Close, _) => return Some(Plea::Close),
            (Action::Enter | Action::Jump | Action::Use, Spot::Chapter(_)) => {
                return self.press(Spot::Go);
            }
            (Action::Enter | Action::Jump | Action::Use, focus) => return self.press(focus),
            (Action::Up, Spot::Chapter(_)) => now.saturating_sub(1),
            (Action::Up, _) => self.chosen as usize,
            (Action::Down | Action::Save, Spot::Chapter(chapter)) => {
                // Закрытые главы рамка пропускает.
                let next = chapter.next().filter(|&next| self.row(next).is_open);
                next.map_or(Chapter::ALL.len(), |next| next as usize)
            }
            (Action::Right, Spot::Chapter(_)) => Chapter::ALL.len(),
            (Action::Right, _) => (now + 1).min(spots.len() - 1),
            (Action::Left, Spot::Anew | Spot::Back) => now - 1,
            _ => now,
        };
        self.focus = spots[next].0;
        self.is_sure = false;
        self.told.clear();
        if let Spot::Chapter(chapter) = self.focus {
            self.chosen = chapter;
        }
        None
    }

    fn label(&self, spot: Spot) -> &'static str {
        let row = self.row(self.chosen);
        match spot {
            Spot::Anew if self.is_sure => "Точно?",
            Spot::Anew => "Сначала",
            Spot::Back => "Назад",
            _ if row.is_kept => "Продолжить",
            _ if row.stars.is_some() => "Ещё раз",
            _ => "Начать главу",
        }
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        centered(c, 320, 12, 3, "Главы", MINT);
        centered(c, 320, 39, 1, LEAD, LIGHT);
        let book = self.chosen.book();
        let mut y = 220;
        for line in wrap(book.brief, LETTERS.0) {
            c.label(ROW.0, y, 2, &line, TEXT);
            y += 18;
        }
        let teaches = format!("Чему учит: {}", book.teaches);
        c.label(ROW.0, y + 3, 1, &text::cut(&teaches, LETTERS.1), LIGHT);
        let told = if self.is_sure {
            "Журнал этой главы забудется. Нажми ещё раз, если уверен"
        } else {
            &self.told
        };
        centered(c, 320, 298, 1, told, GOLD);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            match spot {
                Spot::Chapter(chapter) => self.draw_row(c, chapter, rect, on, held),
                Spot::Go => {
                    let fill = MAIN[usize::from(on) + usize::from(on && held)];
                    button(c, rect, self.label(spot), true, fill);
                }
                _ => button(c, rect, self.label(spot), on, shade(on, held)),
            }
        }
    }

    fn draw_row(&self, c: &mut Canvas<'_>, chapter: Chapter, rect: Rect, on: bool, held: bool) {
        let row = self.row(chapter);
        let is_chosen = chapter == self.chosen;
        let edge = if on || is_chosen { MINT } else { BORDER };
        let fill = if is_chosen && !on {
            0x1b3a48
        } else {
            shade(on && row.is_open, held)
        };
        panel(c, rect, edge, fill);
        let (x, y, wide, tall) = rect;
        let ink = if row.is_open { TEXT } else { BORDER };
        let middle = y + (tall - 14) / 2;
        let title = format!("{}. {}", chapter.number(), chapter.book().title);
        c.label(x + 12, middle, 2, &title, ink);
        let mut right = x + wide - 12;
        // Звёзд может и не быть: старые версии игры их не считали.
        let stars = row.stars.unwrap_or(0);
        for i in (0..3).filter(|_| stars > 0) {
            right -= if i == 0 { 14 } else { 18 };
            let ink = if 3 - i <= stars { GOLD } else { BORDER };
            c.symbol(right, middle, 2, &STAR, 7, ink);
        }
        let (mark, ink) = match row {
            Row { is_kept: true, .. } => ("начата", GOLD),
            Row { is_open: false, .. } => ("закрыта", LIGHT),
            Row { stars: Some(0), .. } => ("пройдена", LIGHT),
            _ => return,
        };
        let right = if stars > 0 { right - 12 } else { right };
        c.label(
            right - text::width(mark, 1),
            y + (tall - 7) / 2,
            1,
            mark,
            ink,
        );
    }
}

impl App {
    /// Открыть «Главы». Выбрана та, до которой дошло дело.
    pub(super) fn open_chapters(&mut self) {
        let profile = &self.profile;
        let laurels = profile.laurels();
        let rows = Chapter::ALL.map(|chapter| Row {
            is_open: chapter.is_open(&profile.campaign_done),
            stars: profile
                .has_passed(chapter)
                .then_some(laurels[chapter as usize]),
            is_kept: flights::path(&self.worlds, chapter).is_file(),
        });
        let chosen = profile.next_chapter().unwrap_or(Chapter::Snow);
        if let Some(menu) = &mut self.menu {
            menu.chapters = Some(List {
                rows,
                chosen,
                focus: Spot::Chapter(chosen),
                is_sure: false,
                told: String::new(),
            });
        }
    }

    /// Сделать то, о чём просит эта страница.
    pub(super) fn heed_chapters(&mut self, plea: Option<Plea>) {
        let Some(plea) = plea else { return };
        if let Some(menu) = &mut self.menu {
            menu.chapters = None;
        }
        match plea {
            Plea::Close => {}
            Plea::Fly(chapter) => self.begin_flight(chapter),
            Plea::Restart(chapter) => {
                flights::discard(&self.worlds, chapter);
                self.begin_flight(chapter);
            }
        }
    }
}
