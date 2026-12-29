//! Надписи пиксельными буквами. Системные шрифты не нужны.
use crate::{render::Canvas, tr::Lang};
use mur_glitch_core::{
    canvas::{self, Rect},
    catalog::Rgba,
};

/// Ширина буквы вместе с пробелом до следующей, в точках при размере 1.
pub(crate) const PITCH: i32 = 6;

/// Ширина строки в точках.
pub(crate) fn width(text: &str, size: i32) -> i32 {
    text.chars().flat_map(char::to_uppercase).count() as i32 * PITCH * size
}

/// Сколько букв влезет в столько точек.
pub(crate) fn fit(dots: i32) -> usize {
    (dots.max(0) / PITCH) as usize
}

/// Надпись в мире: она темнеет ночью вместе с тем, кто под ней. `(left, y)` — угол первой буквы.
pub(crate) fn write(sketch: &mut canvas::Canvas, at: (i32, i32), text: &str, color: Rgba) {
    write_in(sketch, Lang::default(), at, text, color);
}

/// То же заглавными буквами этого языка: по-турецки у «i» точка остаётся. Перевести слова — дело того, кто
/// пишет: ему же по ним мерить плашку.
pub(crate) fn write_in(
    sketch: &mut canvas::Canvas,
    lang: Lang,
    (left, y): (i32, i32),
    text: &str,
    color: Rgba,
) {
    #[cfg(test)]
    SHOWN.with_borrow_mut(|shown| shown.iter_mut().for_each(|shown| shown.push(text.into())));
    for (i, ch) in text.chars().flat_map(|ch| lang.upper(ch)).enumerate() {
        for (row, bits) in glyph(ch).into_iter().enumerate() {
            for column in (0..5).filter(|column| bits >> (4 - column) & 1 == 1) {
                let (x, y) = (left + i as i32 * PITCH + column, y + row as i32);
                sketch.rect(Rect::new(x as f32, y as f32, 1., 1.), color);
            }
        }
    }
}

/// Столько букв влезает в строку кадра между кнопками.
pub(crate) const LETTERS: usize = 45;

/// Разбить на строки по словам, не длиннее стольких букв.
pub(crate) fn wrap(text: &str, letters: usize) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    let mut words = text.split_whitespace().peekable();
    while let Some(word) = words.next() {
        // На узкой плашке переносим «99 %» и «2 с» вместе, иначе знак останется один на строке.
        let is_number = word.ends_with(|ch: char| ch.is_ascii_digit());
        let is_unit = |next: &&&str| **next == "%" || is_number && matches!(**next, "с" | "с.");
        let unit = words.peek().filter(is_unit);
        let need = word.chars().count() + unit.map_or(0, |unit| 1 + unit.chars().count());
        match lines.last_mut() {
            Some(line) if line.chars().count() + 1 + need <= letters => {
                line.push(' ');
                line.push_str(word);
            }
            _ => lines.push(word.into()),
        }
    }
    lines
}

#[test]
fn a_long_name_is_cut_between_words() {
    assert_eq!(cut_words("1. The First Cat Bed", 18), "1. The First Cat…");
    assert_eq!(cut_words("1. Первая лежанка", 20), "1. Первая лежанка");
    assert_eq!(cut_words("Длиннющеесловобезпробелов", 10), "Длиннющее…");
}

#[test]
fn growth_and_percent_sign_share_a_line() {
    let hint = "Каучуковое дерево растёт: 99 %";
    assert_eq!(wrap(hint, 28), ["Каучуковое дерево растёт:", "99 %"]);
    assert_eq!(wrap(hint, hint.chars().count()), [hint]);
    let pause = "Пауза: 0,5 · 1 · 2 с. Потом снова с начала";
    assert_eq!(
        wrap(pause, 19),
        ["Пауза: 0,5 · 1 ·", "2 с. Потом снова с", "начала"]
    );
}

/// Строка не длиннее стольких букв. Не влезло — в конце многоточие.
pub(crate) fn cut(text: &str, letters: usize) -> String {
    if text.chars().count() <= letters {
        return text.into();
    }
    let head: String = text.chars().take(letters.saturating_sub(1)).collect();
    format!("{}…", head.trim_end())
}

/// То же, но обрывается между словами, если в начале есть хоть одно целое слово: «1. The First…».
pub(crate) fn cut_words(text: &str, letters: usize) -> String {
    let short = cut(text, letters);
    let Some(head) = short.strip_suffix('…') else {
        return short;
    };
    let rest = &text[head.len()..];
    if rest.starts_with(' ') {
        return short;
    }
    match head.rfind(' ') {
        Some(space) if space > 0 => format!("{}…", head[..space].trim_end()),
        _ => short,
    }
}

impl Canvas<'_> {
    /// Рисунок по битам: `rows` — строки сверху вниз, по `w` клеток, клетка — `n` точек.
    pub fn symbol(&mut self, x: i32, y: i32, n: i32, rows: &[u8], w: i32, color: u32) {
        for (j, &mask) in rows.iter().enumerate() {
            for i in 0..w {
                if mask & (1 << (w - 1 - i)) != 0 {
                    self.rect(x + i * n, y + j as i32 * n, n, n, color);
                }
            }
        }
    }

    pub fn label(&mut self, x: i32, y: i32, n: i32, text: &str, color: u32) {
        #[cfg(test)]
        SHOWN.with_borrow_mut(|shown| shown.iter_mut().for_each(|shown| shown.push(text.into())));
        let lang = self.lang;
        for (i, ch) in text.chars().flat_map(|ch| lang.upper(ch)).enumerate() {
            self.symbol(x + i as i32 * n * PITCH, y, n, &glyph(ch), 5, color);
        }
    }

    /// Исчезающий текст поверх мира. У каждой точки буквы свой фон.
    pub fn fading_label(&mut self, x: i32, y: i32, text: &str, color: u32, alpha: u8) {
        if alpha == 255 {
            self.label(x, y, 1, text, color);
            return;
        }
        #[cfg(test)]
        SHOWN.with_borrow_mut(|shown| shown.iter_mut().for_each(|shown| shown.push(text.into())));
        let (wide, tall) = self.size;
        let lang = self.lang;
        for (i, ch) in text.chars().flat_map(|ch| lang.upper(ch)).enumerate() {
            for (j, bits) in glyph(ch).into_iter().enumerate() {
                for column in (0..5).filter(|column| bits >> (4 - column) & 1 == 1) {
                    let (u, v) = (x + i as i32 * PITCH + column, y + j as i32);
                    if (0..wide).contains(&u) && (0..tall).contains(&v) {
                        let dot = &mut self.row(v)[u as usize];
                        *dot = 0xff000000 | crate::render::blend(*dot, color, i32::from(alpha));
                    }
                }
            }
        }
    }
}

#[cfg(test)]
thread_local! {
    static SHOWN: std::cell::RefCell<Option<Vec<String>>> = const { std::cell::RefCell::new(None) };
}

/// Надписи, которые нарисовали за это время: так проверки читают кадр словами.
#[cfg(test)]
pub(crate) fn shown(draw: impl FnOnce()) -> Vec<String> {
    SHOWN.with_borrow_mut(|shown| *shown = Some(Vec::new()));
    draw();
    SHOWN.with_borrow_mut(Option::take).unwrap_or_default()
}

/// Есть ли у нас такая буква.
#[cfg(test)]
pub(crate) fn knows(letter: char) -> bool {
    letter.to_uppercase().all(|letter| glyph(letter) != [0; 7])
}

// Семь строк по пять бит. Незнакомая буква в чужом названии остаётся пробелом.
fn glyph(ch: char) -> [u8; 7] {
    match ch {
        'А' | 'A' => [14, 17, 17, 31, 17, 17, 17],
        'Б' => [31, 16, 16, 30, 17, 17, 30],
        'В' | 'B' => [30, 17, 17, 30, 17, 17, 30],
        'Г' => [31, 16, 16, 16, 16, 16, 16],
        'Д' => [14, 10, 10, 10, 10, 31, 17],
        'Е' | 'E' => [31, 16, 16, 30, 16, 16, 31],
        'Ё' => [10, 0, 31, 16, 30, 16, 31],
        'Ж' => [21, 21, 21, 14, 21, 21, 21],
        'И' => [17, 17, 19, 21, 25, 17, 17],
        'Й' => [10, 4, 17, 19, 21, 25, 17],
        'К' | 'K' => [17, 18, 20, 24, 20, 18, 17],
        'Л' => [15, 9, 9, 9, 9, 9, 17],
        'М' | 'M' => [17, 27, 21, 21, 17, 17, 17],
        'Н' | 'H' => [17, 17, 17, 31, 17, 17, 17],
        'О' | 'O' | '0' => [14, 17, 17, 17, 17, 17, 14],
        'П' => [31, 17, 17, 17, 17, 17, 17],
        'Р' | 'P' => [30, 17, 17, 30, 16, 16, 16],
        'С' | 'C' => [15, 16, 16, 16, 16, 16, 15],
        'Т' | 'T' => [31, 4, 4, 4, 4, 4, 4],
        'У' => [17, 17, 17, 15, 1, 1, 14],
        'Ф' => [4, 14, 21, 21, 14, 4, 4],
        'Х' | 'X' => [17, 17, 10, 4, 10, 17, 17],
        'Ц' => [18, 18, 18, 18, 18, 31, 1],
        'Ч' => [17, 17, 17, 15, 1, 1, 1],
        'Ш' => [21, 21, 21, 21, 21, 21, 31],
        'Щ' => [21, 21, 21, 21, 21, 31, 1],
        'Ъ' => [24, 8, 8, 14, 9, 9, 14],
        'Ы' => [17, 17, 17, 29, 21, 21, 29],
        'Ь' => [16, 16, 16, 30, 17, 17, 30],
        'Э' => [14, 17, 1, 7, 1, 17, 14],
        'Ю' => [18, 21, 21, 29, 21, 21, 18],
        'Я' => [15, 17, 17, 15, 5, 9, 17],
        'D' => [30, 17, 17, 17, 17, 17, 30],
        'F' => [31, 16, 16, 30, 16, 16, 16],
        'G' => [14, 17, 16, 23, 17, 17, 14],
        'I' => [14, 4, 4, 4, 4, 4, 14],
        'J' => [7, 2, 2, 2, 2, 18, 12],
        'L' => [16, 16, 16, 16, 16, 16, 31],
        'N' => [17, 17, 25, 21, 19, 17, 17],
        'Q' => [14, 17, 17, 17, 21, 18, 13],
        'R' => [30, 17, 17, 30, 20, 18, 17],
        'S' => [15, 16, 16, 14, 1, 1, 30],
        'U' => [17, 17, 17, 17, 17, 17, 14],
        'V' => [17, 17, 17, 17, 17, 10, 4],
        'W' => [17, 17, 17, 21, 21, 27, 17],
        'Y' => [17, 17, 10, 4, 4, 4, 4],
        'Z' => [31, 1, 2, 4, 8, 16, 31],
        // Буквы испанского, португальского и турецкого: знак над буквой, а сама она ниже ростом, как Ё.
        'Á' => [2, 4, 14, 17, 31, 17, 17],
        'À' => [8, 4, 14, 17, 31, 17, 17],
        'Â' => [4, 10, 14, 17, 31, 17, 17],
        'Ã' => [13, 22, 14, 17, 31, 17, 17],
        'É' => [2, 4, 31, 16, 30, 16, 31],
        'Ê' => [4, 10, 31, 16, 30, 16, 31],
        'Í' => [2, 4, 14, 4, 4, 4, 14],
        'Ó' => [2, 4, 14, 17, 17, 17, 14],
        'Ô' => [4, 10, 14, 17, 17, 17, 14],
        'Õ' => [13, 22, 14, 17, 17, 17, 14],
        'Ö' => [10, 0, 14, 17, 17, 17, 14],
        'Ú' => [2, 4, 17, 17, 17, 17, 14],
        'Ü' => [10, 0, 17, 17, 17, 17, 14],
        'Ñ' => [13, 22, 17, 25, 21, 19, 17],
        'Ç' => [15, 16, 16, 16, 15, 4, 12],
        'Ğ' => [10, 4, 15, 16, 19, 17, 15],
        'İ' => [4, 0, 14, 4, 4, 4, 14],
        'Ş' => [15, 16, 14, 1, 30, 4, 12],
        'º' => [6, 9, 9, 6, 0, 15, 0],
        'ª' => [6, 1, 7, 9, 7, 0, 15],
        '1' => [4, 12, 20, 4, 4, 4, 31],
        '2' => [14, 17, 1, 2, 4, 8, 31],
        'З' | '3' => [30, 1, 1, 14, 1, 1, 30],
        '4' => [2, 6, 10, 18, 31, 2, 2],
        '5' => [31, 16, 16, 30, 1, 1, 30],
        '6' => [14, 16, 16, 30, 17, 17, 14],
        '7' => [31, 1, 2, 4, 8, 8, 8],
        '8' => [14, 17, 17, 14, 17, 17, 14],
        '9' => [14, 17, 17, 15, 1, 1, 14],
        '.' => [0, 0, 0, 0, 0, 12, 12],
        ',' => [0, 0, 0, 0, 12, 4, 8],
        '…' => [0, 0, 0, 0, 0, 0, 21],
        ':' => [0, 12, 12, 0, 12, 12, 0],
        ';' => [0, 12, 12, 0, 12, 4, 8],
        '!' => [4, 4, 4, 4, 4, 0, 4],
        '?' => [14, 17, 1, 2, 4, 0, 4],
        '-' | '−' | '–' | '—' => [0, 0, 0, 31, 0, 0, 0],
        '_' => [0, 0, 0, 0, 0, 0, 31],
        '¿' => [4, 0, 4, 8, 16, 17, 14],
        '¡' => [4, 0, 4, 4, 4, 4, 4],
        '“' => [9, 18, 18, 0, 0, 0, 0],
        '”' => [9, 9, 18, 0, 0, 0, 0],
        '"' => [10, 10, 0, 0, 0, 0, 0],
        '&' => [12, 18, 20, 8, 21, 18, 13],
        '#' => [10, 10, 31, 10, 31, 10, 10],
        '*' => [0, 21, 14, 31, 14, 21, 0],
        '>' => [0, 16, 4, 1, 4, 16, 0],
        '\'' | '’' => [4, 4, 8, 0, 0, 0, 0],
        '×' => [0, 17, 10, 4, 10, 17, 0],
        'Σ' => [31, 16, 8, 4, 8, 16, 31],
        '=' => [0, 0, 31, 0, 31, 0, 0],
        '≥' => [16, 4, 1, 4, 16, 0, 31],
        '<' => [0, 1, 4, 16, 4, 1, 0],
        '✓' => [0, 1, 1, 2, 18, 12, 4],
        '·' => [0, 0, 0, 4, 0, 0, 0],
        '+' => [0, 4, 4, 31, 4, 4, 0],
        '/' => [1, 1, 2, 4, 8, 16, 16],
        '«' => [0, 5, 10, 20, 10, 5, 0],
        '»' => [0, 20, 10, 5, 10, 20, 0],
        '→' => [0, 4, 2, 31, 2, 4, 0],
        '←' => [0, 4, 8, 31, 8, 4, 0],
        '↑' => [4, 14, 21, 4, 4, 4, 0],
        '↓' => [0, 4, 4, 4, 21, 14, 4],
        '★' => [4, 4, 31, 14, 14, 27, 17],
        '↻' => [13, 19, 23, 16, 17, 14, 0],
        '%' => [24, 25, 2, 4, 8, 19, 3],
        '№' => [19, 27, 22, 18, 18, 0, 31],
        '(' => [2, 4, 8, 8, 8, 4, 2],
        ')' => [8, 4, 2, 2, 2, 4, 8],
        '[' => [14, 8, 8, 8, 8, 8, 14],
        ']' => [14, 2, 2, 2, 2, 2, 14],
        _ => [0; 7],
    }
}
