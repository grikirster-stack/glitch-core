//! Фильтр слов для чата, ника и названия мира (scripts/core/chat_filter.gd). Играют дети, поэтому грубое и
//! личное становится кошачьим звуком, а остальное сообщение остаётся как было. Что он ловит и чего не
//! может — в docs/chat.md.

use super::lists::{self, Swaps};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

/// Кошачьи звуки. Какой встанет, решают длина сообщения и номер замены: слово по нему не угадать.
pub const PURRS: [&str; 5] = ["мяу", "мур", "мрр", "фыр", "мяф"];
/// Букв в сообщении и звуков в мурчании.
pub const LONGEST: usize = 60;
const PURRING: usize = 10;
/// Имена и числа смотрим с запасом.
const WHOLE: usize = 200;
/// Столько цифр слитно, цифр через пробелы и скобки или чисел подряд — уже телефон.
const SOLID: usize = 7;
const SPACED: usize = 9;
const RUN: usize = 6;
/// Слово по слогам: слог не длиннее, слогов не больше, между ними столько знаков.
const SCRAP: usize = 2;
const SCRAPS: usize = 8;
const GAP: usize = 3;

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Rude,
    Private,
}

/// Кусок текста, который заменим.
struct Span {
    from: usize,
    to: usize,
    kind: Kind,
}

struct Token {
    from: usize,
    to: usize,
    word: String,
}

/// Текст после фильтра.
#[derive(Clone, Debug, PartialEq)]
pub struct Clean {
    pub text: String,
    /// Сколько мест заменено.
    pub hits: usize,
    /// Было ли среди них личное: телефон, ссылка, вопрос про возраст.
    pub is_private: bool,
}

/// Убрать грубое и личное.
pub fn clean(raw: &str, most: usize) -> Clean {
    let text = tidy(raw, most);
    let low = lowered(&text);
    let tokens = tokens(&low);
    let mut spans = contacts(&low);
    for token in &tokens {
        spans.extend(judge(&token.word, false).map(|kind| token.with(token, kind)));
    }
    spans.extend(syllables(&tokens));
    spans.extend(phrases(lists::PRIVATE_PHRASES, Kind::Private, &tokens));
    spans.extend(phrases(lists::RUDE_PHRASES, Kind::Rude, &tokens));
    spans.extend(number_runs(&tokens));
    cover(&text, spans)
}

/// Заменить ещё и все числа: телефон по кусочкам в нескольких сообщениях не передать.
pub fn clean_digits(raw: &str) -> Clean {
    let text = tidy(raw, LONGEST);
    let low = lowered(&text);
    let tokens = tokens(&low);
    let numbers = tokens.iter().filter(|token| is_number(&token.word));
    let spans = numbers.map(|token| token.with(token, Kind::Private));
    cover(&text, spans.collect())
}

/// Сколько в тексте цифр. Число словом — одна.
pub fn digits_in(raw: &str) -> usize {
    let low = lowered(&tidy(raw, WHOLE));
    let digits = low.iter().filter(|ch| ch.is_ascii_digit()).count();
    let tokens = tokens(&low);
    let spelt = tokens
        .iter()
        .filter(|token| has(lists::NUMBERS, &token.word));
    digits + spelt.count()
}

/// Годится ли имя: чистое и по словам, и слитно — «Су_ка», «х.у.й».
pub fn is_name(raw: &str) -> bool {
    let mut glued = lowered(&tidy(raw, WHOLE));
    glued.retain(|&ch| is_letter(ch) || ch.is_ascii_digit());
    let glued: String = glued.into_iter().collect();
    clean(raw, WHOLE).hits == 0 && judge(&glued, false).is_none()
}

/// Та же фраза одним мурчанием: слов столько же, а «!» и «?» в конце остаются.
pub fn purr(raw: &str) -> String {
    let text = tidy(raw, LONGEST);
    let low = lowered(&text);
    let Some(last) = low.last() else {
        return text;
    };
    let words = low
        .split(|&ch| !is_word(ch))
        .filter(|word| !word.is_empty());
    let sounds: Vec<_> = (0..words.count().clamp(1, PURRING))
        .map(|i| purr_at(low.len(), i))
        .collect();
    let tail = if "!?".contains(*last) { *last } else { ' ' };
    format!("{}{tail}", sounds.join(" ")).trim_end().into()
}

fn purr_at(len: usize, hit: usize) -> &'static str {
    PURRS[(len + hit) % PURRS.len()]
}

/// Невидимые знаки — прочь, любые пробелы и переводы строк — один пробел, по краям их нет.
pub fn tidy(raw: &str, most: usize) -> String {
    let mut out = String::new();
    let (mut count, mut gap) = (0, false);
    for ch in raw.chars().take(most * 4) {
        if is_space(ch) {
            gap = count > 0;
        } else if !is_hidden(ch) {
            if gap {
                out.push(' ');
                count += 1;
            }
            out.push(ch);
            (count, gap) = (count + 1, false);
            if count >= most {
                break;
            }
        }
    }
    out
}

// ------------------------------------------------------------------ Знаки

fn swap((from, to): Swaps, ch: char) -> Option<char> {
    let i = from.chars().position(|known| known == ch)?;
    to.chars().nth(i)
}

/// Те же знаки, какими их читает фильтр: строчные, без надстрочных знаков и «ё».
fn lowered(text: &str) -> Vec<char> {
    let lower = |ch: char| {
        let plain = swap(lists::ACCENTS, ch).or_else(|| ch.to_lowercase().next());
        plain.map_or(ch, |ch| if ch == 'ё' { 'е' } else { ch })
    };
    text.chars().map(lower).collect()
}

fn is_space(ch: char) -> bool {
    let wide = matches!(
        ch,
        '\u{2000}'..='\u{200a}' | '\u{2028}' | '\u{2029}' | '\u{202f}' | '\u{205f}'
    );
    wide || matches!(ch, ' ' | '\t'..='\r' | '\u{a0}' | '\u{1680}' | '\u{3000}')
}

/// Управляющие, невидимые и надстрочные знаки: ими разрывают слово, а вид его тот же.
fn is_hidden(ch: char) -> bool {
    matches!(ch,
        '\0'..='\u{1f}' | '\u{7f}'..='\u{9f}' | '\u{ad}' | '\u{300}'..='\u{36f}' | '\u{483}'..='\u{489}'
        | '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2060}'..='\u{206f}'
        | '\u{fe00}'..='\u{fe0f}' | '\u{feff}' | '\u{e0000}'..='\u{e0fff}')
}

fn is_cyrillic(ch: char) -> bool {
    matches!(ch, 'а'..='я') || swap(lists::NEIGHBOURS, ch).is_some()
}

fn is_letter(ch: char) -> bool {
    ch.is_ascii_lowercase() || is_cyrillic(ch)
}

/// Буква, цифра или значок, которым заменяют букву.
fn is_word(ch: char) -> bool {
    is_letter(ch) || ch.is_ascii_digit() || "*@$".contains(ch)
}

// ------------------------------------------------------------------ Слова

impl Token {
    fn with(&self, last: &Self, kind: Kind) -> Span {
        Span {
            from: self.from,
            to: last.to,
            kind,
        }
    }

    fn is_scrap(&self) -> bool {
        self.to - self.from <= SCRAP && self.word.chars().all(is_letter)
    }
}

fn tokens(low: &[char]) -> Vec<Token> {
    let is_inside = |i: usize| match low[i] {
        // Между буквами и восклицательный знак — буква: «п!зда».
        '!' if i > 0 && i + 1 < low.len() => is_letter(low[i - 1]) && is_letter(low[i + 1]),
        ch => is_word(ch),
    };
    let mut tokens = Vec::new();
    let mut from = 0;
    while from < low.len() {
        let to = (from..low.len()).find(|&i| !is_inside(i));
        let to = to.unwrap_or(low.len());
        if to > from {
            let word = low[from..to].iter().collect();
            tokens.push(Token { from, to, word });
        }
        from = to + 1;
    }
    tokens
}

fn has(list: &str, word: &str) -> bool {
    list.split_whitespace().any(|known| known == word)
}

/// Подошёл ли слову какой-нибудь корень, и нет ли в нём куска, с которым этот корень не страшен.
fn finds(roots: &str, word: &str, fits: impl Fn(&str) -> bool) -> bool {
    roots.split_whitespace().any(|line| {
        let mut parts = line.split('-');
        parts.next().is_some_and(&fits) && !parts.any(|safe| word.contains(safe))
    })
}

/// Что не так со словом. `strict` — оно склеено из слогов, и корень в середине не считается.
fn judge(word: &str, strict: bool) -> Option<Kind> {
    if word.contains('@') {
        return Some(Kind::Private);
    }
    if is_starred(word) {
        return Some(Kind::Rude);
    }
    let word = word.replace('*', "");
    if word.chars().filter(|&ch| is_letter(ch)).count() < 2 {
        return None;
    }
    let is_mixed = word.contains(|ch: char| ch.is_ascii_lowercase());
    // Слово целиком латиницей: сперва английские списки, а русские личные слова к нему не примеряем —
    // «families» читалось бы как «фамилия».
    let is_latin = is_mixed && !word.contains(is_cyrillic);
    if is_latin {
        let plain: String = word
            .chars()
            .map(|ch| swap(lists::EN_DIGITS, ch).unwrap_or(ch))
            .collect();
        let hit = english(&plain, strict).or_else(|| english(&collapse(&plain), strict));
        if hit.is_some() || has(lists::EN_SAFE, &word) {
            return hit;
        }
    }
    let readings = readings(&word, is_mixed, is_latin);
    readings
        .iter()
        .find_map(|reading| russian(reading, strict, !is_latin))
}

/// Звёздочка между буквами: «с*ка». По краям, как в «*машет лапой*», не считается.
fn is_starred(word: &str) -> bool {
    let before = word.split_once('*').map_or("", |(before, _)| before);
    let after = word.rsplit_once('*').map_or("", |(_, after)| after);
    before.contains(is_letter) && after.contains(is_letter)
}

/// Без повторов подряд: «сукааа» — «сука».
fn collapse(word: &str) -> String {
    let mut out = String::new();
    for ch in word.chars() {
        if !out.ends_with(ch) {
            out.push(ch);
        }
    }
    out
}

/// Как слово читается по-русски: латинские буквы по виду и по звуку, с повторами и без. Слово целиком
/// латиницей читаем по виду, только если на русские похожи все его буквы: «cyka», но не «scale».
fn readings(word: &str, is_mixed: bool, is_latin: bool) -> Vec<String> {
    let looks_russian = |ch: char| !ch.is_ascii_lowercase() || swap(lists::LOOKS, ch).is_some();
    let mut readings = Vec::new();
    for word in [word.to_owned(), collapse(word)] {
        if !is_latin || word.chars().all(looks_russian) {
            readings.push(word.chars().map(by_look).collect());
        }
        if is_mixed {
            readings.push(by_sound(&word));
        }
    }
    let both = |reading: String| {
        let short = collapse(&reading);
        [reading, short]
    };
    readings.into_iter().flat_map(both).collect()
}

fn by_look(ch: char) -> char {
    let look = swap(lists::LOOKS, ch).or_else(|| swap(lists::SOUNDS, ch));
    look.or_else(|| not_latin(ch)).unwrap_or(ch)
}

fn not_latin(ch: char) -> Option<char> {
    swap(lists::NEIGHBOURS, ch).or_else(|| swap(lists::RU_DIGITS, ch))
}

fn by_sound(word: &str) -> String {
    let mut out = String::new();
    let (mut rest, mut before) = (word, None);
    while let Some(ch) = rest.chars().next() {
        let pairs = lists::SOUND_PAIRS.split_whitespace();
        let mut pairs = pairs.filter_map(|pair| pair.split_once('-'));
        let (letters, sound) = match pairs.find(|(letters, _)| rest.starts_with(letters)) {
            Some((letters, sound)) => (letters.len(), sound.chars().next()),
            None => {
                let sound = match (ch, before) {
                    ('y', None | Some('a' | 'e' | 'i' | 'o' | 'u' | 'y')) => Some('й'),
                    ('y', _) => Some('ы'),
                    _ => swap(lists::SOUNDS, ch).or_else(|| not_latin(ch)),
                };
                (ch.len_utf8(), sound)
            }
        };
        out.push(sound.unwrap_or(ch));
        before = rest[..letters].chars().last();
        rest = &rest[letters..];
    }
    out
}

fn english(word: &str, strict: bool) -> Option<Kind> {
    let begins = |head: &str| word.starts_with(head);
    let holds = |root: &str| {
        if strict {
            begins(root)
        } else {
            word.contains(root)
        }
    };
    if has(lists::EN_PRIVATE_WORDS, word) {
        return Some(Kind::Private);
    }
    let is_rude = has(lists::EN_WORDS, word) || finds(lists::EN_ROOTS, word, holds);
    if is_rude || finds(lists::EN_HEADS, word, begins) {
        return Some(Kind::Rude);
    }
    finds(lists::EN_PRIVATE_ROOTS, word, holds).then_some(Kind::Private)
}

/// `with_private` — примерять ли слову мессенджеры, пароль и адрес.
fn russian(word: &str, strict: bool, with_private: bool) -> Option<Kind> {
    let begins = |head: &str| word.starts_with(head);
    if has(lists::RU_WORDS, word) {
        return Some(Kind::Rude);
    }
    if with_private && has(lists::RU_PRIVATE_WORDS, word) {
        return Some(Kind::Private);
    }
    let holds = |root: &str| !strict && word.contains(root);
    if finds(lists::RU_ROOTS, word, holds) || finds(lists::RU_HEADS, word, begins) {
        return Some(Kind::Rude);
    }
    if with_private && finds(lists::RU_PRIVATE_HEADS, word, begins) {
        return Some(Kind::Private);
    }
    let is_rude = bare(word).into_iter().any(|stem| {
        let begins = |head: &str| stem.starts_with(head);
        finds(lists::RU_STEMS, word, begins) || strict && finds(lists::RU_ROOTS, word, begins)
    });
    is_rude.then_some(Kind::Rude)
}

/// Слово и то, что останется без приставок. Снимаем их до двух, а остаток — не короче двух букв.
fn bare(word: &str) -> Vec<&str> {
    let mut stems = vec![word];
    let mut from = 0;
    for _ in 0..2 {
        let to = stems.len();
        for i in from..to {
            for prefix in lists::PREFIXES.split_whitespace() {
                let stem = stems[i].strip_prefix(prefix).unwrap_or_default();
                if stem.chars().nth(1).is_some() && !stems.contains(&stem) {
                    stems.push(stem);
                }
            }
        }
        from = to;
    }
    stems
}

// ------------------------------------------------------------------ Несколько слов

/// Слово по буквам и слогам: «х у й», «на ху й».
fn syllables(tokens: &[Token]) -> Vec<Span> {
    let mut spans = Vec::new();
    for (i, first) in tokens.iter().enumerate() {
        let (mut glued, mut last) = (String::new(), first);
        for next in tokens[i..].iter().take(SCRAPS) {
            if !next.is_scrap() || next.from.saturating_sub(last.to) > GAP {
                break;
            }
            glued += &next.word;
            last = next;
            if next.from > first.from {
                spans.extend(judge(&glued, true).map(|kind| first.with(last, kind)));
            }
        }
    }
    spans
}

fn is_number(word: &str) -> bool {
    word.chars().all(|ch| ch.is_ascii_digit()) || has(lists::NUMBERS, word)
}

fn phrases(list: &str, kind: Kind, tokens: &[Token]) -> Vec<Span> {
    let mut spans = Vec::new();
    for phrase in list.split('/') {
        for i in 0..tokens.len() {
            let last = phrase_end(phrase, &tokens[i..]);
            spans.extend(last.map(|last| tokens[i].with(last, kind)));
        }
    }
    spans
}

/// Последнее слово фразы, если текст с неё начинается.
fn phrase_end<'a>(phrase: &str, tokens: &'a [Token]) -> Option<&'a Token> {
    let mut rest = tokens.iter();
    let mut last = None;
    for want in phrase.split_whitespace() {
        let next = rest.next();
        if want == "$" {
            return last.filter(|_| next.is_none());
        }
        let word = &next?.word;
        let fits = match want.strip_suffix('*') {
            _ if want == "#" => is_number(word),
            Some(head) => word.starts_with(head),
            None => word == want,
        };
        last = next.filter(|_| fits);
        last?;
    }
    last
}

/// Телефон словами или по одной цифре: «восемь девять один шесть…».
fn number_runs(tokens: &[Token]) -> Vec<Span> {
    let runs = tokens.split(|token| !is_number(&token.word));
    let runs = runs.filter(|run| run.len() >= RUN);
    runs.map(|run| run[0].with(&run[run.len() - 1], Kind::Private))
        .collect()
}

// ------------------------------------------------------------------ Ссылки и телефоны

fn contacts(low: &[char]) -> Vec<Span> {
    let mut spans = Vec::new();
    for find in [link_end, site_end, phone_end] {
        let mut from = 0;
        while from < low.len() {
            let end = find(&low[from..]).map(|len| from + len);
            spans.extend(end.map(|to| Span {
                from,
                to,
                kind: Kind::Private,
            }));
            from = end.unwrap_or(from + 1);
        }
    }
    spans
}

fn begins(low: &[char], word: &str) -> bool {
    let mut rest = low.iter();
    word.chars().all(|ch| rest.next() == Some(&ch))
}

fn run(low: &[char], fits: impl Fn(char) -> bool) -> usize {
    low.iter().take_while(|&&ch| fits(ch)).count()
}

/// Где кончается ссылка, которая начинается прямо здесь: `https?://\S+`, `www\.\S+`.
fn link_end(low: &[char]) -> Option<usize> {
    let heads = ["https://", "http://", "www."];
    let head = heads.into_iter().find(|head| begins(low, head))?;
    let rest = run(&low[head.len()..], |ch| ch != ' ');
    (rest > 0).then_some(head.len() + rest)
}

/// Адрес сайта без `www`: «имя.ру».
fn site_end(low: &[char]) -> Option<usize> {
    let is_name = |ch: char| ch.is_ascii_digit() || matches!(ch, 'a'..='z' | 'а'..='я');
    let name = run(low, |ch| ch == '-' || is_name(ch));
    let rest = low.get(name + 1..)?;
    if !is_name(low[0]) || low[name] != '.' {
        return None;
    }
    let len = |zone: &str| zone.chars().count();
    let is_whole = |zone: &str| !rest.get(len(zone)).copied().is_some_and(is_name);
    let mut zones = lists::SITES.split_whitespace();
    let zone = zones.find(|zone| begins(rest, zone) && is_whole(zone))?;
    Some(name + 1 + len(zone))
}

/// Телефон: цифры слитно или через пробелы, скобки, точки и чёрточки, не больше двух подряд.
fn phone_end(low: &[char]) -> Option<usize> {
    let is_digit = |ch: char| ch.is_ascii_digit();
    let solid = run(low, is_digit);
    if solid >= SOLID {
        return Some(solid);
    }
    let mut end = usize::from(low[0] == '+');
    let mut digits = 0;
    while digits == 0 || end < low.len() {
        let gap = run(&low[end..], |ch| " -().".contains(ch));
        let most = if digits == 0 { 0 } else { 2 };
        if gap > most || !low.get(end + gap).copied().is_some_and(is_digit) {
            break;
        }
        (end, digits) = (end + gap + 1, digits + 1);
    }
    (digits >= SPACED).then_some(end)
}

// ------------------------------------------------------------------ Замена

/// Заменить куски кошачьими звуками. Те, что находят друг на друга, — одним.
fn cover(text: &str, mut spans: Vec<Span>) -> Clean {
    let letters: Vec<char> = text.chars().collect();
    let is_private = spans.iter().any(|span| span.kind == Kind::Private);
    spans.sort_by_key(|span| span.from);
    let mut out = String::new();
    let (mut at, mut hits) = (0, 0);
    for Span { from, to, .. } in spans {
        if from >= at {
            out.extend(&letters[at..from]);
            out += purr_at(letters.len(), hits);
            hits += 1;
        }
        at = at.max(to);
    }
    out.extend(&letters[at..]);
    Clean {
        text: out,
        hits,
        is_private,
    }
}
