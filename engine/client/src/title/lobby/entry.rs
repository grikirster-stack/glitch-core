//! «Войти по коду»: крупные клавиши с одними только знаками кода. Адрес числами или именем набирают здесь же,
//! на соседней раскладке.
use super::{shade, tell, Spot, BORDER, GOLD, LIGHT, MINT, TEXT};
use crate::{
    render::Canvas,
    text,
    title::{centered, panel, Rect},
};
use mur_glitch_net::{own_address, Invite, Place};

/// Клавиша, шаг до соседней и верх первого ряда.
const KEY: (i32, i32) = (60, 38);
const PITCH: (i32, i32) = (66, 42);
const TOP: i32 = 124;
/// Раскладка адреса: числа, точка и двоеточие перед портом.
const DIGITS: [&str; 4] = ["123", "456", "789", ".0:"];
const FIELD: Rect = (90, 74, 460, 38);
/// Имя с портом длиннее не бывает.
const LONGEST: usize = 260;
/// Русские клавиши и латинские на тех же местах: раскладку ради кода не переключают.
const RUSSIAN: &str = "ЙЦУКЕНГШЩЗФЫВАПРОЛДЯЧСМИТЬБЮ";
const LATIN: &[u8] = b"QWERTYUIOPASDFGHJKLZXCVBNM,.";

/// Что набрали.
#[derive(Debug, PartialEq)]
pub(super) struct Entry {
    pub text: String,
    /// Адрес это или код.
    pub is_address: bool,
    /// Адрес сервера из «Наших миров»: порт сервера, другая подсказка и без кода.
    pub server: bool,
}

impl Entry {
    pub fn code() -> Self {
        Self {
            text: String::new(),
            is_address: false,
            server: false,
        }
    }

    pub fn server() -> Self {
        Self {
            text: String::new(),
            is_address: true,
            server: true,
        }
    }

    /// Адрес, у которого играли в прошлый раз, или начало домашнего: дома отличается только последнее число.
    pub fn address(recent: Option<&String>) -> Self {
        let home = || {
            let own = own_address()?.to_string();
            Some(own.rsplit_once('.')?.0.to_owned() + ".")
        };
        Self {
            text: recent.cloned().or_else(home).unwrap_or_default(),
            is_address: true,
            server: false,
        }
    }

    /// Найти код или адрес в том, что скопировали.
    pub fn find(text: &str) -> Option<Self> {
        let code = Invite::find(text).map(|invite| (invite.code(), false));
        let address = || Place::find(text).map(|address| (address, true));
        let (text, is_address) = code.or_else(address)?;
        Some(Self {
            text,
            is_address,
            server: false,
        })
    }

    /// Куда стучаться и с каким ключом.
    pub fn road(&self) -> Option<(Place, u32)> {
        if self.is_address {
            return Some((Place::read(&self.text)?, 0));
        }
        let invite = Invite::find(&self.text)?;
        Some((Place::At(invite.address()), invite.key))
    }

    /// Можно ли жать «Войти»: код сошёлся или адрес сервера разобран.
    pub fn is_ready(&self) -> bool {
        if self.server {
            return super::worlds_list::server_address(&self.text).is_some();
        }
        self.is_done()
    }

    /// Набран ли весь код и сошёлся ли он.
    pub fn is_done(&self) -> bool {
        !self.is_address && self.road().is_some()
    }

    /// Что сказать над строкой.
    fn hint(&self) -> (&'static str, u32) {
        if self.server {
            (
                "Адрес сервера: имя или IP, порт 24642 можно не писать",
                LIGHT,
            )
        } else if self.is_address {
            ("Адрес друг видит в паузе своего мира", LIGHT)
        } else if self.text.len() < Invite::LENGTH {
            ("Код у друга: пауза, «Друзья», «Друг в другом доме»", LIGHT)
        } else if self.is_done() {
            ("Код верный. Жми «Войти»", MINT)
        } else {
            ("В коде ошибка. Сверь его с другом", GOLD)
        }
    }

    /// Знак с клавиатуры, настоящей или экранной. В ответе — почему он не подошёл.
    pub fn push(&mut self, letter: char) -> Result<(), String> {
        let big = letter.to_uppercase().next().unwrap_or(letter);
        let place = RUSSIAN.chars().position(|key| key == big);
        let big = place.map_or(big, |i| LATIN[i].into());
        if self.is_address {
            // Запятая стоит на цифровых клавишах вместо точки.
            let sign = big.to_ascii_lowercase();
            let sign = if sign == ',' { '.' } else { sign };
            let fits = sign.is_ascii_alphanumeric() || ".:-/".contains(sign);
            if fits && self.text.len() < LONGEST {
                self.text.push(sign);
            }
        } else if Invite::KEYS.iter().any(|row| row.contains(big)) {
            if self.text.len() < Invite::LENGTH {
                self.text.push(big);
            }
        } else if big.is_alphanumeric() {
            return Err(format!("В коде не бывает «{big}». Сверь его с другом"));
        }
        Ok(())
    }

    /// Клавиши и их места. В последнем столбце служебные.
    pub fn spots(&self) -> Vec<(Spot, Rect, &'static str)> {
        let (rows, last, other) = if self.is_address {
            (DIGITS, 3, "Код")
        } else {
            (Invite::KEYS, 6, "Адрес")
        };
        let service = [
            Some((Spot::Erase, "Стереть")),
            Some((Spot::Paste, "Вставить")),
            // Сюда заходит ряд кода из семи букв.
            None,
            Some((Spot::Switch, other)),
        ];
        let left = 320 - (last * PITCH.0 + KEY.0) / 2;
        let place = |column: i32, row: i32| {
            let (x, y) = (left + column * PITCH.0, TOP + row * PITCH.1);
            (x, y, KEY.0, KEY.1)
        };
        let mut spots = Vec::new();
        for (row, (letters, key)) in (0..).zip(rows.into_iter().zip(service)) {
            let letters = (0..).zip(letters.chars());
            spots.extend(letters.map(|(i, letter)| (Spot::Sign(letter), place(i, row), "")));
            spots.extend(key.map(|(spot, label)| (spot, place(last, row), label)));
        }
        spots
    }

    /// Строка, в которой набирают, и слова над ней.
    pub fn draw(&self, c: &mut Canvas<'_>, told: &str) {
        let (hint, ink) = match told {
            "" => self.hint(),
            told => (told, GOLD),
        };
        let lang = c.lang;
        tell(c, 51, &lang.shown(hint), ink);
        panel(c, FIELD, MINT, shade(false, false));
        let (x, y, wide, tall) = FIELD;
        if self.is_address {
            // От длинного видно конец: его сейчас и пишут.
            let room = text::fit((wide - 24) / 2) - 1;
            let extra = self.text.len().saturating_sub(room);
            let words = format!("{}_", &self.text[extra..]);
            return centered(c, 320, y + (tall - 14) / 2, 2, &words, TEXT);
        }
        // Точки показывают, сколько знаков осталось.
        let rest = "·".repeat(Invite::LENGTH - self.text.len());
        let code = Invite::spell(&format!("{}{rest}", self.text));
        let left = x + (wide - text::width(&code, 3)) / 2;
        for (i, sign) in (0..).zip(code.chars()) {
            let ink = if "·-".contains(sign) { BORDER } else { TEXT };
            let sign = sign.to_string();
            let step = text::width(&sign, 3);
            c.label(left + i * step, y + (tall - 21) / 2, 3, &sign, ink);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn typed(entry: &mut Entry, letters: &str) -> Vec<String> {
        let wrong = letters
            .chars()
            .filter_map(|letter| entry.push(letter).err());
        wrong.collect()
    }

    #[test]
    fn a_code_is_typed_in_any_layout_and_checks_itself() {
        let invite = Invite {
            ip: [93, 184, 216, 34].into(),
            port: 24663,
            key: 77_777,
        };
        let code = invite.code();
        let mut entry = Entry::code();
        assert_eq!(entry.hint().1, LIGHT);
        assert!(typed(&mut entry, &code[..11].to_lowercase()).is_empty());
        assert_eq!((entry.hint().1, entry.road()), (LIGHT, None));
        assert!(typed(&mut entry, &format!("- {}", &code[11..])).is_empty());
        let road = (Place::At(invite.address()), 77_777);
        assert_eq!((entry.hint().1, entry.road()), (MINT, Some(road)));
        // Больше двенадцати не бывает, а ошибка видна сразу.
        typed(&mut entry, "7");
        assert_eq!(entry.text, code);
        entry.text.pop();
        let last = code.chars().last();
        let other = Invite::KEYS[2].chars().find(|&sign| Some(sign) != last);
        typed(&mut entry, &other.unwrap().to_string());
        assert_eq!((entry.hint().1, entry.road()), (GOLD, None));

        // Русская раскладка: те же клавиши дают те же буквы.
        let mut entry = Entry::code();
        assert_eq!(typed(&mut entry, "йцкенз ю"), [""; 0]);
        assert_eq!(entry.text, "QWRTYP");
        assert!(typed(&mut entry, "0щ")[1].contains("«O»"));
        assert_eq!(entry.text, "QWRTYP");
    }

    #[test]
    fn an_address_takes_numbers_and_names() {
        let mut entry = Entry::address(Some(&"10.0.0.".into()));
        typed(&mut entry, "7");
        let at = "10.0.0.7:24662".parse().unwrap();
        assert_eq!(entry.road(), Some((Place::At(at), 0)));
        entry.text.clear();
        // Знаки, которых в адресе не бывает, пропускаем.
        typed(&mut entry, "ьгк-1ю Example, ply!:5");
        assert_eq!(entry.text, "mur-1.example.ply:5");
        let name = Place::Name("mur-1.example.ply".into(), 5);
        assert_eq!(entry.road(), Some((name, 0)));
        typed(&mut entry, &"x".repeat(1000));
        assert_eq!((entry.text.len(), entry.road()), (LONGEST, None));
    }

    #[test]
    fn a_letter_is_read_for_a_code_or_an_address() {
        let invite = Invite {
            ip: [1, 2, 3, 4].into(),
            port: 24662,
            key: 5,
        };
        let shown = Invite::spell(&invite.code());
        let entry = Entry::find(&format!("Заходи! Код: {shown}. Мой адрес 10.0.0.7"));
        assert_eq!(entry.unwrap().text, invite.code());
        let entry = Entry::find("мой мир на mur.example:7").unwrap();
        assert!(entry.is_address && entry.text == "mur.example:7");
        assert_eq!(Entry::find("просто слова"), None);
    }
}
