//! Клавиши Linux: какой клавише Windows отвечает нажатая и что она пишет. Игра знает клавиши по кодам Windows, так они
//! записаны и в профиле, который переезжает с компьютера на компьютер.

/// Что держат вместе с клавишей.
pub const SHIFT: u16 = 1;
const CAPS: u16 = 2;
pub const CTRL: u16 = 4;
const NUM_LOCK: u16 = 0x10;
/// Правый Alt: третий знак на клавише.
const THIRD: u16 = 0x80;

/// Клавиши без букв: знак X11 и код Windows.
const NAMED: [(u32, u8); 33] = [
    (0x20, 0x20),   // Пробел
    (0xff08, 0x08), // Backspace
    (0xff09, 0x09), // Tab
    (0xfe20, 0x09), // Shift+Tab
    (0xff0d, 0x0d), // Enter
    (0xff8d, 0x0d), // Enter на цифровом блоке
    (0xff1b, 0x1b), // Esc
    (0xff50, 0x24), // Home
    (0xff51, 0x25), // Влево
    (0xff52, 0x26), // Вверх
    (0xff53, 0x27), // Вправо
    (0xff54, 0x28), // Вниз
    (0xff55, 0x21), // Page Up
    (0xff56, 0x22), // Page Down
    (0xff57, 0x23), // End
    (0xff63, 0x2d), // Insert
    (0xffff, 0x2e), // Delete
    (0xffaa, 0x6a), // * на цифровом блоке
    (0xffab, 0x6b), // +
    (0xffad, 0x6d), // −
    (0xffae, 0x6e), // Точка
    (0xffac, 0x6e), // Запятая
    (0xffaf, 0x6f), // /
    (0xffe1, 0x10), // Shift, левый и правый
    (0xffe2, 0x10),
    (0xffe3, 0x11), // Ctrl
    (0xffe4, 0x11),
    (0xffe5, 0x14), // Caps Lock
    (0xffe9, 0x12), // Alt
    (0xffea, 0x12),
    (0xfe03, 0x12), // AltGr
    (0xffeb, 0x5b), // Клавиша с логотипом
    (0xffec, 0x5c),
];

/// Знаки препинания игра узнаёт по месту: номер клавиши и код Windows.
const MARKS: [(u8, u8); 12] = [
    (12, 0xbd), // -
    (13, 0xbb), // =
    (26, 0xdb), // [
    (27, 0xdd), // ]
    (39, 0xba), // ;
    (40, 0xde), // '
    (41, 0xc0), // `
    (43, 0xdc), // \
    (51, 0xbc), // ,
    (52, 0xbe), // .
    (53, 0xbf), // /
    (86, 0xe2), // Между левым Shift и Z
];

/// Ряды букв и цифр и номер первой клавиши: когда латиницы в раскладках нет вовсе.
const ROWS: [(u8, &[u8]); 4] = [
    (2, b"1234567890"),
    (16, b"QWERTYUIOP"),
    (30, b"ASDFGHJKL"),
    (44, b"ZXCVBNM"),
];

/// Буквы, чьи знаки в X11 старше Юникода: 0x06a1…0x06ff и турецкие.
const CYRILLIC: &str = "ђѓёєѕіїјљњћќґўџ№ЂЃЁЄЅІЇЈЉЊЋЌҐЎЏюабцдефгхийклмнопярстужвьызшэщчъЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ";
const TURKISH: [(u32, char); 6] = [
    (0x01aa, 'Ş'),
    (0x01ba, 'ş'),
    (0x02a9, 'İ'),
    (0x02ab, 'Ğ'),
    (0x02b9, 'ı'),
    (0x02bb, 'ğ'),
];

/// Что пишет этот знак X11.
fn char_of(sign: u32) -> Option<char> {
    match sign {
        0x20..=0x7e | 0xa0..=0xff => char::from_u32(sign),
        0x06a1..=0x06ff => CYRILLIC.chars().nth(sign as usize - 0x06a1),
        0x20ac => Some('€'),
        // Цифры и знаки цифрового блока.
        0xffaa..=0xffb9 => char::from_u32(sign - 0xff80),
        0x0100_0000..=0x0110_ffff => char::from_u32(sign - 0x0100_0000),
        _ => TURKISH
            .iter()
            .find(|pair| pair.0 == sign)
            .map(|pair| pair.1),
    }
}

/// Раскладки клавиатуры, как их рассказал сервер.
pub struct Layout {
    /// Номер первой клавиши и сколько знаков у каждой: две раскладки по обычному знаку и с Shift, потом то же с AltGr.
    first: u8,
    width: usize,
    signs: Vec<u32>,
}

impl Layout {
    pub fn new((first, width, signs): (u8, usize, Vec<u32>)) -> Self {
        Self {
            first,
            width: width.max(1),
            signs,
        }
    }

    fn signs(&self, code: u8) -> &[u32] {
        let from = usize::from(code.saturating_sub(self.first)) * self.width;
        self.signs.get(from..from + self.width).unwrap_or(&[])
    }

    /// Код клавиши Windows. Буква — та, что нарисована латиницей: у ЙЦУКЕН это «Ф» на месте A.
    pub fn key(&self, code: u8) -> Option<u8> {
        let signs = self.signs(code);
        // Номера клавиш у X11 на восемь больше, чем у ядра Linux.
        let place = code.wrapping_sub(8);
        let named = signs
            .first()
            .and_then(|sign| NAMED.iter().find(|key| key.0 == *sign));
        if let Some(&(_, key)) = named {
            return Some(key);
        }
        for &sign in signs {
            match sign {
                0x30..=0x39 | 0x41..=0x5a => return Some(sign as u8),
                0x61..=0x7a => return Some(sign as u8 - 0x20),
                // Цифровой блок при включённом Num Lock.
                0xffb0..=0xffb9 => return Some((sign - 0xffb0) as u8 + 0x60),
                0xffbe..=0xffc9 => return Some((sign - 0xffbe) as u8 + 0x70),
                _ => {}
            }
        }
        if let Some(&(_, key)) = MARKS.iter().find(|mark| mark.0 == place) {
            return Some(key);
        }
        ROWS.iter().find_map(|(first, row)| {
            let at = place.checked_sub(*first)?;
            row.get(usize::from(at)).copied()
        })
    }

    /// Что пишет клавиша. С Ctrl — управляющий знак, как в Windows: Ctrl+V — это 0x16.
    pub fn text(&self, code: u8, state: u16) -> Option<char> {
        let key = self.key(code);
        if matches!(key, Some(0x08 | 0x09 | 0x0d | 0x1b)) {
            return key.map(char::from);
        }
        if state & CTRL != 0 && state & THIRD == 0 {
            return key
                .filter(u8::is_ascii_uppercase)
                .map(|key| char::from(key & 0x1f));
        }
        let signs = self.signs(code);
        let sign = |at: usize| signs.get(at).copied().filter(|sign| *sign != 0);
        let is_digit = matches!(sign(1), Some(0xffb0..=0xffb9 | 0xffae | 0xffac));
        let is_shifted = state & SHIFT != 0;
        if is_digit {
            let writes = (state & NUM_LOCK != 0) != is_shifted;
            return sign(1).filter(|_| writes).and_then(char_of);
        }
        // Какая раскладка сейчас включена, сервер пишет рядом с тем, что держат.
        let group = usize::from(state >> 13 & 1) * 2;
        let third = if state & THIRD != 0 { 4 } else { 0 };
        let level = usize::from(is_shifted);
        let exact = [third + group + level, third + level]
            .into_iter()
            .find_map(sign)
            .and_then(char_of);
        // У буквы вторым знаком иногда не пишут ничего: это она же, только большая.
        let small = || sign(third + group).and_then(char_of);
        let is_plain = group == 0 && third == 0 && is_shifted && sign(1).is_none();
        let letter = if is_plain {
            small().and_then(|letter| letter.to_uppercase().next())
        } else {
            exact
        }?;
        if state & CAPS == 0 || !letter.is_alphabetic() {
            return Some(letter);
        }
        if letter.is_lowercase() {
            letter.to_uppercase().next()
        } else {
            letter.to_lowercase().next()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Клавиатура с английской и русской раскладками. Номера — как у ядра Linux.
    fn board(keys: &[(u8, &[u32])]) -> Layout {
        const WIDTH: usize = 7;
        let mut signs = vec![0; 248 * WIDTH];
        for (place, letters) in keys {
            let from = usize::from(*place) * WIDTH;
            signs[from..from + letters.len()].copy_from_slice(letters);
        }
        Layout::new((8, WIDTH, signs))
    }

    const A: u8 = 30 + 8;
    const V: u8 = 47 + 8;
    const ONE: u8 = 2 + 8;
    const RUSSIAN: u16 = 1 << 13;

    fn usual() -> Layout {
        board(&[
            (30, &[0x61, 0x41, 0x06c6, 0x06e6]),
            (47, &[0x76, 0x56, 0x06cd, 0x06ed]),
            (2, &[0x31, 0x21, 0x31, 0x21, 0x0100_00b9]),
            (52, &[0x2e, 0x3e, 0x06c0, 0x06e0]),
            (28, &[0xff0d]),
            (42, &[0xffe1]),
            (59, &[0xffbe]),
            (79, &[0xff9c, 0xffb1]),
            (57, &[0x20]),
        ])
    }

    #[test]
    fn a_key_has_the_same_code_as_in_windows_in_any_layout() {
        let board_of = |signs: &'static [u32]| board(&[(30, signs), (16, signs)]);
        assert_eq!(usual().key(A), Some(b'A'));
        assert_eq!(usual().key(ONE), Some(b'1'));
        assert_eq!(usual().key(28 + 8), Some(0x0d));
        assert_eq!(usual().key(42 + 8), Some(0x10));
        assert_eq!(usual().key(59 + 8), Some(0x70));
        assert_eq!(usual().key(79 + 8), Some(0x61));
        assert_eq!(
            usual().key(52 + 8),
            Some(0xbe),
            "точка, хотя по-русски это «ю»"
        );
        // Русская раскладка первая или единственная, на французской A стоит на месте Q.
        assert_eq!(board_of(&[0x06c6, 0x06e6, 0x61, 0x41]).key(A), Some(b'A'));
        assert_eq!(board_of(&[0x06c6, 0x06e6]).key(A), Some(b'A'));
        assert_eq!(board_of(&[0x61, 0x41]).key(16 + 8), Some(b'A'));
        assert_eq!(usual().key(200), None);
    }

    #[test]
    fn a_letter_is_written_in_the_layout_that_is_on() {
        let board = usual();
        assert_eq!(board.text(A, 0), Some('a'));
        assert_eq!(board.text(A, SHIFT), Some('A'));
        assert_eq!(board.text(A, RUSSIAN), Some('ф'));
        assert_eq!(board.text(A, RUSSIAN | SHIFT), Some('Ф'));
        assert_eq!(board.text(A, RUSSIAN | CAPS), Some('Ф'));
        assert_eq!(board.text(A, CAPS | SHIFT), Some('a'));
        assert_eq!(board.text(ONE, SHIFT), Some('!'));
        assert_eq!(board.text(ONE, CAPS), Some('1'));
        assert_eq!(board.text(ONE, THIRD), Some('¹'));
        assert_eq!(board.text(52 + 8, RUSSIAN), Some('ю'));
        assert_eq!(board.text(57 + 8, 0), Some(' '));
        assert_eq!(board.text(28 + 8, 0), Some('\r'));
        assert_eq!(board.text(V, CTRL), Some('\u{16}'));
        assert_eq!(board.text(V, CTRL | RUSSIAN), Some('\u{16}'));
        assert_eq!(board.text(42 + 8, SHIFT), None);
        // На цифровом блоке цифры пишет только Num Lock.
        assert_eq!(board.text(79 + 8, NUM_LOCK), Some('1'));
        assert_eq!(board.text(79 + 8, 0), None);
    }

    #[test]
    fn old_signs_are_the_right_letters() {
        let letters: String = [
            0x06a3,
            0x06b3,
            0x06b0,
            0x06c0,
            0x06d1,
            0x06df,
            0x06ff,
            0x02bb,
            0x0100_04d9,
        ]
        .into_iter()
        .filter_map(char_of)
        .collect();
        assert_eq!(letters, "ёЁ№юяъЪğә");
        assert_eq!(char_of(0xffb7), Some('7'));
        assert_eq!(char_of(0xffab), Some('+'));
        assert_eq!(char_of(0xff51), None);
    }
}
