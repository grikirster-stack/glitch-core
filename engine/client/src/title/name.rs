//! Имя котика и номер мастерской. Раскладка общая для пальца, мыши и рамки геймпада.
use super::{centered, panel, Rect, BACKGROUND as BACK, BORDER, GOLD, INK, MINT, TEXT};
use crate::{render::Canvas, text, tr::Lang, Action};
use mur_glitch_core::chat;

const LIMIT: usize = 16;
pub(crate) const ROWS: [[&str; 4]; 2] = [
    ["1234567890-._", "ЁЙЦУКЕНГШЩЗХЪ", "ФЫВАПРОЛДЖЭ", "ЯЧСМИТЬБЮ"],
    ["1234567890-._", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"],
];
const FOOT: [(i32, i32); 5] = [(23, 106), (135, 90), (231, 140), (377, 118), (501, 116)];
const LAST: usize = 4;

pub(crate) enum Result {
    Stay,
    Cancel,
    Save(String),
}

pub(crate) struct Editor {
    name: String,
    seed: bool,
    replace: bool,
    latin: bool,
    row: usize,
    col: usize,
    hint: Option<&'static str>,
}

impl Editor {
    pub(super) fn new(current: &str, lang: Lang) -> Self {
        let latin = lang.is_latin();
        Self {
            name: current.trim().chars().take(LIMIT).collect(),
            seed: false,
            replace: true,
            latin,
            // Рамка геймпада встаёт на первую букву азбуки: «А» или «A».
            row: 2,
            col: if latin { 0 } else { 3 },
            hint: None,
        }
    }

    pub(crate) fn workshop(text: &str, lang: Lang) -> Self {
        Self {
            // В атласе бывает длинный номер из готового сохранения.
            name: text.to_owned(),
            seed: true,
            row: 0,
            col: 0,
            ..Self::new("", lang)
        }
    }

    fn limit(&self) -> usize {
        if self.seed {
            12
        } else {
            LIMIT
        }
    }

    fn letters(&self, row: usize) -> &'static str {
        ROWS[self.latin as usize][row]
    }

    fn count(&self, row: usize) -> usize {
        if row == LAST {
            FOOT.len()
        } else {
            self.letters(row).chars().count()
        }
    }

    fn area(&self, row: usize, col: usize) -> Rect {
        if row == LAST {
            let (x, width) = FOOT[col];
            return (x, 298, width, 46);
        }
        let x = 322 - self.count(row) as i32 * 23 + col as i32 * 46;
        (x, 94 + row as i32 * 48, 42, 44)
    }

    fn cap(&self, c: &mut Canvas<'_>, row: usize, col: usize, label: &str, state: (bool, bool)) {
        let (x, y, w, h) = self.area(row, col);
        let (on, pressed) = state;
        let size = if row == LAST { 2 } else { 3 };
        // Буквы на клавишах — не слова, остальное подписано на языке игрока.
        let is_word = row == LAST && label != "АБВ";
        let label = if is_word { c.lang.text(label) } else { label };
        let (size, label) = text::squeeze(label, size, w - 6);
        if row == LAST && col == FOOT.len() - 1 {
            super::wide_button(c, (x, y, w, h), &label, true, super::primary(on, pressed));
            return;
        }
        let edge = if on { MINT } else { BORDER };
        panel(c, (x, y, w, h), edge, super::shade(on, pressed));
        let top = y + (h - 7 * size) / 2;
        centered(c, x + w / 2, top, size, &label, TEXT);
    }

    pub(crate) fn draw(
        &self,
        c: &mut Canvas<'_>,
        steered: bool,
        pointed: Option<(usize, usize)>,
        held: bool,
    ) {
        let focus = if steered {
            Some((self.row, self.col))
        } else {
            pointed
        };
        let state = |row, col| (focus == Some((row, col)), held);
        c.rect(0, 0, 640, 360, BACK);
        let title = self.hint.unwrap_or(if self.seed {
            "Номер или слово. Пусто — случайный мир"
        } else {
            "Как зовут котика?"
        });
        let color = if self.hint.is_some() { GOLD } else { MINT };
        let (size, title) = text::squeeze(c.lang.text(title), 2, 600);
        centered(c, 320, 13 + (2 - size) * 7 / 2, size, &title, color);
        panel(c, (23, 38, 594, 44), BORDER, INK);
        c.rect(23, 80, 594, 2, MINT);
        // Ушастая мордочка у имени.
        c.symbol(40, 46, 4, &[65, 99, 127, 93, 127, 119, 62], 7, MINT);
        let len = self.name.chars().count();
        let limit = self.limit();
        let count = if self.seed && len > limit {
            String::new()
        } else {
            format!("{len}/{limit}")
        };
        c.label(600 - text::width(&count, 2), 53, 2, &count, TEXT);
        let width = text::width(&self.name, 3);
        let left = 320 - width / 2;
        if self.replace && len != 0 {
            c.rect(left - 5, 45, width + 8, 29, super::shade(true, false));
        } else if len < limit {
            c.rect(left + width + 1, 48, 3, 23, MINT);
        }
        c.label(left, 49, 3, &self.name, TEXT);

        let mut buffer = [0; 4];
        for row in 0..LAST {
            for (col, letter) in self.letters(row).chars().enumerate() {
                self.cap(
                    c,
                    row,
                    col,
                    letter.encode_utf8(&mut buffer),
                    state(row, col),
                );
            }
        }
        let switch = if self.latin { "АБВ" } else { "ABC" };
        let labels = ["Назад", switch, "Пробел", "Стереть", "Готово"];
        for (col, label) in labels.into_iter().enumerate() {
            self.cap(c, LAST, col, label, state(LAST, col));
        }
    }

    pub(crate) fn hit(&self, x: i32, y: i32) -> Option<(usize, usize)> {
        for row in 0..=LAST {
            for col in 0..self.count(row) {
                let (u, v, w, h) = self.area(row, col);
                if (u..u + w).contains(&x) && (v..v + h).contains(&y) {
                    return Some((row, col));
                }
            }
        }
        None
    }

    pub(crate) fn tap(&mut self, row: usize, col: usize) -> Result {
        self.row = row;
        self.col = col;
        self.press()
    }

    pub(crate) fn key(&mut self, a: Action) -> Result {
        let n = self.count(self.row);
        match a {
            Action::Close | Action::Atlas => return Result::Cancel,
            Action::Enter | Action::Jump | Action::Use => return self.press(),
            Action::Take => self.erase(),
            Action::Bag | Action::Place => self.switch(),
            Action::Left => self.col = (self.col + n - 1) % n,
            Action::Right => self.col = (self.col + 1) % n,
            Action::Up | Action::Down | Action::Save => {
                // У рядов разная длина. Идём к ближайшей по горизонтали кнопке.
                let center = |row, col| {
                    let (x, _, w, _) = self.area(row, col);
                    x + w / 2
                };
                let x = center(self.row, self.col);
                let step = if a == Action::Up { LAST } else { 1 };
                let row = (self.row + step) % (LAST + 1);
                self.col = (0..self.count(row))
                    .min_by_key(|&col| (center(row, col) - x).abs())
                    .unwrap();
                self.row = row;
            }
            _ => {}
        }
        Result::Stay
    }

    fn switch(&mut self) {
        self.latin = !self.latin;
        self.col = self.col.min(self.count(self.row) - 1);
    }

    pub(crate) fn type_char(&mut self, ch: char) -> Result {
        match ch {
            '\r' => {
                self.row = LAST;
                self.col = 4;
                return self.press();
            }
            '\u{8}' => self.erase(),
            _ if self.seed && !ch.is_control() => self.add(ch),
            _ if ch == ' '
                || ROWS
                    .iter()
                    .flatten()
                    .any(|r| r.contains(ch.to_uppercase().next().unwrap())) =>
            {
                self.hint = None;
                self.add(ch);
            }
            _ => {}
        }
        Result::Stay
    }

    fn erase(&mut self) {
        self.hint = None;
        if self.seed && self.replace {
            self.name.clear();
        } else {
            self.name.pop();
        }
        self.replace = false;
    }

    fn press(&mut self) -> Result {
        self.hint = None;
        if self.row != LAST {
            self.add(self.letters(self.row).chars().nth(self.col).unwrap());
        } else {
            match self.col {
                0 => return Result::Cancel,
                1 => self.switch(),
                2 => self.add(' '),
                3 => self.erase(),
                _ => {
                    if self.seed {
                        return if self.replace {
                            Result::Cancel
                        } else {
                            Result::Save(self.name.clone())
                        };
                    }
                    let name = self.name.trim();
                    if name.chars().count() < 2 {
                        self.hint = Some("Нужно хотя бы два знака");
                    } else if !name.starts_with(char::is_alphanumeric)
                        || !name.ends_with(char::is_alphanumeric)
                    {
                        self.hint = Some("По краям нужны буквы или цифры");
                    } else if !chat::is_name(name) {
                        self.hint = Some("Такое имя не подойдёт. Придумай другое");
                    } else {
                        return Result::Save(name.to_owned());
                    }
                }
            }
        }
        Result::Stay
    }

    fn add(&mut self, letter: char) {
        if !self.seed && (self.replace || self.name.is_empty()) && !letter.is_alphanumeric() {
            self.hint = Some("Начни с буквы или цифры");
            return;
        }
        if self.replace {
            self.name.clear();
            self.replace = false;
        }
        if self.name.chars().count() >= self.limit() {
            self.hint = Some(if self.seed {
                "В номере до 12 знаков"
            } else {
                "В имени до 16 знаков"
            });
        } else if self.seed {
            self.name.push(letter);
        } else if letter != ' ' || !self.name.ends_with(' ') {
            if self.name.ends_with(char::is_alphabetic) {
                self.name.extend(letter.to_lowercase());
            } else {
                self.name.push(letter);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_atlas_may_have_a_longer_number_than_a_new_entry() {
        let old = i64::MAX.to_string();
        let mut field = Editor::workshop(&old, Lang::default());
        assert_eq!(field.name, old);
        assert!(matches!(field.type_char('\r'), Result::Cancel));
        field.type_char('\u{8}');
        assert!(field.name.is_empty());
        for ch in "0123456789012".chars() {
            field.type_char(ch);
        }
        assert_eq!(field.name, "012345678901");
    }

    /// Русские буквы на клавишах — русскому игроку, латинские — всем остальным, и рамка сразу стоит на «А».
    #[test]
    fn the_keys_start_with_the_letters_of_the_player() {
        for (code, first) in [("ru", "А"), ("en", "A"), ("tr", "A"), ("id", "A")] {
            let mut page = Editor::new("Мура", Lang::from_code(code));
            assert!(matches!(page.press(), Result::Stay));
            assert_eq!(page.name, first, "{code}");
            let seed = Editor::workshop("", Lang::from_code(code));
            assert_eq!(seed.latin, code != "ru", "{code}");
        }
    }

    /// Имя котика и номер мастерской спрашивают на языке игрока. Буквы на клавишах и само имя остаются как есть.
    #[test]
    fn the_page_speaks_every_language() {
        use crate::title::languages::{russian, LANGUAGES};
        const SIZE: (i32, i32) = (640, 360);
        let hints = [
            "Нужно хотя бы два знака",
            "По краям нужны буквы или цифры",
            "Такое имя не подойдёт. Придумай другое",
            "Начни с буквы или цифры",
            "В номере до 12 знаков",
            "В имени до 16 знаков",
        ];
        let hints = [None].into_iter().chain(hints.map(Some));
        let mut dots = vec![0; (SIZE.0 * SIZE.1) as usize];
        let start = dots.as_ptr() as usize;
        for code in LANGUAGES {
            let lang = Lang::from_code(code);
            for hint in hints.clone() {
                for mut page in [Editor::new("Мура", lang), Editor::workshop("мурр", lang)]
                {
                    page.hint = hint;
                    page.latin ^= page.seed;
                    let mut canvas = Canvas::new(&mut dots, SIZE);
                    canvas.lang = lang;
                    let labels = text::labels(|| page.draw(&mut canvas, false, None, false));
                    let words = labels.iter().map(|label| label.words.as_str());
                    let is_word = |words: &&str| {
                        words.chars().count() > 1 && !["АБВ", page.name.as_str()].contains(words)
                    };
                    let left: Vec<_> = words
                        .filter(is_word)
                        .filter(|words| russian(words))
                        .collect();
                    assert!(left.is_empty(), "{code}: {left:?}");
                    let clashes = text::clashes(&labels, start, SIZE);
                    assert!(clashes.is_empty(), "{code}: {clashes:?}");
                }
            }
        }
    }
}
