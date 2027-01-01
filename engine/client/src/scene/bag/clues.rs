//! Окно доски улик: снимки из писем семёрки, красная нитка и версии Кира. Рисунок — в [`mur_glitch_core::aerial`], а
//! когда вешают снимок, решает мир. Нажал на снимок — видно, что из письма узнали, а само письмо открывает журнал.
//!
//! За письмами идут дела по сказкам звёзд, их листают стрелками: у каждого друга — его строчка. А досмотрели первую
//! сказку в театре — отсюда же сочиняют и свою ([`super::storybook`]).
#[cfg(test)]
pub(super) mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press,
    steer::nearest,
    storybook::INVITE,
    Area, Scene,
};
use crate::{
    render::Canvas,
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::{
    aerial::{guesses, star_case, Corkboard, Skyboard, StarCase, BOARD, CLUES, SHOTS},
    afar::{tales::tale, ROUND},
    canvas::{self, Rect},
    lore::letter_title,
    math::Vec2,
    world::Command,
};

const NAME: &str = "Доска улик";
const SOLVED: &str = "Дело раскрыто!";
const GUESSES: &str = "Версии Кира";
const READ: &str = "Читать письмо";
/// Письма ещё нет, и оно есть, а на доске не висит.
const MISSING: &str = "Ещё не найдено. Лети туда и ищи конверты над терминалами.";
const WAITS: &str = "Письмо у тебя! Покажи его Тиму и Киру.";
/// У сказки звёзд версия одна. А звезда, которой ещё нет, — под знаками вопроса.
const GUESS: &str = "Версия Кира";
const UNTOLD: [&str; 2] = ["???", "Эту строчку знает звезда, которая ещё не стучала."];

/// Заголовок над словами о том, почему сказку сейчас не покажут.
const REPLAY: &str = "Сказка ещё раз";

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
    /// Листать дела, а между стрелками — которое это.
    back: Area,
    next: Area,
    /// Левый верхний угол доски.
    board: (i32, i32),
    /// Что узнали из выбранного письма, кнопка под этим и версии Кира с шагом строк.
    note: Area,
    read: Area,
    guesses: Area,
    step: i32,
    /// «Сочини свою» под делом звёзд.
    own: Area,
}

/// Окно на весь экран телефона.
static THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (8, 14),
    back: Area(360, 4, 40, 34),
    next: Area(494, 4, 40, 34),
    board: (6, 52),
    note: Area(360, 44, 272, 112),
    read: Area(360, 159, 272, 32),
    guesses: Area(360, 198, 272, 154),
    step: 17,
    own: Area(360, 316, 272, 36),
};

/// Окно под мышь.
static DESK: Sheet = Sheet {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    head: (62, 18),
    back: Area(414, 14, 15, 15),
    next: Area(494, 14, 15, 15),
    board: (61, 34),
    note: Area(414, 38, 164, 66),
    read: Area(414, 108, 164, 20),
    guesses: Area(414, 142, 164, 150),
    step: 14,
    own: Area(414, 232, 164, 22),
};

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Photo(usize),
    Read,
    /// Снимок со сцены: показать сказку ещё раз.
    Replay,
    /// Сочинить свою.
    Own,
    /// Прежнее дело и следующее.
    Turn(i32),
    Close,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Clues {
    /// Которое дело: ноль — письма, дальше — сказки звёзд по порядку.
    page: usize,
    /// Какой снимок или портрет рассматривают.
    chosen: usize,
    /// Почему сказку сейчас не покажут.
    told: Option<&'static str>,
}

/// Строки: где первая, какими буквами и они сами.
type Rows = ((i32, i32), i32, Vec<String>);

impl Sheet {
    /// Что написано о снимке: имя занимает до двух строк, остальное — улике. У звёзд нет кнопки под строчкой, и места
    /// больше.
    fn lay_note(&self, [head, fact]: &[String; 2], page: usize) -> [Rows; 2] {
        let (Area(x, y, wide, tall), line) = (self.note, 7 * self.big + 4);
        let tall = if page > 0 {
            self.read.1 + self.read.3 - y
        } else {
            tall
        };
        let (size, rows) = text::settle(head, self.big, (wide, 2 * line - 4));
        let below = rows.len() as i32 * (7 * size + 4) + self.big;
        let (small, fact) = text::settle(fact, self.big, (wide, tall - below));
        [((x, y), size, rows), ((x, y + below), small, fact)]
    }

    /// Место снимка или портрета на доске этого дела.
    fn photo(&self, page: usize, i: usize) -> Area {
        let Rect { x, y, w, h } = match page.checked_sub(1) {
            Some(round) => Skyboard::badge(round, i),
            None => Corkboard::photo(i),
        };
        let (left, top) = self.board;
        Area(left + x as i32, top + y as i32, w as i32, h as i32)
    }

    /// Место снимка со сцены.
    fn proof(&self, round: usize) -> Area {
        let Rect { x, y, w, h } = Skyboard::proof(round);
        let (left, top) = self.board;
        Area(left + x as i32, top + y as i32, w as i32, h as i32)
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

    /// Доска открывается на последнем деле.
    pub(in crate::scene) fn open_clues(&mut self) {
        self.end_touch();
        self.open_case(self.world.aerial.case.cases() - 1);
        self.chirp(1.1);
    }

    /// Дело на том снимке или портрете, который повесили последним.
    fn open_case(&mut self, page: usize) {
        let chosen = match page.checked_sub(1) {
            Some(round) => self.world.told_friends(round).len().saturating_sub(1),
            None => {
                let last = self.world.aerial.case.pins().last();
                last.map_or(0, |&land| land.into())
            }
        };
        self.clues = Some(Clues {
            page,
            chosen,
            told: None,
        });
    }

    fn turn_case(&mut self, step: i32) {
        if let Some(clues) = &self.clues {
            let count = self.world.aerial.case.cases() as i32;
            let page = (clues.page as i32 + step).rem_euclid(count);
            self.open_case(page as usize);
            self.chirp(1.2);
        }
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

    /// Зовёт ли эта страница сочинить свою сказку. На странице писем под снимком своя кнопка.
    fn invites(&self, page: usize) -> bool {
        page > 0 && self.world.has_storybook()
    }

    fn clue_spots(&self, clues: &Clues) -> Vec<(Spot, Area)> {
        let (sheet, page) = (self.clue_sheet(), clues.page);
        let photos = (0..SHOTS).map(|i| (Spot::Photo(i), sheet.photo(page, i)));
        let mut spots: Vec<_> = photos.collect();
        if page == 0 && self.can_read(clues.chosen) {
            spots.push((Spot::Read, sheet.read));
        }
        let case = &self.world.aerial.case;
        let closed = page.checked_sub(1).filter(|&round| case.is_closed(round));
        spots.extend(closed.map(|round| (Spot::Replay, sheet.proof(round))));
        if self.invites(page) {
            spots.push((Spot::Own, sheet.own));
        }
        if self.world.aerial.case.cases() > 1 {
            spots.extend([(Spot::Turn(-1), sheet.back), (Spot::Turn(1), sheet.next)]);
        }
        spots.push((Spot::Close, sheet.close));
        spots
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
            Some(Spot::Replay) => self.replay_tale(),
            Some(Spot::Own) => self.open_storybook(),
            Some(Spot::Turn(step)) => self.turn_case(step),
            Some(Spot::Close) => self.clues = None,
            None if is_outside => self.clues = None,
            None => {}
        }
    }

    fn choose_clue(&mut self, land: usize) {
        if let Some(clues) = &mut self.clues {
            (clues.chosen, clues.told) = (land, None);
        }
        self.chirp(1.2);
    }

    /// Сказку показывают тут же, рядом с доской. А не могут — вместо строчки друга написано, почему.
    fn replay_tale(&mut self) {
        self.chirp(1.2);
        let hitch = self.world.replay_hitch();
        let Some(clues) = self.clues.as_mut().filter(|clues| clues.page > 0) else {
            return;
        };
        let round = clues.page as u16 - 1;
        clues.told = hitch;
        if hitch.is_none() {
            self.clues = None;
            self.ask(Command::ReplayTale(round));
        }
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
        let chosen = sheet.photo(clues.page, clues.chosen);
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
        let round = clues.page.checked_sub(1);
        let is_solved = round.map_or(case.is_solved(), |round| case.is_closed(round));
        let (head, ink) = if is_solved {
            (SOLVED, title::GOLD)
        } else {
            (NAME, TITLE)
        };
        let room = sheet.back.0 - x - 16;
        canvas.say(sheet.head, sheet.big, room, head, ink);
        let mut push = |area: Area, words: &str| {
            let words = self.lang.text(words);
            self.draw_push(canvas, (area, sheet.big), words, (CELL, EDGE), true);
        };
        push(sheet.close, if self.phone { "Закрыть" } else { "×" });
        if case.cases() > 1 {
            push(sheet.back, "←");
            push(sheet.next, "→");
            let left = sheet.back.0 + sheet.back.2;
            let between = Area(left, sheet.back.1, sheet.next.0 - left, sheet.back.3);
            let words = format!("{}/{}", clues.page + 1, case.cases());
            canvas.centred(between, sheet.big, &words, TEXT);
        }

        let friends = round.map(|round| self.world.told_friends(round));
        let friends = friends.unwrap_or_default();
        let mut sketch = canvas::Canvas::default();
        let corner = Vec2::new(sheet.board.0.into(), sheet.board.1.into());
        let (chosen, time, calm) = (clues.chosen, self.world.aerial.time, self.less_glitch);
        sketch.aside(corner, |sketch| match round {
            Some(round) => {
                let board = Skyboard {
                    round,
                    friends: &friends,
                    chosen,
                    is_closed: is_solved,
                    time,
                    fur: self.look.fur(),
                    calm,
                };
                board.draw(sketch);
            }
            None => {
                let board = Corkboard {
                    pins: case.pins(),
                    is_solved: case.is_solved(),
                    yarn: self.world.yarn(),
                    chosen,
                    time,
                    calm,
                };
                board.draw(sketch);
            }
        });
        canvas.sketch(&sketch.list);
        if self.window.steered {
            let (at, spots) = (self.cursor(), self.clue_spots(clues));
            if let Some((_, area)) = spots.into_iter().find(|(_, area)| area.holds(at)) {
                canvas.steered(area);
            }
        }
        self.draw_clue_note(canvas, clues);
        match round {
            Some(round) => {
                self.draw_tale(canvas, round);
                if self.invites(clues.page) {
                    let paper = (title::CHOSEN, title::MINT);
                    let words = self.lang.text(INVITE);
                    self.draw_push(canvas, (sheet.own, sheet.big), words, paper, true);
                }
            }
            None => {
                self.draw_read(canvas, chosen);
                self.draw_guesses(canvas, chosen);
            }
        }
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ if round.is_none() => "ЛКМ по снимку - что узнали. E - закрыть",
                _ if is_solved => "ЛКМ по снимку - сказка ещё раз. E - закрыть",
                _ => "ЛКМ по другу - его строчка. E - закрыть",
            });
            let hint = (sheet.note.0, y + tall - 24);
            let (size, rows) = text::settle(&way, 1, (sheet.note.2, 18));
            canvas.rows(hint, size, &rows, DIM);
        }
    }

    /// Чьё это и что оттуда узнали: о выбранном снимке — из письма, о портрете — строчка друга. А нет их ещё — где искать.
    fn clue_note(&self, &Clues { page, chosen, told }: &Clues) -> [String; 2] {
        let Some(round) = page.checked_sub(1) else {
            let is_pinned = self.world.aerial.case.pins().contains(&(chosen as u8));
            let words = match (is_pinned, self.can_read(chosen)) {
                (true, _) => CLUES[chosen].fact,
                (false, true) => WAITS,
                (false, false) => MISSING,
            };
            return [letter_title(chosen as u8), words].map(|words| self.tell(words));
        };
        if let Some(told) = told {
            return [REPLAY, told].map(|words| self.tell(words));
        }
        match self.world.told_friends(round).get(chosen) {
            Some((name, _)) => {
                let name = format!("«{}»", name.title());
                [&name, tale(round).lines[chosen]].map(|words| self.tell(words))
            }
            None => UNTOLD.map(|words| self.tell(words)),
        }
    }

    /// Открытая доска для чтения вслух: дело, снимок и почему не покажут сказку.
    pub(in crate::scene) fn clue_place(&self) -> Option<(usize, usize, Option<&'static str>)> {
        let clues = self.clues.as_ref()?;
        Some((clues.page, clues.chosen, clues.told))
    }

    pub(in crate::scene) fn clue_words(&self) -> Vec<String> {
        let notes = self.clues.iter().map(|clues| self.clue_note(clues));
        notes.flatten().collect()
    }

    fn draw_clue_note(&self, canvas: &mut Canvas, clues: &Clues) {
        let rows = self
            .clue_sheet()
            .lay_note(&self.clue_note(clues), clues.page);
        for ((at, size, rows), ink) in rows.into_iter().zip([title::GOLD, TEXT]) {
            canvas.rows(at, size, &rows, ink);
        }
    }

    /// Письмо, из которого снимок, можно и прочесть.
    fn draw_read(&self, canvas: &mut Canvas, land: usize) {
        if self.can_read(land) {
            let (sheet, paper) = (self.clue_sheet(), (title::CHOSEN, title::MINT));
            let words = self.lang.text(READ);
            self.draw_push(canvas, (sheet.read, sheet.big), words, paper, true);
        }
    }

    /// Дело по сказке: вопрос, сколько друзей уже рассказали и что думает Кир. А дело закрыто — его версия зачёркнута, и
    /// под ней ответ.
    fn draw_tale(&self, canvas: &mut Canvas, round: usize) {
        let (sheet, told) = (self.clue_sheet(), self.world.told_friends(round));
        let (big, line) = (sheet.big, 7 * sheet.big + 4);
        let Area(x, y, wide, _) = sheet.guesses;
        let question = self.tell(tale(round).title);
        let (size, rows) = text::settle(&question, big, (wide, 3 * line - 4));
        canvas.rows((x, y), size, &rows, TITLE);
        let mut row = y + rows.len() as i32 * (7 * size + 4) + 2 * big;
        // Сколько котят уже рассказали — в той же строке справа: под версией место кнопке.
        let count = format!("{}/{ROUND}", told.len());
        let left = x + wide - text::width(&count, big);
        canvas.label(left, row, big, &count, title::GOLD);
        canvas.say((x, row), big, left - x - 4 * big, GUESS, TITLE);
        row += line;
        let StarCase { guess, answer, .. } = star_case(round);
        let is_wrong = self.world.aerial.case.is_closed(round);
        let ink = if is_wrong { CROSSED } else { TEXT };
        let guess = self.lang.text(guess);
        self.draw_guess(canvas, (x, row), guess, (ink, is_wrong));
        if is_wrong {
            let answer = self.lang.text(answer);
            self.draw_guess(canvas, (x, row + line), answer, (title::GOLD, false));
        }
    }

    /// Версия, а под буквами — черта, если она неверна: зачёркнутое тоже хочется прочесть.
    fn draw_guess(
        &self,
        canvas: &mut Canvas,
        (x, y): (i32, i32),
        words: &str,
        (ink, is_wrong): (u32, bool),
    ) {
        let (big, room) = (self.clue_sheet().big, self.clue_sheet().guesses.2);
        let room = room - (x - self.clue_sheet().guesses.0);
        if is_wrong {
            let long = text::width(words, big).min(room);
            canvas.rect(x - 2, y + 3 * big, long + 4, big, RED);
        }
        canvas.say((x, y), big, room, words, ink);
    }

    /// Версии Кира столбиком: все прежние зачёркнуты, а та, что из выбранного письма, — ярче.
    fn draw_guesses(&self, canvas: &mut Canvas, chosen: usize) {
        let (sheet, case) = (self.clue_sheet(), &self.world.aerial.case);
        let Area(x, y, wide, _) = sheet.guesses;
        let big = sheet.big;
        canvas.say((x, y), big, wide, GUESSES, TITLE);
        let last = case.pins().len();
        for (row, guess) in guesses(case.pins()).enumerate() {
            let line = y + 7 * big + 6 + row as i32 * sheet.step;
            let is_chosen = row > 0 && usize::from(case.pins()[row - 1]) == chosen;
            let ink = match () {
                () if row == last && case.is_solved() => title::GOLD,
                () if row == last || is_chosen => TEXT,
                () => CROSSED,
            };
            canvas.label(x, line, big, &format!("{}.", row + 1), ink);
            let at = (x + text::width("1. ", big), line);
            self.draw_guess(canvas, at, self.lang.text(guess), (ink, row < last));
        }
    }
}

const _: () = assert!(BOARD.0 as i32 == 344 && BOARD.1 as i32 == 300);
