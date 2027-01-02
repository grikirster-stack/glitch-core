//! Письмо картинками на своей странице (docs/adr/0039-answer-me.md, шестьдесят пятый проход): три в ряд, по одной на кусочек.
//! Кусочка ещё нет — на его месте пустая рамка. Коснулся картинок — они на весь экран, а закрыл их — снова это письмо.
#[cfg(test)]
mod tests;

use super::{Area, Journal, Plan, Scene, Shelf, CREW};
use crate::{render::Canvas, text};
use mur_glitch_core::{
    campaign::comic::{FRAMES, SMALL},
    lore::Page,
};

/// Картинка вместе с рамкой и просвет между соседними.
const PIECE: (i32, i32) = (SMALL.0 + 2, SMALL.1 + 2);
const APART: i32 = 6;
const STRIP: i32 = FRAMES as i32 * (PIECE.0 + APART) - APART;
/// От картинок до строки под ними.
const UNDER: i32 = 7;
/// Место кусочка, которого ещё нет, и знак на нём.
pub(in crate::scene) const EMPTY: u32 = 0xe2d2a8;
pub(in crate::scene) const MARK: u32 = 0xb59f78;

/// Какие кусочки письма уже нашли.
pub(in crate::scene) type Pieces = [bool; FRAMES];

impl Plan {
    /// Сколько строк страницы занимают картинки.
    pub(super) fn picture_rows(&self) -> usize {
        ((PIECE.1 + UNDER) / self.line()) as usize + 1
    }
}

impl Scene {
    pub(in crate::scene) fn letter_pieces(&self, land: u8) -> Pieces {
        let diary = &self.world.diary;
        [0, 1, 2].map(|part| diary.has(Page::Letter { land, part }))
    }

    /// Чьё письмо сейчас на странице.
    fn open_land(journal: &Journal) -> Option<u8> {
        let row = journal.row.filter(|&row| row < CREW)?;
        (journal.shelf == Shelf::Letters).then_some(row as u8)
    }

    /// Левый верхний угол первой картинки и какие ряды точек кадра отданы странице: картинки листают вместе со словами.
    fn picture_place(&self, journal: &Journal) -> Option<((i32, i32), (i32, i32))> {
        let (Area(x, y, wide, _), lines, shown) = self.journal_page(journal);
        let x = x + (wide - STRIP) / 2;
        let row = lines.iter().position(|line| line.is_drawn)?;
        let (first, _) = journal.visible(&lines, shown);
        let line = self.shelves().line();
        let top = y + (row as i32 - first as i32) * line;
        Some(((x, top), (y - 2, y + shown as i32 * line - 4)))
    }

    /// Где на странице видно картинки: нажал — они на весь экран.
    pub(super) fn picture_area(&self, journal: &Journal) -> Option<Area> {
        let ((x, top), (from, to)) = self.picture_place(journal)?;
        let (top, low) = (top.max(from), (top + PIECE.1).min(to));
        // Осталась полоска — по ней уже не попасть.
        (low - top >= PIECE.1 / 2).then_some(Area(x, top, STRIP, low - top))
    }

    pub(super) fn draw_pictures(&self, canvas: &mut Canvas, journal: &Journal) {
        let Some(land) = Self::open_land(journal) else {
            return;
        };
        let Some(((x, top), (from, to))) = self.picture_place(journal) else {
            return;
        };
        let rows = (from - top, to - top);
        for (part, is_found) in (0..).zip(self.letter_pieces(land)) {
            let left = x + i32::from(part) * (PIECE.0 + APART);
            if is_found {
                // Открывают их по одной, как на листках.
                let age = journal.age - 0.3 * f64::from(part);
                self.draw_piece(canvas, (left, top), (land, part), rows, age.max(0.));
                continue;
            }
            let (from, to) = (rows.0.max(0), rows.1.min(PIECE.1));
            if from >= to {
                continue;
            }
            canvas.rect(left, top + from, PIECE.0, to - from, MARK);
            let (from, to) = (from.max(1), to.min(PIECE.1 - 1));
            canvas.rect(left + 1, top + from, SMALL.0, (to - from).max(0), EMPTY);
            let mark = (top + (PIECE.1 - 14) / 2, 14);
            if mark.0 >= top + from && mark.0 + mark.1 <= top + to {
                let wide = text::width("?", 2) - 2;
                canvas.label(left + (PIECE.0 - wide) / 2, mark.0, 2, "?", MARK);
            }
        }
    }

    /// Коснулись картинок: письмо на весь экран. Закроют — журнал снова на нём.
    pub(super) fn open_pictures(&mut self, journal: &Journal) {
        if let Some(land) = Self::open_land(journal) {
            self.chirp(1.2);
            self.show_letter(land);
        }
    }
}
