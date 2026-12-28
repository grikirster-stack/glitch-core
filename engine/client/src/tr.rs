//! Перевод принадлежит окну, а не миру. Словарю передают ключ игры до подстановки имён и чисел;
//! введённое игроком слово (даже «Назад») само по себе не ключ. Нет перевода — остаётся русский.
use mur_glitch_core::godot::Variant;
use std::{collections::HashMap, sync::OnceLock};

include!(concat!(env!("OUT_DIR"), "/lexicon.rs"));

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub(crate) struct Lang(usize);

type Column = HashMap<&'static str, &'static str>;
static TABLES: [OnceLock<Column>; COLUMNS.len()] = [const { OnceLock::new() }; COLUMNS.len()];

impl Lang {
    pub fn from_code(code: &str) -> Self {
        Self(COLUMNS.iter().position(|(id, _)| *id == code).unwrap_or(0))
    }

    pub fn code(self) -> &'static str {
        COLUMNS[self.0].0
    }

    pub fn next(self) -> Self {
        Self((self.0 + 1) % COLUMNS.len())
    }

    pub fn name(self) -> &'static str {
        if self.0 == 0 {
            return "Русский";
        }
        static META: OnceLock<Variant> = OnceLock::new();
        let meta = META.get_or_init(|| {
            Variant::from_json(include_str!("../../../i18n/languages.json")).unwrap()
        });
        meta.get(self.code())
            .map_or(self.code(), |info| info.text("name", self.code()))
    }

    /// На русском таблица вообще не строится. Для другого языка только один раз, в том числе если открыто два окна.
    pub fn text<'a>(self, key: &'a str) -> &'a str {
        if self.0 == 0 || key.is_empty() {
            return key;
        }
        let words = TABLES[self.0].get_or_init(|| {
            COLUMNS[0]
                .1
                .split('\0')
                .zip(COLUMNS[self.0].1.split('\0'))
                .filter(|(_, value)| !value.is_empty())
                .collect()
        });
        words.get(key).copied().unwrap_or(key)
    }

    /// Именованные вставки можно переставить при переводе. Вставленное второй раз не разбираем.
    pub fn fill(self, key: &str, args: &[(&str, &str)]) -> String {
        let mut rest = self.text(key);
        let mut out = String::with_capacity(rest.len());
        while let Some((head, after)) = rest.split_once('{') {
            let Some((name, tail)) = after.split_once('}') else {
                break;
            };
            out += head;
            if let Some((_, value)) = args.iter().find(|(field, _)| *field == name) {
                out += value;
            } else {
                out += "{";
                out += name;
                out += "}";
            }
            rest = tail;
        }
        out + rest
    }

    /// Первая буква строчная, как посреди фразы: «E - поговори…». По-турецки у I и İ свои строчные.
    pub fn lower_first(self, text: &str) -> String {
        let mut letters = text.chars();
        let Some(first) = letters.next() else {
            return String::new();
        };
        let low = match (self.code(), first) {
            ("tr", 'I') => "ı".into(),
            ("tr", 'İ') => "i".into(),
            _ => first.to_lowercase().collect::<String>(),
        };
        low + letters.as_str()
    }

    /// Вся строка заглавными по правилам языка: для надписей в мире, которые сами регистр не знают.
    pub fn shout(self, text: &str) -> String {
        text.chars().flat_map(|letter| self.upper(letter)).collect()
    }

    /// Заглавная буква так, как её пишут на этом языке: по-турецки у «i» точка остаётся.
    pub fn upper(self, c: char) -> std::char::ToUppercase {
        (if c == 'i' && self.code() == "tr" {
            'İ'
        } else {
            c
        })
        .to_uppercase()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::text;
    use std::collections::BTreeSet;

    #[test]
    fn russian_is_the_key_and_other_languages_find_their_words() {
        let english = Lang::from_code("en");
        assert_eq!(Lang::default().text("Как тебя зовут?"), "Как тебя зовут?");
        assert_eq!(english.text("Как тебя зовут?"), "What's your name?");
        assert_eq!(english.text("Такой строки нет"), "Такой строки нет");
        assert_eq!(
            english.fill("Играть: глава {n}", &[("n", "2")]),
            "Play: chapter 2"
        );
        // Переводчик переставил вставки местами, а значения остались при своих именах.
        let date = english.fill("{day} {month}", &[("day", "28"), ("month", "December")]);
        assert_eq!(date, "December 28");
        assert_eq!(Lang::from_code("xx"), Lang::default());
    }

    #[test]
    fn languages_come_round_and_name_themselves() {
        let mut lang = Lang::default();
        let mut names = Vec::new();
        for _ in 0..COLUMNS.len() {
            names.push(lang.name());
            lang = lang.next();
        }
        assert_eq!(lang, Lang::default());
        let all = [
            "Русский",
            "English",
            "Español",
            "Português (Brasil)",
            "Bahasa Indonesia",
            "Türkçe",
        ];
        assert_eq!(names, all);
    }

    #[test]
    fn a_turkish_capital_i_keeps_its_dot() {
        let upper = |code: &str, words: &str| -> String {
            let lang = Lang::from_code(code);
            words
                .chars()
                .flat_map(|letter| lang.upper(letter))
                .collect()
        };
        assert_eq!(upper("tr", "istek ılık"), "İSTEK ILIK");
        assert_eq!(upper("en", "istek"), "ISTEK");
    }

    #[test]
    fn every_letter_of_every_translation_can_be_drawn() {
        for (i, (code, column)) in COLUMNS.iter().enumerate().skip(1) {
            let lang = Lang(i);
            let mut missing = BTreeSet::new();
            for words in column.split('\0') {
                for letter in words.chars().filter(|letter| letter.is_alphabetic()) {
                    if !lang.upper(letter).all(text::knows) {
                        missing.insert(letter);
                    }
                }
            }
            assert!(missing.is_empty(), "{code}: {missing:?}");
        }
    }

    #[test]
    fn short_menu_words_keep_the_same_slots() {
        fn slots(words: &str) -> Vec<&str> {
            let names = words
                .split('{')
                .skip(1)
                .filter_map(|part| part.split_once('}'));
            let mut names: Vec<_> = names.map(|(name, _)| name).collect();
            names.sort_unstable();
            names
        }
        let table = include_str!("../i18n/menu.tsv");
        let rows = table
            .lines()
            .filter(|line| !line.is_empty() && !line.starts_with('#'));
        for line in rows.skip(1) {
            let cells: Vec<_> = line.split('\t').collect();
            assert_eq!(cells.len(), COLUMNS.len(), "{line}");
            for words in cells[1..].iter().filter(|words| !words.is_empty()) {
                assert_eq!(slots(words), slots(cells[0]), "{line}");
            }
        }
    }
}
