//! Табло в мире с друзьями (`LightScreen.tame_words`): грубое слово на нём становится «МЯУ!», как в чате. Одному
//! игроку свой текст не меняем.

use super::{Display, ScreenWall};
use crate::{chat::clean, world::GameWorld, worldgen::Cell};
use alloc::{string::String, vec::Vec};

/// Русские и латинские буквы с одним рисунком: табло читаем обоими способами.
const TWINS: [(char, char); 11] = [
    ('А', 'A'),
    ('В', 'B'),
    ('Е', 'E'),
    ('К', 'K'),
    ('М', 'M'),
    ('Н', 'H'),
    ('О', 'O'),
    ('Р', 'P'),
    ('С', 'C'),
    ('Т', 'T'),
    ('Х', 'X'),
];
const WHOLE: usize = 200;
const PURR: [char; 4] = ['М', 'Я', 'У', '!'];

/// Чисты ли слова: строки читаем и слитно, и врозь (`words_ok`).
pub(crate) fn is_decent(rows: &[String]) -> bool {
    let is_clean = |words: &str| clean(words, WHOLE).hits == 0;
    let twin = |letter: char| {
        let known = TWINS.iter().find(|(russian, _)| *russian == letter);
        known.map_or(letter, |&(_, latin)| latin)
    };
    [" ", ""].into_iter().all(|gap| {
        let words = rows.join(gap);
        let latin: String = words.chars().map(twin).collect();
        is_clean(&words) && is_clean(&latin)
    })
}

/// Что написано на табло: строка на ряд, рисунок — пробел.
fn rows(screens: &[Display]) -> Vec<String> {
    let rows = screens.chunk_by(|a, b| a.cell.y == b.cell.y);
    let row = |row: &[Display]| {
        let letters = row.iter().map(|screen| screen.letter().unwrap_or(' '));
        letters.collect()
    };
    rows.map(row).collect()
}

impl GameWorld {
    /// Проверить табло, в котором стоит этот экран.
    pub(super) fn tame_screen(&mut self, i: usize) {
        if !self.is_open_to_friends() {
            return;
        }
        let group = self.screen_group(i);
        let shown = |world: &Self| -> Vec<Display> {
            let screens = group.iter().map(|&n| world.display_at_index(n));
            screens.collect()
        };
        let screens = shown(self);
        if is_decent(&rows(&screens)) {
            return;
        }
        let mut from = 0;
        while from < screens.len() {
            let is_letter = |screen: &Display| screen.letter().is_some_and(|letter| letter != ' ');
            let is_next = |to: usize| {
                let Cell { x, y } = screens[to].cell;
                to == from || screens[to - 1].cell == Cell { x: x - 1, y }
            };
            let rest = from..screens.len();
            let to = rest.take_while(|&to| is_letter(&screens[to]) && is_next(to));
            let to = from + to.count();
            let word = screens[from..to].iter().filter_map(Display::letter);
            if to > from && !is_decent(&[word.collect()]) {
                for (k, &n) in group[from..to].iter().enumerate() {
                    let letter = Display::index_of(PURR[k.min(3)]).unwrap_or(0);
                    self.change_screen(n, |screen| screen.dots = Display::glyph(letter));
                }
            }
            from = to.max(from + 1);
        }
        // Не помогло — гаснут все буквы.
        let screens = shown(self);
        if !is_decent(&rows(&screens)) {
            for (screen, &n) in screens.iter().zip(&group) {
                if screen.letter().is_some() {
                    self.change_screen(n, |screen| screen.dots = [0; 8]);
                }
            }
        }
    }

    /// Мир открывают друзьям: слова на его табло теперь прочтут и другие.
    pub(in crate::world) fn tame_screens(&mut self) {
        let ScreenWall { at, .. } = self.screen_wall();
        let mut seen: Vec<usize> = Vec::new();
        for i in at.into_values() {
            if !seen.contains(&i) {
                seen.extend(self.screen_group(i));
                self.tame_screen(i);
            }
        }
    }
}
