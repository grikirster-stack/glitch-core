//! Страница «Главы» (scripts/ui/main_menu.gd): шесть глав «Первого рейса», о чём каждая и сколько звёзд котик за
//! неё уже получил.
#[cfg(test)]
mod tests;

use super::{
    centered, page, primary, shade, toggle, wide_button as button, Rect, BORDER, CONFIRM, GOLD,
    LIGHT, TEXT,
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
const ROW: Rect = (60, 56, 520, 26);
const STEP: i32 = 27;
const GO: Rect = (60, 312, 210, 34);
const ANEW: Rect = (280, 312, 160, 34);
const BACK: Rect = (450, 312, 130, 34);
/// Букв в строке о главе, крупной и мелкой.
const LETTERS: (usize, usize) = (43, 86);
pub(super) const STAR: [u8; 7] = [8, 28, 127, 62, 28, 54, 34];
/// К письмам Первой семёрки: кнопка в правом верхнем углу.
const LETTERS_KEY: Rect = (484, 12, 96, 26);

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Chapter(Chapter),
    /// Начать выбранную главу или продолжить её с места, которое помнит журнал.
    Go,
    /// Забыть журнал и начать её сначала.
    Anew,
    Back,
    /// Письма, в которые можно войти: [`super::letters`].
    Letters,
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    Fly(Chapter),
    Confirm(Chapter),
    Restart(Chapter),
    Letters,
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
    lang: crate::tr::Lang,
    rows: [Row; Chapter::ALL.len()],
    chosen: Chapter,
    focus: Spot,
    /// «Сначала» уже нажали. Со второго раза глава и правда начнётся сначала.
    restart: Option<crate::worlds::MapFile>,
    /// Почему глава не открылась.
    told: String,
}

/// Описание главы и чему она учит: верх, где они начинаются, и строка ответа под ними.
const ABOUT: (i32, i32) = (225, 300);

/// Описание главы крупно, если оно вместе с «чему учит» помещается над строкой ответа. Иначе мелко:
/// длинный перевод показываем целиком, а не обрезаем цель главы.
fn about(brief: &str, teaches: &str) -> (i32, Vec<String>, Vec<String>) {
    let teaches = wrap(teaches, LETTERS.1);
    let low = |big: i32, rows: usize| {
        ABOUT.0 + rows as i32 * (7 * big + 4) + 3 + teaches.len() as i32 * 9
    };
    let rows = wrap(brief, LETTERS.0);
    if rows.len() <= 3 && low(2, rows.len()) <= ABOUT.1 {
        return (2, rows, teaches);
    }
    (1, wrap(brief, LETTERS.1), teaches)
}

impl List {
    fn row(&self, chapter: Chapter) -> Row {
        self.rows[chapter.place().unwrap_or(0)]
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
        let rest = [(Spot::Back, BACK), (Spot::Letters, LETTERS_KEY)];
        spots.chain(rest).collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall))| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, _)| spot)
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        self.told.clear();
        if spot != Spot::Anew {
            let cancelling = self.restart.take().is_some();
            if cancelling && spot == Spot::Back {
                return None;
            }
        }
        match spot {
            Spot::Chapter(chapter) if !self.row(chapter).is_open => {
                self.told = self.lang.fill(
                    "Сначала пройди главу {n}",
                    &[("n", &(chapter.number() - 1).to_string())],
                );
                return None;
            }
            Spot::Chapter(chapter) => self.chosen = chapter,
            Spot::Go => return Some(Plea::Fly(self.chosen)),
            Spot::Anew if self.restart.is_some() => return Some(Plea::Restart(self.chosen)),
            Spot::Anew => {
                self.focus = spot;
                return Some(Plea::Confirm(self.chosen));
            }
            Spot::Back => return Some(Plea::Close),
            Spot::Letters => return Some(Plea::Letters),
        }
        self.focus = spot;
        None
    }

    /// Клавиши и геймпад. Рамка на строке сразу выбирает главу, второе нажатие её открывает.
    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let spots = self.spots();
        let now = spots.iter().position(|&(spot, _)| spot == self.focus);
        let now = now.unwrap_or(0);
        // Последней стоит кнопка «Письма», перед ней — «Назад».
        let letters = spots.len() - 1;
        let next = match (action, self.focus) {
            (Action::Close, _) => return self.press(Spot::Back),
            (Action::Enter | Action::Jump | Action::Use, Spot::Chapter(_)) => {
                return self.press(Spot::Go);
            }
            (Action::Enter | Action::Jump | Action::Use, focus) => return self.press(focus),
            (Action::Up, Spot::Chapter(_)) if now == 0 => letters,
            (Action::Down | Action::Save, Spot::Letters) => 0,
            (_, Spot::Letters) => letters,
            (Action::Up, Spot::Chapter(_)) => now - 1,
            (Action::Up, _) => self.chosen as usize,
            (Action::Down | Action::Save, Spot::Chapter(chapter)) => {
                // Закрытые главы рамка пропускает.
                let next = chapter.next().filter(|&next| self.row(next).is_open);
                next.map_or(Chapter::ALL.len(), |next| next as usize)
            }
            (Action::Right, Spot::Chapter(_)) => Chapter::ALL.len(),
            (Action::Right, _) => (now + 1).min(letters - 1),
            (Action::Left, Spot::Anew | Spot::Back) => now - 1,
            _ => now,
        };
        self.focus = spots[next].0;
        self.restart = None;
        self.told.clear();
        if let Spot::Chapter(chapter) = self.focus {
            self.chosen = chapter;
        }
        None
    }

    fn label(&self, spot: Spot) -> &'static str {
        let row = self.row(self.chosen);
        match spot {
            Spot::Anew if self.restart.is_some() => "Точно?",
            Spot::Anew => "Сначала",
            Spot::Back => "Назад",
            Spot::Letters => "Письма",
            _ if row.is_kept => "Продолжить",
            _ if row.stars.is_some() => "Ещё раз",
            _ => "Начать главу",
        }
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        let lang = self.lang;
        page(c, lang.text("Главы"), 3);
        centered(c, 320, 45, 1, lang.text(LEAD), LIGHT);
        let book = self.chosen.book();
        let teaches = lang.fill("Чему учит: {skill}", &[("skill", lang.text(book.teaches))]);
        let (big, brief, teaches) = about(lang.text(book.brief), &teaches);
        let mut y = ABOUT.0;
        for line in brief {
            c.label(ROW.0, y, big, &line, TEXT);
            y += 7 * big + 4;
        }
        for line in teaches {
            c.label(ROW.0, y + 3, 1, &line, LIGHT);
            y += 9;
        }
        let told = if self.restart.is_some() {
            "Журнал этой главы забудется. Нажми ещё раз, если уверен"
        } else {
            &self.told
        };
        centered(c, 320, ABOUT.1, 1, lang.text(told), GOLD);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            match spot {
                Spot::Chapter(chapter) => self.draw_row(c, chapter, rect, on),
                Spot::Go => button(
                    c,
                    rect,
                    lang.text(self.label(spot)),
                    true,
                    primary(on, held),
                ),
                Spot::Anew if self.restart.is_some() => {
                    button(c, rect, lang.text(self.label(spot)), on, CONFIRM);
                }
                _ => button(c, rect, lang.text(self.label(spot)), on, shade(on, held)),
            }
        }
    }

    fn draw_row(&self, c: &mut Canvas<'_>, chapter: Chapter, rect: Rect, on: bool) {
        let row = self.row(chapter);
        let is_chosen = chapter == self.chosen;
        toggle(c, rect, is_chosen, on && row.is_open);
        let (x, y, wide, tall) = rect;
        let ink = if row.is_open { TEXT } else { BORDER };
        let middle = y + (tall - 14) / 2;
        let title = format!(
            "{}. {}",
            chapter.number(),
            self.lang.text(chapter.book().title)
        );
        // Справа останутся звёзды и отметка «начата», в том числе в переводе.
        let size = if text::width(&title, 2) <= wide - 152 {
            2
        } else {
            1
        };
        c.label(x + 12, y + (tall - 7 * size) / 2, size, &title, ink);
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
        let mark = self.lang.text(mark);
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
        let chosen = profile.next_chapter().unwrap_or(Chapter::Mine);
        if let Some(menu) = &mut self.menu {
            menu.chapters = Some(List {
                lang: crate::tr::Lang::from_code(&profile.language),
                rows,
                chosen,
                focus: Spot::Chapter(chosen),
                restart: None,
                told: String::new(),
            });
        }
    }

    /// Сделать то, о чём просит эта страница.
    pub(super) fn heed_chapters(&mut self, plea: Option<Plea>) {
        let Some(plea) = plea else { return };
        let Some(menu) = &mut self.menu else { return };
        let Some(list) = &mut menu.chapters else {
            return;
        };
        let is_again = matches!(plea, Plea::Restart(_));
        let chapter = match plea {
            Plea::Close => {
                menu.chapters = None;
                return;
            }
            Plea::Confirm(chapter) => {
                list.restart = flights::snapshot(&self.worlds, chapter);
                if list.restart.is_none() {
                    list.told = "Журнал недоступен".into();
                }
                return;
            }
            Plea::Letters => return self.open_letters(),
            Plea::Fly(chapter) => chapter,
            Plea::Restart(chapter) => {
                let version = list.restart.take();
                if flights::discard(&self.worlds, chapter, version.as_ref()).is_err() {
                    list.told = "Журнал изменился или недоступен".into();
                    return;
                }
                chapter
            }
        };
        menu.chapters = None;
        // Главу выбрали сами, пусть и пройденную, — с неё и картинки: пересмотреть их больше негде.
        self.fly(chapter, !is_again);
    }
}
