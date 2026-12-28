//! «Мои схемы»: их котик запомнил сам или получил от друга кодом. Лежат они в профиле и ходят с ним из мира в мир.

use super::{
    store::{cut, TITLE},
    tame, Scheme,
};
use crate::chat::clean;
use alloc::{format, string::String, vec::Vec};

/// Своих схем в тетради не больше стольких.
pub const MINE: usize = 40;

/// Что стало со схемой друга.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Kept {
    /// Легла под этим номером.
    New(usize),
    /// Такая здесь уже есть.
    Known(usize),
    /// Место кончилось.
    Full,
}

/// Название с номером. Номер виден и у самого длинного.
fn numbered(base: &str, number: usize) -> String {
    let number = format!(" {number}");
    cut(base, TITLE - number.len()) + &number
}

/// Запомнить схему, которую котик собрал сам. Сверх нормы уходит самая старая. Ответ — номер новой.
pub fn remember(mine: &mut Vec<Scheme>, scheme: Scheme) -> usize {
    let is_taken = |title: &String| mine.iter().any(|other| other.title == *title);
    let titles = (mine.len() + 1..).map(|number| numbered(tame::MINE, number));
    let title = titles.skip_while(is_taken).next().unwrap_or_default();
    mine.push(Scheme { title, ..scheme });
    mine.drain(..mine.len().saturating_sub(MINE));
    mine.len() - 1
}

/// Положить схему друга (`SchemeBook.paste_code`). Другая с тем же названием получает номер.
pub fn put(mine: &mut Vec<Scheme>, mut scheme: Scheme) -> Kept {
    let base = scheme.title.clone();
    for number in 2.. {
        let known = mine.iter().position(|other| other.title == scheme.title);
        match known {
            Some(i) if mine[i].parts == scheme.parts => return Kept::Known(i),
            Some(_) => scheme.title = numbered(&base, number),
            None => break,
        }
    }
    if mine.len() >= MINE {
        return Kept::Full;
    }
    mine.push(scheme);
    Kept::New(mine.len() - 1)
}

impl Scheme {
    /// Назвать по-своему. Название уйдёт другу и в тетрадь мира, поэтому проходит фильтр чата. `false` — осталось
    /// прежнее.
    pub fn rename(&mut self, name: &str) -> bool {
        let name = clean(name, TITLE).text;
        let name = name.trim();
        let is_new = !name.is_empty() && name != self.title;
        if is_new {
            self.title = name.into();
        }
        is_new
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scheme::PAGES;

    fn titled(page: usize, title: &str) -> Scheme {
        Scheme {
            title: title.into(),
            ..PAGES[page].scheme()
        }
    }

    #[test]
    fn a_friend_scheme_with_a_taken_title_gets_a_number() {
        let mut mine = Vec::new();
        assert_eq!(put(&mut mine, titled(0, "Дверь")), Kept::New(0));
        assert_eq!(put(&mut mine, titled(1, "Дверь")), Kept::New(1));
        assert_eq!(put(&mut mine, titled(2, "Дверь")), Kept::New(2));
        assert_eq!(put(&mut mine, titled(1, "Дверь")), Kept::Known(1));
        let titles: Vec<_> = mine.iter().map(|scheme| scheme.title.as_str()).collect();
        assert_eq!(titles, ["Дверь", "Дверь 2", "Дверь 3"]);
    }

    #[test]
    fn the_longest_title_has_room_for_the_number() {
        let long = "ы".repeat(TITLE);
        let mut mine = Vec::from([titled(0, &long)]);
        assert_eq!(put(&mut mine, titled(1, &long)), Kept::New(1));
        assert_eq!(mine[1].title, "ы".repeat(TITLE - 2) + " 2");
    }

    #[test]
    fn a_full_book_drops_the_oldest_own_scheme_but_refuses_a_friend_one() {
        let mut mine = Vec::new();
        for number in 1..=MINE {
            assert_eq!(remember(&mut mine, titled(0, "")), number - 1);
        }
        assert_eq!(put(&mut mine, titled(1, "Дверь")), Kept::Full);
        assert_eq!(remember(&mut mine, titled(1, "")), MINE - 1);
        assert_eq!((mine.len(), mine[0].title.as_str()), (MINE, "Моя схема 2"));
        assert_eq!(mine[MINE - 1].title, "Моя схема 41");
    }

    #[test]
    fn a_freed_number_is_not_given_twice() {
        let mut mine = Vec::new();
        for _ in 0..3 {
            remember(&mut mine, titled(0, ""));
        }
        mine.remove(0);
        remember(&mut mine, titled(0, ""));
        assert_eq!(mine[2].title, "Моя схема 4");
    }

    #[test]
    fn a_new_name_is_kept_and_an_empty_or_rude_one_is_not() {
        let mut scheme = titled(0, "Моя схема 1");
        assert!(scheme.rename("  Замок Мурзика "));
        assert_eq!(scheme.title, "Замок Мурзика");
        assert!(!scheme.rename("   ") && !scheme.rename("Замок Мурзика"));
        assert!(scheme.rename("звони +7 912 345 67 89"));
        assert!(!scheme.title.contains("912"), "{}", scheme.title);
    }
}
