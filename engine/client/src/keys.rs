//! Подписи клавиш. Слова игры написаны для обычных клавиш и мыши, а игрок видит то, что у него под
//! лапами: играет геймпадом — его кнопки (`GamePad.relabel`), переставил действие на другую
//! клавишу — её (`KeyMap.relabel`).
use crate::{screen::Device, tr::Lang};
use mur_glitch_core::keymap::{Keymap, SHIFT};

/// Слова клавиатуры и мыши и как то же сказать пальцу (`HUD.TOUCH_NOTE_WORDS`). Длинное раньше.
const TOUCH: [(&str, &str); 35] = [
    (
        "Посади семечко (ПКМ)",
        "Посади семечко: возьми его в лапу и тапни по траве",
    ),
    ("Ешь (ПКМ)", "Ешь: возьми в лапу и тапни"),
    ("съешь правой кнопкой", "съешь: тапни"),
    (
        "нажми пробел ещё раз — полетишь. W — вверх, S — пике",
        "нажми «прыжок» ещё раз — полетишь. Джойстик вверх — выше, вниз — пике",
    ),
    ("Пробел в воздухе", "«Прыжок» в воздухе"),
    ("пробел — выпрыгнуть", "«прыжок» — выпрыгнуть"),
    ("Пробел — выпрыгнуть", "«Прыжок» — выпрыгнуть"),
    ("ПКМ гондолой у опоры", "тапни гондолой по опоре"),
    ("ПКМ ею у опоры", "тапни ею по опоре"),
    (" (F9 — загрузить)", ""),
    ("(J → «Тетрадь схем»", "(«журнал» → «Схемы»"),
    ("(J → «Письма»", "(«журнал» → «Письма»"),
    ("(J → ", "(«журнал» → "),
    (" (J)", " — кнопка «журнал»"),
    ("Открой рюкзак (Tab)", "Открой рюкзак"),
    ("Импульс (Q)", "Кнопка «импульс»"),
    ("клавишей X", "кнопкой «забрать»"),
    ("держи W", "веди джойстик вверх"),
    (
        "держи пробел — выше, S — катится",
        "держи «прыжок» — выше, джойстик вниз — катится",
    ),
    ("S — отцепиться", "Джойстик вниз — отцепиться"),
    ("выше, S — сесть", "выше, джойстик вниз — сесть"),
    ("наведи на опору", "тапни по опоре"),
    ("наведи на воду", "тапни по воде"),
    ("Щёлкай по ней", "Тапай по ней"),
    ("Держи левую кнопку мыши на снегу", "Держи палец на снегу"),
    ("Держи левую кнопку мыши на камнях", "Держи палец на камнях"),
    (
        "Держи левую кнопку мыши на земле под лапами",
        "Держи палец на земле под лапами",
    ),
    ("Щёлкни по зеркалу правой кнопкой мыши", "Тапни зеркало"),
    (
        "Щёлкай по горелке правой кнопкой мыши",
        "Тапай горелку в режиме «строить»",
    ),
    (
        "(ПКМ поворачивает)",
        "(поворачивает тап в режиме «строить»)",
    ),
    ("ПКМ по мигалке", "Тап по мигалке в режиме «строить»"),
    ("ПКМ по пианино", "Тап в режиме «строить» по пианино"),
    ("(ПКМ — куда)", "(куда — тап в режиме «строить»)"),
    ("к двери (ПКМ)", "к двери (тап в режиме «строить»)"),
    ("(пауза → «Навыки котика»)", "(«меню» → «Навыки»)"),
];

/// Чем играют и куда игрок переставил клавиши.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Labels {
    pub device: Device,
    pub keys: Keymap,
}

fn is_russian(words: &str) -> bool {
    words
        .chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Каждое слово-клавиша строки, как его назовёт `name`. Остальное — как есть.
fn relabel<'a>(words: &'a str, mut name: impl FnMut(&'a str) -> Option<&'static str>) -> String {
    let is_key = |ch: char| ch.is_alphanumeric() || ch == '+';
    let mut line = String::new();
    let mut rest = words;
    while !rest.is_empty() {
        let skipped = rest.find(is_key).unwrap_or(rest.len());
        line.push_str(&rest[..skipped]);
        rest = &rest[skipped..];
        let word = rest.find(|ch| !is_key(ch)).unwrap_or(rest.len());
        line.push_str(name(&rest[..word]).unwrap_or(&rest[..word]));
        rest = &rest[word..];
    }
    line
}

/// `from` целым словом заменить на `to`: «click» в «right click», но не в «clicking».
fn replace_word(line: &str, from: &str, to: &str) -> String {
    let is_part = |ch: char| ch.is_alphanumeric() || ch == '+';
    let mut out = String::with_capacity(line.len());
    let mut rest = line;
    while let Some(at) = rest.find(from) {
        let before = rest[..at]
            .chars()
            .next_back()
            .or_else(|| out.chars().next_back());
        let after = rest[at + from.len()..].chars().next();
        out.push_str(&rest[..at]);
        let is_word = !before.is_some_and(is_part) && !after.is_some_and(is_part);
        out.push_str(if is_word { to } else { from });
        rest = &rest[at + from.len()..];
    }
    out + rest
}

/// Кнопка геймпада вместо этой клавиши. У остальных клавиш кнопки нет, их подпись остаётся.
fn button(key: &str) -> Option<&'static str> {
    Some(match key {
        "E" => "X",
        "X" => "R3",
        "Q" => "B",
        "W" => "↑",
        "S" => "↓",
        "A" => "←",
        "D" => "→",
        "M" | "J" => "Start",
        "пробел" | "Пробел" | "Enter" => "A",
        "ЛКМ" => "RT",
        "ПКМ" => "LT",
        "Shift+ЛКМ" => "Y",
        // Отозваться на перекличку. Зовут на неё с паузы.
        "G" => "Back",
        _ => return None,
    })
}

/// Как подписана клавиша, которую можно занять.
pub(crate) fn name(key: u8) -> &'static str {
    const LETTERS: &str = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    match key {
        SHIFT => "Shift",
        b'A'..=b'Z' => &LETTERS[usize::from(key - b'A')..][..1],
        _ => "Пробел",
    }
}

/// Клавиша, на которой действие теперь. `None` — его не двигали.
fn moved(key: &str, keys: &Keymap) -> Option<&'static str> {
    let usual = match (key, key.as_bytes()) {
        ("пробел" | "Пробел", _) => b' ',
        ("Shift", _) => SHIFT,
        (_, &[letter @ b'A'..=b'Z']) => letter,
        _ => return None,
    };
    let now = keys.physical(usual);
    (now != usual).then(|| name(now))
}

impl Labels {
    fn swap(&self, key: &str) -> Option<&'static str> {
        match self.device {
            Device::Gamepad => button(key),
            Device::Keys => moved(key, &self.keys),
            Device::Touch => None,
        }
    }

    /// Клавиша, как её назвать сейчас.
    pub fn key(&self, usual: &'static str) -> &'static str {
        self.swap(usual).unwrap_or(usual)
    }

    /// Строка с нынешними подписями. Латинские E, X или Q в русских словах — всегда клавиши.
    pub fn line(&self, words: &str) -> String {
        if self.device == Device::Touch {
            // Остальные клавиши на экране подписаны теми же буквами или их там нет.
            let known = TOUCH.iter().filter(|(key, _)| words.contains(key));
            return known.fold(words.into(), |line, (key, tap)| line.replace(key, tap));
        }
        relabel(words, |word| self.swap(word))
    }

    /// То же для перевода `shown` русской строки `said`. Клавиша в переводе — только то, что было клавишей
    /// и по-русски: по-английски «A» бывает словом, а по-португальски «E» значит «и».
    pub fn line_in(&self, lang: Lang, said: &str, shown: &str) -> String {
        if self.device == Device::Touch {
            let known = TOUCH.iter().filter(|(key, _)| said.contains(key));
            let known = known.map(|&(key, tap)| (lang.text(key), lang.text(tap)));
            // Слова пальца, которых ещё нет в словаре, остаются клавиатурными.
            let known = known.filter(|(key, tap)| !is_russian(key) && !is_russian(tap));
            return known.fold(shown.into(), |line, (key, tap)| line.replace(key, tap));
        }
        let mut keys = Vec::new();
        relabel(said, |word| {
            keys.extend(self.swap(word).map(|_| word));
            None
        });
        let space = ["пробел", "Пробел"]
            .into_iter()
            .find(|space| keys.contains(space));
        // Мышь перевод называет по-своему: «click», «right click». Такое название меняем на кнопку
        // целиком, длинное раньше. Пробел узнаётся ниже.
        let mut aliases: Vec<_> = keys
            .iter()
            .filter(|key| !matches!(**key, "пробел" | "Пробел"))
            .filter_map(|&key| {
                let alias = lang.text(key);
                (alias != key && !is_russian(alias)).then_some((alias, self.swap(key)?))
            })
            .collect();
        aliases.sort_by_key(|(alias, _)| std::cmp::Reverse(alias.len()));
        let shown = aliases
            .iter()
            .fold(shown.to_owned(), |line, (alias, button)| {
                replace_word(&line, alias, button)
            });
        relabel(&shown, |word| {
            if keys.iter().any(|key| *key == word) {
                return self.swap(word);
            }
            let is_space = |key| lang.text(key).eq_ignore_ascii_case(word);
            space
                .filter(|_| is_space("пробел") || is_space("Пробел"))
                .and_then(|space| self.swap(space))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::{godot::ConfigFile, profile::Profile};

    fn labels(device: Device, keys: &str) -> Labels {
        let text = format!("[access]\nkeys={keys}\n");
        let keys = Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap()).keys;
        Labels { device, keys }
    }

    #[test]
    fn a_translated_mouse_word_becomes_a_gamepad_button() {
        let english = Lang::from_code("en");
        let pad = labels(Device::Gamepad, "{}");
        let said = "E - потрясти: Яблоня · ЛКМ - срубить";
        let shown = pad.line_in(english, said, "E - shake: Apple tree · click - chop");
        assert_eq!(shown, "X - shake: Apple tree · RT - chop");
        let said = "ЛКМ - взять. ПКМ - половину. Shift+ЛКМ - переложить";
        let shown = "click - take. right click - half. Shift+click - move. Clicking";
        assert_eq!(
            pad.line_in(english, said, shown),
            "RT - take. LT - half. Y - move. Clicking"
        );
        // Клавиатуре слова мыши не меняют.
        let keys = labels(Device::Keys, "{}");
        assert_eq!(keys.line_in(english, said, shown), shown);
    }

    /// Слова для пальца есть на каждом языке, иначе на телефоне осталась бы клавиатура.
    #[test]
    fn every_word_for_a_finger_has_a_translation() {
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for words in TOUCH.into_iter().flat_map(|(key, tap)| [key, tap]) {
                assert!(!is_russian(lang.text(words)), "{code}: {words}");
            }
        }
        let touch = labels(Device::Touch, "{}");
        let said = "Схема — в тетради схем (J → «Тетрадь схем»).";
        let shown = "The blueprint is in the notebook (J → “Blueprint notebook”).";
        assert_eq!(
            touch.line_in(Lang::from_code("en"), said, shown),
            "The blueprint is in the notebook (“journal” → “Blueprints”)."
        );
    }

    #[test]
    fn a_gamepad_reads_its_own_buttons_and_nothing_else_changes() {
        let words = "Сундук. E - открыть, X - забрать";
        assert_eq!(labels(Device::Keys, "{}").line(words), words);
        let pad = labels(Device::Gamepad, "{}");
        assert_eq!(pad.line(words), "Сундук. X - открыть, R3 - забрать");
        assert_eq!(
            pad.line("W и S - лезть по лиане, пробел - спрыгнуть"),
            "↑ и ↓ - лезть по лиане, A - спрыгнуть"
        );
        assert_eq!(
            pad.line("Shift+ЛКМ - переложить. ПКМ - одну. Сигнал ×2"),
            "Y - переложить. LT - одну. Сигнал ×2"
        );
    }

    #[test]
    fn moved_keys_are_named_at_once_and_only_on_the_keyboard() {
        // E и X поменялись местами, прыжок ушёл на Shift, а бег — на пробел.
        let swapped = r#"{"use": 88, "take": 69, "jump": 4194325, "run": 32}"#;
        let keys = labels(Device::Keys, swapped);
        assert_eq!(
            keys.line("Сундук. E - открыть, X - забрать"),
            "Сундук. X - открыть, E - забрать"
        );
        assert_eq!(keys.line("Пробел - выпрыгнуть"), "Shift - выпрыгнуть");
        let click = "Shift+ЛКМ - переложить";
        assert_eq!(keys.line(click), click, "стопки кладёт сам Shift, а не бег");
        assert_eq!([keys.key("E"), keys.key("W")], ["X", "W"]);
        let touch = labels(Device::Touch, swapped);
        assert_eq!(touch.line("Маяк. E - прожектор"), "Маяк. E - прожектор");
        let page = "Письмо из Снега: кусочек 1 из 3";
        assert_eq!(
            touch.line(&format!("{page} (J)")),
            format!("{page} — кнопка «журнал»")
        );
        let pad = labels(Device::Gamepad, "{}");
        assert_eq!(pad.line(&format!("{page} (J)")), format!("{page} (Start)"));
        assert_eq!(
            touch.line("Хлеб готов! Ешь (ПКМ) или угости друзей."),
            "Хлеб готов! Ешь: возьми в лапу и тапни или угости друзей."
        );
        assert_eq!(
            touch.line("Схема — в тетради схем (J → «Тетрадь схем»)."),
            "Схема — в тетради схем («журнал» → «Схемы»)."
        );
    }
}
