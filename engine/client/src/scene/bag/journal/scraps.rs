//! Полка «Записки» (docs/adr/0039-answer-me.md, семьдесят второй проход): у каждой записки слева листочек с её рисунком. Такой же
//! листочек показывает, где искать первые письма и первые записки.
#[cfg(test)]
mod tests;

use super::{Area, Journal, Leaf, Line, Scene, DIM, HEAD, SHEET, TEXT, WHOLE};
use crate::{render::Canvas, text::wrap};
use mur_glitch_core::{
    campaign::comic::{Scrap, SCRAP},
    lore::note_words,
};
use std::collections::BTreeSet;

/// Поле листочка вокруг рисунка и он весь.
const EDGE: u32 = 0x4a3524;
const PAD: i32 = 4;
const CARD: (i32, i32) = (SCRAP.0 + 2 * PAD, SCRAP.1 + 2 * PAD);
/// От листочка до слов рядом и до следующего листочка.
const ASIDE: i32 = 10;
const UNDER: i32 = 6;

/// Листочек в строке страницы: что на нём и на сколько точек он ниже неё, чтобы слова были у его середины.
#[derive(Clone, Copy)]
pub(super) struct Pinned {
    scrap: Scrap,
    down: i32,
}

impl Scene {
    /// Записки, как они лежат в файле: новые первыми. Слова бывают и одинаковые, и такая на полке одна.
    pub(super) fn own_notes(&self) -> Vec<&str> {
        let mut seen = BTreeSet::new();
        let notes = self.world.diary.saved_notes().rev();
        notes
            .filter(|saved| seen.insert(note_words(saved)))
            .collect()
    }

    /// Записка: листочек и слова рядом с ним. Вслух её читают без листочка.
    pub(super) fn lay_scrap(&self, leaf: &mut Leaf, words: &str, scrap: Scrap) {
        if leaf.letters == WHOLE {
            leaf.say(words, TEXT);
            return;
        }
        let plan = self.shelves();
        let (line, big) = (plan.line(), plan.big);
        let inset = CARD.0 + ASIDE;
        let letters = leaf.letters - (inset as usize).div_ceil(6 * big as usize);
        let rows = match words {
            "" => Vec::new(),
            words => wrap(&leaf.shown(words), letters),
        };
        // Последняя строка места — просвет до следующего листочка.
        let count = rows.len() as i32;
        let least = (CARD.1 + UNDER + line - 1) / line;
        let before = (least - count).max(0) / 2;
        let block = least.max(count + 1);
        let middle = before * line + (count * line - 4) / 2;
        let down = (middle - CARD.1 / 2).clamp(0, block * line - CARD.1 - UNDER);
        let first = leaf.lines.len();
        leaf.lines.extend((0..before).map(|_| Line::default()));
        leaf.lines.extend(rows.into_iter().map(|words| Line {
            words,
            ink: TEXT,
            inset,
            ..Line::default()
        }));
        let end = first + block as usize;
        leaf.lines.resize_with(end, Line::default);
        leaf.lines[first].pinned = Some(Pinned { scrap, down });
    }

    /// Читать пока нечего, а листочек показывает, где это искать.
    pub(super) fn lay_blank(&self, leaf: &mut Leaf, title: &str, words: &str, scrap: Scrap) {
        leaf.say(title, HEAD);
        leaf.gap();
        if leaf.letters != WHOLE {
            self.lay_scrap(leaf, "", scrap);
        }
        leaf.say(words, DIM);
    }

    /// Листочки страницы и место каждого. Его могло обрезать краем: ряды, которые видно, — вторым числом.
    fn scraps_shown(&self, journal: &Journal) -> Vec<(Scrap, Area, (i32, i32))> {
        let (Area(x, y, ..), lines, shown) = self.journal_page(journal);
        let (first, _) = journal.visible(&lines, shown);
        let line = self.shelves().line();
        let (from, to) = (y - 2, y + shown as i32 * line - 2);
        let pinned = (0..).zip(&lines).filter_map(|(row, line)| {
            let Pinned { scrap, down } = line.pinned?;
            Some((row, scrap, down))
        });
        let places = pinned.map(|(row, scrap, down)| {
            let top = y + (row - first as i32) * line + down - 2;
            let rows = ((from - top).max(0), (to - top).min(CARD.1));
            (scrap, Area(x - 2, top, CARD.0, CARD.1), rows)
        });
        places.filter(|(.., (from, to))| from < to).collect()
    }

    pub(super) fn draw_scraps(&self, canvas: &mut Canvas, journal: &Journal) {
        for (i, (scrap, area, (from, to))) in self.scraps_shown(journal).into_iter().enumerate() {
            let Area(x, y, wide, tall) = area;
            canvas.rect(x, y + from, wide, to - from, EDGE);
            let inside = (from.max(1), to.min(tall - 1));
            let high = (inside.1 - inside.0).max(0);
            canvas.rect(x + 1, y + inside.0, wide - 2, high, SHEET);
            // Двигаются они не хором.
            let age = journal.age + 0.7 * i as f64;
            let corner = (x + PAD, y + PAD);
            self.draw_scrap(canvas, corner, scrap, (from - PAD, to - PAD), age);
        }
    }
}
