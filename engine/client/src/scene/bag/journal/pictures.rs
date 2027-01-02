//! Картинки на страницах журнала (docs/adr/0039-answer-me.md). У письма их три в ряд, по одной на кусочек (шестьдесят пятый
//! проход). Кусочка ещё нет — на его месте пустая рамка. Коснулся — они на весь экран, а закрыл их — снова это письмо. У главы
//! дневника картинка одна, и она сразу крупная (шестьдесят седьмой проход).
#[cfg(test)]
mod tests;

use super::{Area, Journal, Leaf, Line, Scene, Shelf, CREW, TALE};
use crate::{
    render::Canvas,
    scene::letters::{LARGE, PICTURE},
    text,
};
use mur_glitch_core::{campaign::comic::FRAMES, lore::Page};

/// Просвет между картинками письма, и сколько места займут все три.
const APART: i32 = 6;
const STRIP: i32 = FRAMES as i32 * (PICTURE.0 + APART) - APART;
/// От картинок до строки под ними.
const UNDER: i32 = 7;
/// Место кусочка, которого ещё нет, и знак на нём.
pub(in crate::scene) const EMPTY: u32 = 0xe2d2a8;
pub(in crate::scene) const MARK: u32 = 0xb59f78;

/// Какие кусочки письма уже нашли.
pub(in crate::scene) type Pieces = [bool; FRAMES];

/// Что нарисовано на странице.
#[derive(Clone, Copy)]
pub(super) enum Drawn {
    /// Письмо этого края.
    Letter(u8),
    Chapter(u8),
}

impl Drawn {
    /// Размер каждой картинки вместе с рамкой.
    fn size(self) -> (i32, i32) {
        match self {
            Self::Letter(_) => PICTURE,
            Self::Chapter(_) => LARGE,
        }
    }

    /// Ширина всех вместе.
    fn wide(self) -> i32 {
        match self {
            Self::Letter(_) => STRIP,
            Self::Chapter(_) => LARGE.0,
        }
    }
}

/// Картинки, разложенные по странице.
struct Spread {
    drawn: Drawn,
    /// Левый верхний угол первой.
    corner: (i32, i32),
    /// С какого и до какого ряда точек кадра видно страницу: картинки листают вместе со словами.
    rows: (i32, i32),
}

impl Journal {
    /// Что нарисовано на странице, которую открыли.
    fn drawn(&self) -> Option<Drawn> {
        let row = self.row?;
        match self.shelf {
            Shelf::Letters if row < CREW => Some(Drawn::Letter(row as u8)),
            Shelf::Diary if row < TALE => Some(Drawn::Chapter(row as u8)),
            _ => None,
        }
    }
}

impl Scene {
    pub(in crate::scene) fn letter_pieces(&self, land: u8) -> Pieces {
        let diary = &self.world.diary;
        [0, 1, 2].map(|part| diary.has(Page::Letter { land, part }))
    }

    /// Место под картинки — пустые строки до самых слов. Письмо лежит на бумаге, и они тоже.
    pub(super) fn lay_pictures(&self, leaf: &mut Leaf, drawn: Drawn) {
        let rows = (drawn.size().1 + UNDER) / self.shelves().line() + 1;
        leaf.lines.extend((0..rows).map(|row| Line {
            is_sheet: matches!(drawn, Drawn::Letter(_)),
            is_drawn: row == 0,
            ..Line::default()
        }));
    }

    fn picture_place(&self, journal: &Journal) -> Option<Spread> {
        let drawn = journal.drawn()?;
        let (Area(x, y, wide, _), lines, shown) = self.journal_page(journal);
        let row = lines.iter().position(|line| line.is_drawn)?;
        let (first, _) = journal.visible(&lines, shown);
        let line = self.shelves().line();
        let corner = (
            x + (wide - drawn.wide()) / 2,
            y + (row as i32 - first as i32) * line,
        );
        let rows = (y - 2, y + shown as i32 * line - 4);
        Some(Spread {
            drawn,
            corner,
            rows,
        })
    }

    /// Где на странице видно картинки письма: нажал — они на весь экран. Глава крупная и так.
    pub(super) fn picture_area(&self, journal: &Journal) -> Option<Area> {
        let Spread {
            drawn,
            corner: (x, top),
            rows: (from, to),
        } = self.picture_place(journal)?;
        let (top, low) = (top.max(from), (top + PICTURE.1).min(to));
        // Осталась полоска — по ней уже не попасть.
        let is_seen = matches!(drawn, Drawn::Letter(_)) && low - top >= PICTURE.1 / 2;
        is_seen.then_some(Area(x, top, STRIP, low - top))
    }

    pub(super) fn draw_pictures(&self, canvas: &mut Canvas, journal: &Journal) {
        let Some(Spread {
            drawn,
            corner: (x, top),
            rows: (from, to),
        }) = self.picture_place(journal)
        else {
            return;
        };
        let rows = (from - top, to - top);
        let land = match drawn {
            Drawn::Letter(land) => land,
            Drawn::Chapter(chapter) => {
                let page = Page::Chapter(chapter);
                return self.draw_page(canvas, ((x, top), LARGE), page, rows, journal.age);
            }
        };
        for (part, is_found) in (0..).zip(self.letter_pieces(land)) {
            let left = x + i32::from(part) * (PICTURE.0 + APART);
            if is_found {
                // Открывают их по одной, как на листках.
                let age = (journal.age - 0.3 * f64::from(part)).max(0.);
                let page = Page::Letter { land, part };
                self.draw_page(canvas, ((left, top), PICTURE), page, rows, age);
            } else {
                draw_lost(canvas, (left, top), rows);
            }
        }
    }

    /// Коснулись картинок: письмо на весь экран. Закроют — журнал снова на нём.
    pub(super) fn open_pictures(&mut self, journal: &Journal) {
        if let Some(Drawn::Letter(land)) = journal.drawn() {
            self.chirp(1.2);
            self.show_letter(land);
        }
    }
}

/// Пустая рамка вместо кусочка, которого ещё нет. `rows` — какие её ряды видно.
fn draw_lost(canvas: &mut Canvas, (left, top): (i32, i32), rows: (i32, i32)) {
    let (from, to) = (rows.0.max(0), rows.1.min(PICTURE.1));
    if from >= to {
        return;
    }
    canvas.rect(left, top + from, PICTURE.0, to - from, MARK);
    let (from, to) = (from.max(1), to.min(PICTURE.1 - 1));
    canvas.rect(
        left + 1,
        top + from,
        PICTURE.0 - 2,
        (to - from).max(0),
        EMPTY,
    );
    // Знак показываем только целиком.
    let high = (PICTURE.1 - 14) / 2;
    if high >= from && high + 14 <= to {
        let wide = text::width("?", 2) - 2;
        canvas.label(left + (PICTURE.0 - wide) / 2, top + high, 2, "?", MARK);
    }
}
