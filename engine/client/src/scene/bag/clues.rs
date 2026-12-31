//! Окно доски улик: снимки из писем семёрки, красная нитка и версии Кира. Рисунок — в [`mur_glitch_core::aerial`], а
//! когда вешают снимок, решает мир. Нажал на снимок — видно, что из письма узнали, а само письмо открывает журнал.
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press,
    steer::nearest,
    Area, Scene,
};
use crate::{
    render::Canvas,
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::{
    aerial::{guesses, Corkboard, BOARD, CLUES, SHOTS},
    canvas,
    lore::letter_title,
    math::Vec2,
};

const NAME: &str = "Доска улик";
const SOLVED: &str = "Дело раскрыто!";
const GUESSES: &str = "Версии Кира";
const READ: &str = "Читать письмо";
/// Письма ещё нет, и оно есть, а на доске не висит.
const MISSING: &str = "Ещё не найдено. Лети туда и ищи конверты над терминалами.";
const WAITS: &str = "Письмо у тебя! Покажи его Тиму и Киру.";

/// Ушёл дальше стольких точек от доски — окно закрылось.
const REACH: f64 = 90.;
/// Зачёркнутая версия и чернила, которыми её зачеркнули.
const CROSSED: u32 = 0xa7afc4;
const RED: u32 = 0xe0483c;

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Sheet {
    big: i32,
    frame: Area,
    close: Area,
    head: (i32, i32),
    /// Левый верхний угол доски.
    board: (i32, i32),
    /// Что узнали из выбранного письма, кнопка под этим и версии Кира с шагом строк.
    note: Area,
    read: Area,
    guesses: Area,
    step: i32,
}

/// Окно на весь экран телефона.
static THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (8, 14),
    board: (6, 52),
    note: Area(360, 44, 272, 112),
    read: Area(360, 159, 272, 32),
    guesses: Area(360, 198, 272, 154),
    step: 17,
};

/// Окно под мышь.
static DESK: Sheet = Sheet {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    head: (62, 18),
    board: (61, 34),
    note: Area(414, 38, 164, 66),
    read: Area(414, 108, 164, 20),
    guesses: Area(414, 142, 164, 150),
    step: 14,
};

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Photo(usize),
    Read,
    Close,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Clues {
    /// Какой снимок рассматривают.
    chosen: usize,
}

/// Строки: где первая, какими буквами и они сами.
type Rows = ((i32, i32), i32, Vec<String>);

impl Sheet {
    /// Имя письма и то, что из него узнали: длинное имя занимает две строки, остальное — улике.
    fn lay_note(&self, [head, fact]: &[String; 2]) -> [Rows; 2] {
        let (Area(x, y, wide, tall), line) = (self.note, 7 * self.big + 4);
        let (size, rows) = text::settle(head, self.big, (wide, 2 * line - 4));
        let below = rows.len() as i32 * (7 * size + 4) + self.big;
        let (small, fact) = text::settle(fact, self.big, (wide, tall - below));
        [((x, y), size, rows), ((x, y + below), small, fact)]
    }

    fn photo(&self, land: usize) -> Area {
        let photo = Corkboard::photo(land);
        let (left, top) = self.board;
        Area(
            left + photo.x as i32,
            top + photo.y as i32,
            photo.w as i32,
            photo.h as i32,
        )
    }
}

impl Scene {
    fn clue_sheet(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Доска открывается на снимке, который повесили последним.
    pub(in crate::scene) fn open_clues(&mut self) {
        self.end_touch();
        let last = self.world.aerial.case.pins().last();
        let chosen = last.map_or(0, |&land| land.into());
        self.clues = Some(Clues { chosen });
        self.chirp(1.1);
    }

    /// Отошёл от доски, или она переехала — окно закрывается само.
    pub(in crate::scene) fn step_clues(&mut self) {
        let hero = self.world.hero.position;
        let board = self.world.clue_board();
        if board.is_none_or(|(at, _)| at.distance_to(hero) > REACH) {
            self.clues = None;
        }
    }

    /// Есть ли что читать: письмо сложено, даже если снимка на доске ещё нет.
    fn can_read(&self, land: usize) -> bool {
        self.world.diary.is_whole(land as u8)
    }

    fn clue_spots(&self, clues: &Clues) -> Vec<(Spot, Area)> {
        let sheet = self.clue_sheet();
        let photos = (0..SHOTS).map(|land| (Spot::Photo(land), sheet.photo(land)));
        let read = self.can_read(clues.chosen);
        let read = read.then_some((Spot::Read, sheet.read));
        photos
            .chain(read)
            .chain([(Spot::Close, sheet.close)])
            .collect()
    }

    pub(super) fn clues_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.clue_spots(self.clues.as_ref()?))
    }

    pub(super) fn press_clues(&mut self) {
        let Some(clues) = &self.clues else {
            return;
        };
        let at = self.cursor();
        let mut spots = self.clue_spots(clues).into_iter();
        let spot = spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot);
        let is_outside = !self.phone && !self.clue_sheet().frame.holds(at);
        match spot {
            Some(Spot::Photo(land)) => self.choose_clue(land),
            Some(Spot::Read) => self.read_clue(),
            Some(Spot::Close) => self.clues = None,
            None if is_outside => self.clues = None,
            None => {}
        }
    }

    fn choose_clue(&mut self, land: usize) {
        if let Some(clues) = &mut self.clues {
            clues.chosen = land;
        }
        self.chirp(1.2);
    }

    /// Само письмо — в журнале.
    fn read_clue(&mut self) {
        if let Some(clues) = self.clues.take() {
            self.open_letter(clues.chosen as u8);
        }
    }

    /// Рамка на шаг: по снимкам, к кнопке и к крестику. Снимок под рамкой сразу и выбран.
    pub(super) fn steer_clues(&mut self, way: (i32, i32)) {
        let Some(clues) = &self.clues else {
            return;
        };
        let (sheet, spots) = (self.clue_sheet(), self.clue_spots(clues));
        let chosen = sheet.photo(clues.chosen);
        if !self.window.steered {
            return self.point_to(chosen);
        }
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at));
        let from = now.map_or(chosen, |&(_, area)| area);
        if let Some((spot, area)) = nearest(from, way, spots.into_iter()) {
            self.point_to(area);
            if let Spot::Photo(land) = spot {
                self.choose_clue(land);
            }
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_clues(&self, canvas: &mut Canvas, clues: &Clues) {
        let (sheet, case) = (self.clue_sheet(), &self.world.aerial.case);
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let (head, ink) = if case.is_solved() {
            (SOLVED, title::GOLD)
        } else {
            (NAME, TITLE)
        };
        let room = sheet.close.0 - x - 16;
        canvas.say(sheet.head, sheet.big, room, head, ink);
        let close = if self.phone { "Закрыть" } else { "×" };
        let close = self.lang.text(close);
        self.draw_push(canvas, (sheet.close, sheet.big), close, (CELL, EDGE), true);

        let mut sketch = canvas::Canvas::default();
        let corner = Vec2::new(sheet.board.0.into(), sheet.board.1.into());
        sketch.aside(corner, |sketch| {
            let board = Corkboard {
                pins: case.pins(),
                is_solved: case.is_solved(),
                yarn: self.world.yarn(),
                chosen: clues.chosen,
                time: self.world.aerial.time,
                calm: self.less_glitch,
            };
            board.draw(sketch);
        });
        canvas.sketch(&sketch.list);
        if self.window.steered {
            let (at, spots) = (self.cursor(), self.clue_spots(clues));
            if let Some((_, area)) = spots.into_iter().find(|(_, area)| area.holds(at)) {
                canvas.steered(area);
            }
        }
        self.draw_clue_note(canvas, clues.chosen);
        self.draw_guesses(canvas, clues.chosen);
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ => "ЛКМ по снимку - что узнали. E - закрыть",
            });
            let hint = (sheet.note.0, y + tall - 24);
            let (size, rows) = text::settle(&way, 1, (sheet.note.2, 18));
            canvas.rows(hint, size, &rows, DIM);
        }
    }

    /// Что узнали из этого письма, а нет его — где искать.
    fn draw_clue_note(&self, canvas: &mut Canvas, land: usize) {
        let sheet = self.clue_sheet();
        let is_pinned = self.world.aerial.case.pins().contains(&(land as u8));
        let words = match (is_pinned, self.can_read(land)) {
            (true, _) => CLUES[land].fact,
            (false, true) => WAITS,
            (false, false) => MISSING,
        };
        let words = [letter_title(land as u8), words].map(|words| self.tell(words));
        let inks = [title::GOLD, TEXT];
        for ((at, size, rows), ink) in sheet.lay_note(&words).into_iter().zip(inks) {
            canvas.rows(at, size, &rows, ink);
        }
        if self.can_read(land) {
            let paper = (title::CHOSEN, title::MINT);
            let words = self.lang.text(READ);
            self.draw_push(canvas, (sheet.read, sheet.big), words, paper, true);
        }
    }

    /// Версии Кира столбиком: все прежние зачёркнуты, а та, что из выбранного письма, — ярче.
    fn draw_guesses(&self, canvas: &mut Canvas, chosen: usize) {
        let (sheet, case) = (self.clue_sheet(), &self.world.aerial.case);
        let Area(x, y, wide, _) = sheet.guesses;
        let big = sheet.big;
        canvas.say((x, y), big, wide, GUESSES, TITLE);
        let last = case.pins().len();
        for (row, guess) in guesses(case.pins()).enumerate() {
            let words = format!("{}. {}", row + 1, self.lang.text(guess));
            let line = y + 7 * big + 6 + row as i32 * sheet.step;
            let is_chosen = row > 0 && usize::from(case.pins()[row - 1]) == chosen;
            let ink = match () {
                () if row == last && case.is_solved() => title::GOLD,
                () if row == last || is_chosen => TEXT,
                () => CROSSED,
            };
            // Черта под буквами: зачёркнутое тоже хочется прочесть.
            if row < last {
                let from = x + text::width("1. ", big);
                let long = text::width(&words, big).min(wide) - text::width("1. ", big);
                canvas.rect(from - 2, line + 3 * big, long + 4, big, RED);
            }
            canvas.say((x, line), big, wide, &words, ink);
        }
    }
}

const _: () = assert!(BOARD.0 as i32 == 344 && BOARD.1 as i32 == 300);
