//! Схема из чужих рук — код друга, тетрадь этого мира — в виде, который можно показать ребёнку (`SchemeBook.tame`).
//! Название, строка и шаги в ней — такой же свой текст игрока, как в чате, только живёт он в тетради неделями и виден
//! всем, кто сюда зайдёт.

use super::{pack_screen, store, unpack_screen, Part, Scheme, PAGES};
use crate::{
    catalog::Item,
    chat::clean,
    world::{is_decent, work::words::plural, Display},
};
use alloc::{collections::BTreeMap, format, string::String, vec::Vec};

/// Подписи клеток, которые ставит сама игра. Другой подписи у чужой схемы не видно: шесть знаков на клетку — это уже
/// письмо мимо фильтра.
const TAGS: [&str; 4] = ["ДА", "НЕ", "→", "×2"];
/// Режимы датчика и ноты пианино по порядку положений.
pub(crate) const SENSES: [&str; 7] = ["ДЕНЬ", "НОЧЬ", "ВРАГ", "ЯЩИК", "ЧУЖОЙ", "ПУСТО", "ГОНКА"];
pub(crate) const NOTES: [&str; 8] = ["ДО", "РЕ", "МИ", "ФА", "СОЛЬ", "ЛЯ", "СИ", "ДО"];
/// Названия, которые тетрадь даёт сама. У повтора ещё и номер.
pub(super) const MINE: &str = "Моя схема";
const FRIENDS: &str = "Схема друга";
const SIZED: &str = "Схема на ";
/// Шаги, которые она пишет в запомненную схему.
pub(crate) const STEPS: [&str; 3] = [
    "Нажимай на призраки — нужный блок встанет и настроится сам.",
    "Огоньку нужен уголь или солнце.",
    "Нажми, включи, наступи — и смотри, что будет.",
];

/// «7 блоков».
pub fn blocks(count: usize) -> String {
    let unit = plural(count as i64, ["блок", "блока", "блоков"]);
    format!("{count} {unit}")
}

/// Строка «что это» запомненной схемы.
pub(crate) fn auto_line(by: &str, count: usize) -> String {
    let blocks = blocks(count);
    match by {
        "" => format!("Схема: {blocks}."),
        _ => format!("Схема котика {by}: {blocks}."),
    }
}

/// От одной до стольких цифр.
fn is_number(text: &str, most: usize) -> bool {
    (1..=most).contains(&text.len()) && text.bytes().all(|digit| digit.is_ascii_digit())
}

/// «Моя схема 3», «Схема друга 2», «Схема на 7 блоков»: такие названия даёт тетрадь, а не игрок.
fn is_own_title(title: &str) -> bool {
    let named = || {
        [MINE, FRIENDS]
            .iter()
            .find_map(|name| title.strip_prefix(name))
    };
    let sized = || {
        let (count, tail) = title.strip_prefix(SIZED)?.split_once(" блок")?;
        let tail = tail
            .strip_prefix("ов")
            .or(tail.strip_prefix('а'))
            .unwrap_or(tail);
        is_number(count, 2).then_some(tail)
    };
    let Some(tail) = named().or_else(sized) else {
        return false;
    };
    tail.is_empty()
        || tail
            .strip_prefix(' ')
            .is_some_and(|number| is_number(number, 3))
}

/// Название там, где своего текста не показывают: слова тетради остаются, а от слов игрока — только сколько в схеме
/// блоков.
pub fn plain_title(title: &str, count: usize) -> String {
    if is_own_title(title) || PAGES.iter().any(|page| page.title == title) {
        title.into()
    } else {
        sized(count)
    }
}

fn sized(count: usize) -> String {
    format!("{SIZED}{}", blocks(count))
}

/// Ставит ли такую подпись сама игра (`GhostPlan.label_ok`).
fn is_tag(tag: &str) -> bool {
    if tag.is_empty()
        || [&TAGS[..], &SENSES, &NOTES]
            .iter()
            .any(|known| known.contains(&tag))
    {
        return true;
    }
    // Порог нейрона, основание счётчика, секунды задержки и мигалки.
    if let Some(threshold) = tag.strip_prefix('≥') {
        return is_number(threshold, 2);
    }
    if let Some(base) = tag.strip_prefix("осн.") {
        let base = base.strip_prefix(' ').unwrap_or(base);
        return base.is_empty() || is_number(base, 2);
    }
    let Some(seconds) = tag.strip_suffix(" с") else {
        return false;
    };
    let (whole, part) = seconds.split_once(',').unwrap_or((seconds, "0"));
    is_number(whole, 2) && is_number(part, 1)
}

/// Экраны схемы: грубые слова, а где своего текста нет — и любые буквы с них уходят, рисунки остаются
/// (`LightScreen.tame_cells`).
fn tame_screens(parts: &mut [Part], free: bool) {
    let shown = |part: &Part| {
        let (dots, ..) = unpack_screen(part.dir, part.mode)?;
        Display::letter_of(dots)
    };
    let mut places: BTreeMap<(i32, i32), usize> = BTreeMap::new();
    for (i, part) in parts.iter().enumerate() {
        if part.item == Item::SCREEN {
            places.insert((part.y, part.x), i);
        }
    }
    let mut rows: Vec<String> = Vec::new();
    let mut last: Option<(i32, i32)> = None;
    for (&(y, x), &i) in &places {
        match last {
            Some((row, column)) if row == y => {
                if let Some(words) = rows.last_mut().filter(|_| x > column + 1) {
                    words.push(' ');
                }
            }
            _ => rows.push(String::new()),
        }
        last = Some((y, x));
        if let Some(words) = rows.last_mut() {
            words.push(shown(&parts[i]).unwrap_or(' '));
        }
    }
    let is_fine = is_decent(&rows);
    if free && is_fine {
        return;
    }
    for i in places.into_values() {
        let part = &mut parts[i];
        let Some((dots, color, abc)) = unpack_screen(part.dir, part.mode) else {
            continue;
        };
        let letter = Display::letter_of(dots);
        if letter.is_some_and(|letter| letter.is_alphabetic() || !is_fine) {
            (part.dir, part.mode) = pack_screen([0; 8], color, abc);
        }
    }
}

impl Scheme {
    /// Писали ли её слова мы, а не игрок.
    fn is_page(&self) -> bool {
        let same = |page: &super::Page| {
            page.title == self.title && page.line == self.line && self.steps == page.steps
        };
        PAGES.iter().any(same)
    }

    /// `free` — можно ли здесь свой текст. Нельзя — остаются слова, которые пишет сама тетрадь. Повторный вызов
    /// ничего не меняет.
    pub fn tamed(mut self, free: bool) -> Self {
        for part in &mut self.parts {
            if !is_tag(&part.tag) {
                part.tag.clear();
            }
        }
        tame_screens(&mut self.parts, free);
        self.by = clean(&self.by, store::NICK).text;
        if self.is_page() {
            return self;
        }
        let count = self.parts.len();
        if !free {
            if !is_own_title(&self.title) {
                self.title = sized(count);
            }
            self.line = auto_line(&self.by, count);
            self.steps = STEPS.map(String::from).into();
            return self;
        }
        self.title = clean(&self.title, store::TITLE).text;
        if self.title.is_empty() {
            self.title = store::UNTITLED.into();
        }
        self.line = clean(&self.line, store::LINE).text;
        let steps = self.steps.iter().map(|step| clean(step, store::LINE).text);
        self.steps = steps.filter(|step| !step.is_empty()).collect();
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_book_knows_its_own_titles_and_tags() {
        let own = "Моя схема 3|Схема друга|Схема друга 12|Схема на 1 блок|Схема на 12 блоков 3";
        assert!(own.split('|').all(is_own_title));
        let foreign = "Схема|Моя схема три|Моя схема 1234|Схема на блоков|Схема на 123 блока";
        assert!(!foreign.split('|').any(is_own_title));
        assert!("|ДА|СОЛЬ|≥12|0,5 с|2 с|осн. 16|осн.|×2"
            .split('|')
            .all(is_tag));
        assert!(!"ПИШИ|≥123|0,55 с|,5 с|осн. х|с|да".split('|').any(is_tag));
    }

    #[test]
    fn a_friend_title_is_hidden_where_chat_has_only_phrases() {
        assert_eq!(plain_title("Кодовый замок", 9), "Кодовый замок");
        assert_eq!(plain_title("Моя схема 3", 9), "Моя схема 3");
        assert_eq!(plain_title("Замок Мурзика", 1), "Схема на 1 блок");
    }
}
