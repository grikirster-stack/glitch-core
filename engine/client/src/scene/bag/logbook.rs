//! Путевой журнал рейса (страница «@journal» из scripts/campaign/flight_desk.gd): что делать сейчас, что ещё в
//! этом этапе, чем кончились прежние главы и дела. В главе он вместо обычного журнала.
use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press, Area, Scene,
};
use crate::{render::Canvas, screen::STAGE, text, title};
use mur_glitch_core::world::Logbook as Pages;

struct Sheet {
    big: i32,
    frame: Area,
    close: Area,
    head: (i32, i32),
    /// Строки журнала.
    list: Area,
}

static THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (10, 14),
    list: Area(10, 46, 620, 308),
};

static DESK: Sheet = Sheet {
    big: 1,
    frame: Area(80, 12, 480, 336),
    close: Area(537, 19, 15, 15),
    head: (92, 24),
    list: Area(92, 48, 456, 278),
};

impl Sheet {
    fn line(&self) -> i32 {
        7 * self.big + 4
    }

    fn rows(&self) -> usize {
        (self.list.3 / self.line()) as usize
    }
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Logbook {
    pages: Pages,
    lines: Vec<(String, u32)>,
    /// Первая видимая строка.
    first: usize,
    /// Палец на листе: где его прижали и на сколько строк он уже пролистал.
    drag: Option<(i32, i32)>,
}

impl Scene {
    fn paper_sheet(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Открытый журнал для чтения вслух, по абзацам.
    pub(in crate::scene) fn logbook_words(&self) -> Vec<String> {
        let pages = self.logbook.iter().map(|open| &open.pages);
        let parts = pages.flat_map(|pages| [&pages.now].into_iter().chain(&pages.lines));
        parts.map(|part| self.tell(part)).collect()
    }

    /// Абзацы журнала строками под это окно, между ними по пустой.
    fn log_lines(&self, pages: &Pages) -> Vec<(String, u32)> {
        let sheet = self.paper_sheet();
        let letters = text::fit(sheet.list.2 / sheet.big);
        // Счёт у задачи («Раскопай сугроб  0/9») — цифры, переводят только слова перед ним.
        let retold = |row: &str| match row.rsplit_once("  ") {
            Some((words, count)) => format!("{}  {count}", self.tell(words)),
            None => self.tell(row),
        };
        let parts = [(&pages.now, title::GOLD)].into_iter();
        let parts = parts.chain(pages.lines.iter().map(|line| (line, TEXT)));
        let mut lines = Vec::new();
        for (part, ink) in parts.filter(|(part, _)| !part.is_empty()) {
            if !lines.is_empty() {
                lines.push((String::new(), ink));
            }
            for row in part.split('\n') {
                let rows = text::wrap(&retold(row), letters).into_iter();
                lines.extend(rows.map(|row| (row, ink)));
            }
        }
        lines
    }

    pub(in crate::scene) fn open_logbook(&mut self) {
        let Some(pages) = self.world.logbook() else {
            return;
        };
        self.resume();
        self.end_touch();
        let lines = self.log_lines(&pages);
        self.logbook = Some(Logbook {
            pages,
            lines,
            first: 0,
            drag: None,
        });
        self.chirp(1.1);
    }

    /// Пока журнал читают, друг мог что-то сделать.
    pub(in crate::scene) fn step_logbook(&mut self) {
        let Some(open) = &self.logbook else {
            return;
        };
        let pages = self.world.logbook();
        let fresh = pages.filter(|pages| *pages != open.pages);
        let fresh = fresh.map(|pages| (self.log_lines(&pages), pages));
        if let (Some(open), Some((lines, pages))) = (&mut self.logbook, fresh) {
            (open.lines, open.pages) = (lines, pages);
        }
        self.scroll_logbook(0);
    }

    pub(super) fn scroll_logbook(&mut self, rows: i32) {
        let shown = self.paper_sheet().rows();
        if let Some(open) = &mut self.logbook {
            let last = open.lines.len().saturating_sub(shown);
            open.first = open.first.saturating_add_signed(rows as isize).min(last);
        }
    }

    pub(super) fn logbook_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), [("закрыть", self.paper_sheet().close)])
    }

    pub(super) fn press_logbook(&mut self) {
        let at = self.cursor();
        let sheet = self.paper_sheet();
        let is_outside = !self.phone && !sheet.frame.holds(at);
        if sheet.close.holds(at) || is_outside {
            self.logbook = None;
        } else if let Some(open) = &mut self.logbook {
            open.drag = Some((at.1, 0));
        }
    }

    pub(super) fn slide_logbook(&mut self) {
        let (at, line) = (self.cursor(), self.paper_sheet().line());
        let Some((start, turned)) = self.logbook.as_mut().and_then(|open| open.drag.as_mut())
        else {
            return;
        };
        let rows = (*start - at.1) / line;
        let more = rows - std::mem::replace(turned, rows);
        self.scroll_logbook(more);
    }

    pub(super) fn release_logbook(&mut self) {
        if let Some(open) = &mut self.logbook {
            open.drag = None;
        }
    }

    pub(super) fn draw_logbook(&self, canvas: &mut Canvas, open: &Logbook) {
        let sheet = self.paper_sheet();
        let (big, line, shown) = (sheet.big, sheet.line(), sheet.rows());
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let title = self.translated(&open.pages.title);
        let title = title.as_deref().unwrap_or(&open.pages.title);
        canvas.label(sheet.head.0, sheet.head.1, 2, title, TITLE);
        let close = self.lang.text(if self.phone { "Закрыть" } else { "×" });
        self.draw_push(canvas, (sheet.close, big), close, (CELL, EDGE), true);
        let Area(left, top, across, high) = sheet.list;
        let rows = open.lines.iter().skip(open.first).take(shown);
        for (row, (words, ink)) in (0..).zip(rows) {
            canvas.label(left, top + row * line, big, words, *ink);
        }
        let all = open.lines.len();
        if all > shown {
            // Полоска справа: сколько журнала видно и где.
            let part = |n: usize| high * n as i32 / all as i32;
            let bar = left + across + 3;
            canvas.rect(bar, top, 3, high, CELL);
            canvas.rect(bar, top + part(open.first), 3, part(shown).max(8), EDGE);
        }
        if !self.phone {
            let way = "Колесо или стрелки - листать. E или Esc - закрыть";
            let way = match self.translated(way) {
                Some(shown) => self.labels().line_in(self.lang, way, &shown),
                None => self.labels().line(way),
            };
            canvas.label(x + 12, y + tall - 13, 1, &way, DIM);
        }
    }
}
