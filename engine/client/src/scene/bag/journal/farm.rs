//! Полка «Хозяйство»: доска двора (`JournalPanel._draw_farm` из scripts/ui/journal_panel.gd). Сверху итог
//! смены и места дворов на ярмарке, под ними разделы. К постройке с её строки ведёт карточка «Сейчас», а
//! строка-кнопка учит работника, устраивает праздник или решает дела ярмарки. Что на доске, решает
//! engine/src/world/work/board.rs.
use super::{Journal, Leaf, Line, CELL, DIM, FRAME, GOLD, HEAD, TEXT, TOLD};
use crate::{
    render::{blend, Canvas},
    scene::{bag::Area, Scene},
    text::{self, wrap, PITCH},
    title,
};
use mur_glitch_core::{
    art::SIZE,
    canvas::Rect,
    fair::MAX_POINTS,
    world::{
        work::{Deal, Entry, Mark, Rank, Row, Stamp, Tone, STARS},
        Command, Desk, FairAct,
    },
};
use std::ops::Range;

const WORKS: u32 = 0x5cc870;
const WAITS: u32 = 0x808799;
const SLEEPS: u32 = 0x8fb4f0;
pub(in crate::scene) const ASKS: u32 = 0xffb24a;
const STAR: u32 = 0xffd24a;
const NO_STAR: u32 = 0x474754;
/// Слова о работнике, у которого всё идёт, и число у правого края.
const FINE: u32 = 0xbddbc7;
const COUNT: u32 = 0xc7bd99;
/// Столько мест видно в полоске.
const SEATS: usize = 3;
/// Слова строки начинаются с этой буквы: левее стоят значок состояния и вещь.
pub(super) const INDENT: usize = 6;
/// Что значат значки. На телефоне они ложатся в две строки.
const LEGEND: [(Mark, &str); 4] = [
    (Mark::Works, "работает"),
    (Mark::Waits, "ждёт своего часа"),
    (Mark::Sleeps, "спит"),
    (Mark::Asks, "нужна твоя лапа"),
];

/// Что стоит в строке страницы, кроме слов.
#[derive(Clone, Copy)]
pub(super) enum Part {
    /// Сколько звёзд у прилавка горит.
    Stars(usize),
    /// Значки с этого и столько их.
    Legend(usize, usize),
    /// Места на ярмарке.
    Ranks,
    /// Название раздела — столько первых букв, остальное — сведения.
    Head(usize),
    /// Ряд строки доски: её номер, который он в ней по счёту и с какого знака на нём книга товаров.
    Row {
        number: usize,
        line: usize,
        strip: Option<usize>,
    },
}

/// Строка доски на странице.
struct Shown {
    number: usize,
    area: Area,
}

/// Продолжает ли этот ряд строку доски, которая началась выше.
fn is_inside(lines: &[Line], i: usize) -> bool {
    let part = lines.get(i).and_then(|line| line.part);
    matches!(part, Some(Part::Row { line: 1.., .. }))
}

/// С какого ряда начинается строка, в которую попал этот.
pub(super) fn start(lines: &[Line], mut i: usize) -> usize {
    while is_inside(lines, i) {
        i -= 1;
    }
    i
}

/// Без строк, которые обрезал край, и без названия раздела, под которым ничего нет.
pub(super) fn whole(lines: &[Line], shown: Range<usize>) -> Range<usize> {
    let (mut from, end) = (shown.start, shown.end);
    while from < end && is_inside(lines, from) {
        from += 1;
    }
    let mut to = start(lines, end);
    let is_head = |i: usize| matches!(lines[i].part, Some(Part::Head(_)));
    if to < lines.len() && to > from && is_head(to - 1) {
        to -= 1;
    }
    from..to.max(from)
}

fn tint(mark: Mark) -> u32 {
    match mark {
        Mark::Works => FINE,
        Mark::Waits => DIM,
        Mark::Sleeps => SLEEPS,
        Mark::Asks => ASKS,
        Mark::Tells => TEXT,
    }
}

/// Цвет строки итога.
pub(super) fn ink(tone: Tone) -> u32 {
    match tone {
        Tone::Stars | Tone::Gold => GOLD,
        Tone::Plain => TEXT,
        Tone::Works => WORKS,
        Tone::Asks => ASKS,
        Tone::Dim => DIM,
    }
}

impl Scene {
    /// Строка доски с этим номером, считая через все разделы. Первая — кнопка ярмарки, если она есть.
    pub(super) fn farm_row(&self, number: usize) -> Option<&Row> {
        let board = &self.world.calls.board;
        let rows = board.sections.iter().flat_map(|section| &section.rows);
        board.door.iter().chain(rows).nth(number)
    }

    /// Доска на той строке, куда зовёт карточка: на телефоне она бывает под краем.
    pub(in crate::scene) fn open_desk(&mut self, desk: Desk) {
        self.open_farm();
        if desk == Desk::Fair {
            return self.ask(Command::HearFair { read: true }); // Кнопка ярмарки — над разделами.
        }
        let Some(mut journal) = self.journal.take() else {
            return;
        };
        let (_, lines, room) = self.journal_page(&journal);
        let last = lines.iter().rposition(|line| {
            let Some(Part::Row { number, .. }) = line.part else {
                return false;
            };
            let deal = self.farm_row(number).and_then(|row| row.deal);
            matches!(deal, Some(Deal::Lesson { .. }))
        });
        journal.first = last.map_or(0, |last| (last + 1).saturating_sub(room));
        self.journal = Some(journal);
    }

    /// Доска по строкам страницы.
    pub(super) fn lay_farm(&self, leaf: &mut Leaf) {
        let board = &self.world.calls.board;
        for (tone, words) in &board.summary {
            match tone {
                Tone::Stars => {
                    let stars = "★".repeat(STARS);
                    leaf.lines.push(Line {
                        words: format!("{stars} {}", leaf.shown(words)),
                        ink: ink(Tone::Stars),
                        part: Some(Part::Stars(board.stars)),
                        ..Line::default()
                    });
                }
                // Кто зовёт, видно по самим строкам.
                Tone::Asks if words.starts_with('?') => (),
                &tone => leaf.say(words, ink(tone)),
            }
        }
        if !board.is_empty {
            let across = if self.phone { 2 } else { LEGEND.len() };
            for from in (0..LEGEND.len()).step_by(across) {
                leaf.lines.push(Line {
                    part: Some(Part::Legend(from, across)),
                    ..Line::default()
                });
            }
        }
        let mut number = 0;
        if let Some(door) = &board.door {
            leaf.gap();
            self.lay_row(leaf, number, door);
            number += 1;
        }
        if self.world.has_fair() && self.world.my_yard().is_some() {
            leaf.gap();
            // Полоска вдвое выше строки.
            leaf.lines.push(Line {
                part: Some(Part::Ranks),
                ..Line::default()
            });
            leaf.gap();
        }
        for section in &board.sections {
            leaf.gap();
            let title = leaf.shown(section.title);
            let note = leaf.shown(&section.note);
            leaf.lines.push(Line {
                words: text::cut(&format!("{title}  {note}"), leaf.letters),
                ink: DIM,
                part: Some(Part::Head(title.chars().count())),
                ..Line::default()
            });
            for row in &section.rows {
                self.lay_row(leaf, number, row);
                number += 1;
            }
        }
    }

    /// Имя, под ним — что с ней, а у книги товаров ещё и значки.
    fn lay_row(&self, leaf: &mut Leaf, number: usize, row: &Row) {
        if row.name.is_empty() {
            return leaf.say(&row.text, DIM);
        }
        let letters = leaf.letters - INDENT;
        let words = match self.world.call_way(row).filter(|_| row.shows_way()) {
            Some(way) => format!("{} · {way}", row.text),
            None => row.text.clone(),
        };
        let name = letters.saturating_sub(self.lang.shown(&row.count).chars().count() + 1);
        let mut lines = vec![(text::cut(&leaf.shown(&row.name), name), TEXT, None)];
        let words = wrap(&leaf.shown(&words), letters).into_iter();
        lines.extend(words.map(|words| (words, tint(row.mark), None)));
        for from in (0..row.strip.len()).step_by(self.strip_room(letters)) {
            // Значки выше строки: под ними ещё одна.
            lines.push((String::new(), DIM, Some(from)));
            lines.push((String::new(), DIM, None));
        }
        let lines = lines.into_iter().enumerate();
        leaf.lines
            .extend(lines.map(|(line, (words, ink, strip))| Line {
                words,
                ink,
                part: Some(Part::Row {
                    number,
                    line,
                    strip,
                }),
                ..Line::default()
            }));
    }

    /// Сколько значков книги товаров встаёт в ряд такой длины.
    fn strip_room(&self, letters: usize) -> usize {
        letters * text::width(" ", 1) as usize / (SIZE as usize + 4)
    }

    /// Строки доски, которые сейчас видно.
    fn farm_shown(&self, journal: &Journal) -> Vec<Shown> {
        let plan = self.shelves();
        let (Area(x, y, wide, _), lines, room) = self.journal_page(journal);
        let (first, visible) = journal.visible(&lines, room);
        let mut shown: Vec<Shown> = Vec::new();
        for i in visible {
            let row = (i - first) as i32;
            let Some(Part::Row { number, .. }) = lines[i].part else {
                continue;
            };
            match shown.last_mut().filter(|last| last.number == number) {
                Some(last) => last.area.3 += plan.line(),
                None => shown.push(Shown {
                    number,
                    area: Area(x - 4, y + row * plan.line() - 2, wide + 8, plan.line()),
                }),
            }
        }
        shown
    }

    /// Строки, на которые можно нажать: у остальных нет ни места, ни дела.
    pub(super) fn farm_spots(&self, journal: &Journal) -> Vec<(usize, Area)> {
        let shown = self.farm_shown(journal).into_iter();
        let works = shown.filter(|shown| {
            let row = self.farm_row(shown.number);
            row.is_some_and(|row| row.deal.is_some() || row.cell.is_some())
        });
        works.map(|shown| (shown.number, shown.area)).collect()
    }

    /// Нажали на строку: кнопка сделает своё дело, а к постройке поведёт карточка «Сейчас». `deal` —
    /// что строка продавала, когда палец на неё лёг.
    pub(super) fn push_farm(&mut self, number: usize, deal: Option<Deal>) {
        let row = self.farm_row(number).filter(|row| row.deal == deal);
        let Some(row) = row.cloned() else {
            return;
        };
        let Some(deal) = deal else {
            if self.world.show_way(&row) {
                self.close_window();
                self.now.look_again();
            }
            return;
        };
        self.ask(Command::Trade(deal));
    }

    /// Доска ответила, вышла ли покупка. `None` — такой строки уже нет.
    pub(in crate::scene) fn tell_trade(
        &mut self,
        deal: Deal,
        answer: Option<Result<String, String>>,
    ) {
        self.cues.append(&mut self.world.ear.cues);
        self.world.refresh_board();
        let Some(answer) = answer else {
            return;
        };
        let is_done = answer.is_ok();
        self.touched |= is_done;
        let (Ok(words) | Err(words)) = answer;
        if !words.is_empty() {
            self.say(&words);
        }
        if is_done && deal == Deal::Feast {
            return self.close_window(); // Салют — над двором.
        }
        let Some(journal) = &mut self.journal else {
            return;
        };
        if is_done && deal == Deal::Fair(FairAct::Join) {
            journal.first = 0; // Раздел ярмарки — наверху.
        }
        // Дела ярмарки видно по самой доске, и слов об успехе у них нет.
        journal.told = (!words.is_empty()).then_some((words, TOLD));
    }

    /// Счёт в шапке и его цвет.
    pub(super) fn count_calls(&self) -> (String, u32) {
        let board = &self.world.calls.board;
        match board.calls().count() {
            _ if board.is_empty => (String::new(), DIM),
            0 => (self.lang.shown("Заторов нет").into(), DIM),
            calls => {
                let words = format!("Нужна лапа: {calls}");
                (self.lang.shown(&words).into_owned(), ASKS)
            }
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    /// Подложки строк, их значки и числа.
    pub(super) fn draw_farm(&self, canvas: &mut Canvas, journal: &Journal) {
        let (plan, mouse) = (self.shelves(), self.cursor());
        let big = plan.big;
        for Shown { number, area } in self.farm_shown(journal) {
            let Some(row) = self.farm_row(number) else {
                continue;
            };
            let Area(x, y, wide, tall) = area;
            let is_live = row.deal.is_some() || row.cell.is_some();
            let is_hot = is_live && self.is_hot() && area.holds(mouse);
            if row.deal.is_some() {
                title::control(canvas, (x, y, wide, tall), is_hot);
            } else {
                let (ink, alpha) = match row.mark {
                    Mark::Asks => (ASKS, if is_hot { 36 } else { 18 }),
                    _ => (TEXT, if is_hot { 16 } else { 0 }),
                };
                let [_, r, g, b] = ink.to_be_bytes();
                canvas.fill(area.rect(), [r, g, b, alpha], (0, 0));
            }
            let count = self.lang.shown(&row.count);
            let right = x + wide - 4 - text::width(&count, big) + big;
            canvas.label(right, y + 2, big, &count, COUNT);
            let middle = y + plan.line();
            draw_mark(canvas, row.mark, (x + 4, middle), big);
            if let Some(item) = row.icon {
                let icon = SIZE * big;
                let at = (x + 4 + 12 * big, middle - icon / 2);
                self.draw_icon(canvas, item, at, icon);
            }
        }
    }

    /// Ответ на покупку, поверх нижних строк.
    pub(super) fn draw_told(&self, canvas: &mut Canvas, journal: &Journal) {
        let Some((words, _)) = &journal.told else {
            return;
        };
        let plan = self.shelves();
        let Area(x, y, wide, tall) = plan.page(false);
        let lines = wrap(&self.tell(words), text::fit(wide / plan.big));
        let high = lines.len() as i32 * plan.line() + 4;
        let top = y + tall - plan.turn.1 - 4 - high;
        title::panel(canvas, (x - 4, top, wide + 8, high), GOLD, title::INK);
        for (row, line) in (0..).zip(&lines) {
            canvas.label(x, top + 4 + row * plan.line(), plan.big, line, GOLD);
        }
    }

    /// Строка страницы, в которой не только слова.
    pub(super) fn draw_part(
        &self,
        canvas: &mut Canvas,
        Area(x, y, wide, tall): Area,
        line: &Line,
        part: Part,
    ) {
        let big = self.shelves().big;
        let letter = text::width(" ", big);
        // Первые буквы одного цвета, остальные — другого.
        let two = |canvas: &mut Canvas, count: usize, ink: u32| {
            let head: String = line.words.chars().take(count).collect();
            let rest: String = line.words.chars().skip(count).collect();
            canvas.label(x, y, big, &head, ink);
            canvas.label(x + count as i32 * letter, y, big, &rest, line.ink);
        };
        match part {
            Part::Stars(count) => {
                two(canvas, STARS, NO_STAR);
                canvas.label(x, y, big, &"★".repeat(count), STAR);
            }
            Part::Head(count) => {
                two(canvas, count, HEAD);
                canvas.rect(x, y + tall - 3, wide, 1, blend(CELL, FRAME, 150));
            }
            Part::Ranks => self.draw_ranks(canvas, Area(x, y, wide, tall)),
            Part::Legend(from, count) => {
                let mut left = x;
                let words = |words: &'static str| self.lang.text(words);
                let legend = || LEGEND[from..].iter().take(count);
                let whole: i32 = legend()
                    .map(|&(_, name)| text::width(words(name), 1) + 4 * PITCH)
                    .sum();
                // Перевод длиннее русских слов: не влез в строку — пишем мельче.
                let big = if whole * big <= wide + 2 * letter {
                    big
                } else {
                    1
                };
                let letter = text::width(" ", big);
                for &(mark, name) in legend() {
                    draw_mark(canvas, mark, (left, y + 7 * big / 2), big);
                    canvas.label(left + 2 * letter, y, big, words(name), DIM);
                    left += text::width(words(name), big) + 4 * letter;
                }
            }
            Part::Row { number, strip, .. } => {
                let left = x + INDENT as i32 * letter;
                canvas.label(left, y, big, &line.words, line.ink);
                let row = strip.zip(self.farm_row(number));
                if let Some((from, row)) = row {
                    let room = self.strip_room((wide / letter) as usize - INDENT);
                    let step = (SIZE + 4) * big;
                    let shown = row.strip.iter().skip(from).take(room);
                    for (i, &(entry, stamp)) in (0..).zip(shown) {
                        self.draw_entry(canvas, (left + i * step, y), entry, stamp);
                    }
                }
            }
        }
    }

    /// Места на ярмарке, первые три слева направо. Свой двор ниже — он занимает последнее из них
    /// (`rivalry_cards` и `_draw_rivalry_strip`).
    fn draw_ranks(&self, canvas: &mut Canvas, Area(x, y, wide, tall): Area) {
        const GAP: i32 = 6;
        let mut ranks = self.world.fair_ranks();
        let own = ranks.iter().position(|rank| rank.is_own);
        if let Some(own) = own.filter(|&own| own >= SEATS) {
            ranks.swap(SEATS - 1, own);
        }
        ranks.truncate(SEATS);
        let across = (wide + GAP) / SEATS as i32 - GAP;
        for (i, rank) in (0..).zip(&ranks) {
            let area = Area(x + i * (across + GAP), y - 2, across, 2 * tall);
            self.draw_rank(canvas, area, rank);
        }
    }

    /// Место, имя и счёт двора, под ними полоска: какая это доля самого большого счёта.
    fn draw_rank(&self, canvas: &mut Canvas, Area(x, y, wide, tall): Area, rank: &Rank) {
        let big = self.shelves().big;
        let ink = if rank.is_own { GOLD } else { title::LIGHT };
        let edge = if rank.is_own { GOLD } else { title::BORDER };
        title::panel(canvas, (x, y, wide, tall), edge, title::INK);
        let letter = text::width(" ", big);
        let badge = letter + 4 * big;
        let place = match rank.place {
            0 => "–".to_owned(),
            place => place.to_string(),
        };
        let side = Area(x + 4, y + 3, badge, tall - 6);
        canvas.rect(side.0, side.1, side.2, side.3, ink);
        canvas.centred(side, big, &place, CELL);
        let (left, right) = (x + 4 + badge + 2 * big, x + wide - 4);
        let score = if rank.history.is_empty() {
            "–".to_owned()
        } else {
            rank.score.to_string()
        };
        let room = text::width(&score, big);
        canvas.label(right - room, y + 3, big, &score, ink);
        let letters = (right - room - left) / letter - 1;
        let name = self.lang.shown(&rank.name);
        let name = text::cut(&name, letters.max(1) as usize);
        canvas.label(left, y + 3, big, &name, ink);
        let bar = y + 3 + 9 * big;
        canvas.rect(left, bar, right - left, 2 * big, title::BORDER);
        let share = rank.score.clamp(0, MAX_POINTS) * (right - left) / MAX_POINTS;
        canvas.rect(left, bar, share, 2 * big, ink);
    }

    /// Знак в книге товаров: что уже брали — во весь цвет, чего ещё нет — бледный, а что откроется со
    /// звездой — тёмный и со звёздочкой.
    fn draw_entry(&self, canvas: &mut Canvas, (x, y): (i32, i32), entry: Entry, stamp: Stamp) {
        let big = self.shelves().big;
        let side = SIZE * big;
        let (alpha, paper) = match stamp {
            Stamp::Done => (255, 20),
            Stamp::Open => (102, 10),
            Stamp::Locked => (56, 10),
        };
        let area = Area(x, y, side, side).rect();
        canvas.fill(area, [255, 255, 255, paper], (0, 0));
        match entry {
            Entry::Ware(item) => {
                let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
                let icon = self.gallery.album.icon(item);
                canvas.picture(icon, area, whole, [255, 255, 255, alpha], (0, 0));
            }
            Entry::Land(land) => {
                canvas.emblem(x + big, y + big, 2 * big, land);
                if stamp != Stamp::Done {
                    canvas.fill(area, [0x0f, 0x12, 0x1a, 158], (0, 0));
                }
            }
        }
        match stamp {
            Stamp::Done => canvas.rect(
                x + side - 3 * big,
                y + side - 3 * big,
                4 * big,
                4 * big,
                WORKS,
            ),
            Stamp::Open => (),
            Stamp::Locked => canvas.label(x + side - 5 * big, y - big, big, "★", STAR),
        }
    }
}

/// Значок состояния. `(x, y)` — его левый край и середина по высоте.
fn draw_mark(canvas: &mut Canvas, mark: Mark, (x, y): (i32, i32), big: i32) {
    match mark {
        Mark::Works => {
            canvas.rect(x + big, y - 3 * big, 7 * big, 7 * big, WORKS);
            canvas.rect(x + big, y - 3 * big, 7 * big, 2 * big, 0xbfffcc);
        }
        Mark::Waits => {
            canvas.rect(x + big, y - 3 * big, 7 * big, 7 * big, WAITS);
            canvas.rect(x + 2 * big, y - 2 * big, 5 * big, 5 * big, CELL);
        }
        Mark::Sleeps => canvas.label(x + 2 * big, y - 3 * big, big, "z", SLEEPS),
        Mark::Asks => {
            canvas.rect(x, y - 5 * big, 9 * big, 11 * big, ASKS);
            canvas.label(x + 2 * big, y - 3 * big, big, "?", 0x33200a);
        }
        Mark::Tells => (),
    }
}
