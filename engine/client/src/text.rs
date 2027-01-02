//! Надписи пиксельными буквами. Системные шрифты не нужны.
use crate::{render::Canvas, tr::Lang};
use mur_glitch_core::{
    canvas::{self, Rect},
    catalog::Rgba,
};
use std::borrow::Cow;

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
    Label::note(text, None);
    for (right, down) in dots(lang, text) {
        let (x, y) = (left + right, y + down);
        sketch.rect(Rect::new(x as f32, y as f32, 1., 1.), color);
    }
}

/// Точки надписи для того, кто рисует её сам: от угла первой буквы, размером 1.
pub(crate) fn dots(lang: Lang, text: &str) -> impl Iterator<Item = (i32, i32)> + '_ {
    let letters = text.chars().flat_map(move |ch| lang.upper(ch));
    letters.enumerate().flat_map(|(i, ch)| {
        let rows = glyph(ch).into_iter().enumerate();
        rows.flat_map(move |(row, bits)| {
            let columns = (0..5).filter(move |column| bits >> (4 - column) & 1 == 1);
            columns.map(move |column| (i as i32 * PITCH + column, row as i32))
        })
    })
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

/// Каким размером написать строку в месте шириной `room` точек и что от неё там останется. Перевод бывает длиннее
/// русских слов: не вошёл — пишем мельче, не вошёл и так — обрываем между словами.
pub(crate) fn squeeze(text: &str, big: i32, room: i32) -> (i32, Cow<'_, str>) {
    // За последней буквой пустая колонка: ей места не нужно.
    let fits = |size: &i32| width(text, *size) - size <= room;
    match (1..=big).rev().find(fits) {
        Some(size) => (size, text.into()),
        None => (1, cut_words(text, fit(room + 1)).into()),
    }
}

/// Разбить на строки для места `(ширина, высота)` и подобрать размер букв, как [`squeeze`]. Строки стоят через
/// четыре точки (`Canvas::rows`), а лишние обрываются многоточием.
pub(crate) fn settle(text: &str, big: i32, (wide, tall): (i32, i32)) -> (i32, Vec<String>) {
    let most = |size: i32| ((tall + 4) / (7 * size + 4)).max(1) as usize;
    let lay = |size: i32| (size, wrap(text, fit(wide / size + 1)));
    let mut laid = (1..=big).rev().map(lay);
    if let Some(laid) = laid.find(|(size, rows)| rows.len() <= most(*size)) {
        return laid;
    }
    let (_, mut rows) = lay(1);
    let rest: Vec<String> = rows.drain(most(1) - 1..).collect();
    rows.push(cut_words(&rest.join(" "), fit(wide + 1)));
    (1, rows)
}

#[test]
fn a_long_translation_is_written_smaller_and_then_cut_between_words() {
    let word = "Скопировать";
    assert_eq!(squeeze(word, 2, 2 * 66 - 2), (2, word.into()));
    assert_eq!(squeeze(word, 2, 2 * 66 - 3), (1, word.into()));
    assert_eq!(squeeze("Взять себе", 2, 40), (1, "Взять…".into()));
    let hint = "один два три четыре пять";
    let lines = |tall| {
        let (size, rows) = settle(hint, 2, (108, tall));
        (size, rows.join("/"))
    };
    assert_eq!(lines(68), (2, "один два/три/четыре/пять".into()));
    assert_eq!(lines(67), (1, "один два три/четыре пять".into()));
    assert_eq!(lines(10), (1, "один два три…".into()));
}

impl Canvas<'_> {
    /// Слова окна на языке игрока, не шире `room` точек. Имена и всё, что набрал сам игрок, пишет [`Self::label`]:
    /// сами по себе они не ключ словаря.
    pub(crate) fn say(&mut self, (x, y): (i32, i32), big: i32, room: i32, words: &str, color: u32) {
        let lang = self.lang;
        let words = lang.shown(words);
        let (size, words) = squeeze(&words, big, room);
        self.label(x, y + (big - size) * 7 / 2, size, &words, color);
    }

    /// То же посередине места: надпись на кнопке.
    pub(crate) fn say_in(
        &mut self,
        place: impl Into<(i32, i32, i32, i32)>,
        big: i32,
        words: &str,
        color: u32,
    ) {
        let (x, y, wide, tall) = place.into();
        let lang = self.lang;
        let words = lang.shown(words);
        let (size, words) = squeeze(&words, big, wide - 4);
        let left = x + (wide - width(&words, size) + size) / 2;
        self.label(left, y + (tall - 7 * size) / 2, size, &words, color);
    }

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
        Label::note(
            text,
            Some((self.start(), (x, y, width(text, n) - n, 7 * n))),
        );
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
        Label::note(text, Some((self.start(), (x, y, width(text, 1) - 1, 7))));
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
    static SHOWN: std::cell::RefCell<Option<Vec<Label>>> = const { std::cell::RefCell::new(None) };
}

/// Место на холсте: где в памяти его первая точка и через сколько точек следующий ряд, а потом угол и размер.
#[cfg(test)]
type Place = ((usize, usize), (i32, i32, i32, i32));

/// Надпись, которую нарисовали: слова и место букв. У надписи в мире места в кадре ещё нет.
#[cfg(test)]
pub(crate) struct Label {
    /// Пусто — это не надпись, а плашка: она закрыла то, что под ней.
    pub words: String,
    place: Option<Place>,
}

#[cfg(test)]
impl Label {
    fn note(words: &str, place: Option<Place>) {
        SHOWN.with_borrow_mut(|shown| {
            if let Some(shown) = shown {
                let words = words.to_owned();
                shown.push(Self { words, place });
            }
        });
    }

    /// Закрасили прямоугольник, под которым целиком прячется хотя бы буква.
    pub fn cover(place: Place) {
        let (_, (_, _, wide, tall)) = place;
        if wide >= PITCH && tall >= 7 {
            Self::note("", Some(place));
        }
    }

    /// Место букв в кадре, первая точка которого лежит по адресу `start`: надпись писали на его части.
    pub fn place(&self, start: usize) -> Option<(i32, i32, i32, i32)> {
        let ((from, pitch), (x, y, wide, tall)) = self.place?;
        let skipped = (from - start) / size_of::<u32>();
        let (left, top) = ((skipped % pitch) as i32, (skipped / pitch) as i32);
        Some((left + x, top + y, wide, tall))
    }
}

/// Чем надписи мешают друг другу в кадре такого размера, первая точка которого лежит по адресу `start`: какая
/// вылезла за край и какая легла на другую.
#[cfg(test)]
pub(crate) fn clashes(labels: &[Label], start: usize, (wide, tall): (i32, i32)) -> Vec<String> {
    let seen: Vec<_> = labels
        .iter()
        .filter_map(|label| Some((label.words.trim(), label.place(start)?)))
        .collect();
    let common = |(x, y, w, h): (i32, i32, i32, i32), (a, b, c, d)| {
        let (left, top) = (x.max(a), y.max(b));
        let (right, low) = ((x + w).min(a + c), (y + h).min(b + d));
        (left, top, right - left, low - top)
    };
    let mut wrong = Vec::new();
    for (i, &(words, place @ (x, y, w, h))) in seen.iter().enumerate() {
        if words.is_empty() {
            continue;
        }
        if x < 0 || y < 0 || x + w > wide || y + h > tall {
            wrong.push(format!("за краем «{words}»"));
        }
        for (j, &(other, below)) in seen[..i].iter().enumerate() {
            let shared @ (_, _, across, down) = common(place, below);
            // Обводка пишет одно и то же несколько раз, а горящие звёздочки ложатся на погасшие.
            let is_same = other.is_empty() || other.starts_with(words);
            if is_same || across <= 0 || down <= 0 {
                continue;
            }
            // Между ними могли положить плашку: подсказка закрывает то, что под ней.
            let mut plates = seen[j..i].iter().filter(|(words, _)| words.is_empty());
            if !plates.any(|&(_, plate)| common(plate, shared) == shared) {
                wrong.push(format!("«{words}» поверх «{other}»"));
            }
        }
    }
    wrong
}

/// Надписи, которые нарисовали за это время: так проверки читают кадр словами.
#[cfg(test)]
pub(crate) fn labels(draw: impl FnOnce()) -> Vec<Label> {
    SHOWN.with_borrow_mut(|shown| *shown = Some(Vec::new()));
    draw();
    SHOWN.with_borrow_mut(Option::take).unwrap_or_default()
}

/// То же без мест.
#[cfg(test)]
pub(crate) fn shown(draw: impl FnOnce()) -> Vec<String> {
    let words = labels(draw).into_iter().map(|label| label.words);
    words.filter(|words| !words.is_empty()).collect()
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
        '▲' => [0, 4, 4, 14, 14, 31, 0],
        '▼' => [0, 31, 14, 14, 4, 4, 0],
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
