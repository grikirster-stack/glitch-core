//! Свои клавиши: игрок переставил действие с одной клавиши на другую (docs/adr/0031-key-remap.md).
//! Правила — scripts/core/key_map.gd: занять можно букву, пробел или Shift, у действия одна клавиша.

use crate::godot::Variant;

/// Shift рядом с буквами и пробелом. Его код в Godot больше байта.
pub const SHIFT: u8 = 0x10;
const GODOT_SHIFT: i64 = 4_194_325;

/// Действия и их обычные клавиши (`KeyMap.IDS`, `KeyMap.CODES`).
const USUAL: [(&str, u8); 17] = [
    ("left", b'A'),
    ("right", b'D'),
    ("up", b'W'),
    ("down", b'S'),
    ("jump", b' '),
    ("run", SHIFT),
    ("use", b'E'),
    ("take", b'X'),
    ("pulse", b'Q'),
    ("rocket", b'F'),
    ("rollcall", b'G'),
    ("bag", b'I'),
    ("journal", b'J'),
    ("schemes", b'N'),
    ("skills", b'K'),
    ("gift", b'P'),
    ("chat", b'T'),
];

/// Клавиша каждого действия.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Keymap([u8; USUAL.len()]);

impl Default for Keymap {
    fn default() -> Self {
        Self(USUAL.map(|(_, key)| key))
    }
}

/// Букву, пробел или Shift занять можно, остальное держит окна и быстрый ряд.
fn assignable(code: i64) -> Option<u8> {
    match code {
        GODOT_SHIFT => Some(SHIFT),
        0x20 | 0x41..=0x5A => Some(code as u8),
        _ => None,
    }
}

impl Keymap {
    /// Раскладка из профиля, `[access] keys`: там только переставленные действия. Две клавиши на
    /// одно — файл правили руками, и вся раскладка остаётся обычной.
    pub fn read(saved: Option<&Variant>) -> Self {
        let mut keys = Self::default();
        for (key, (action, _)) in keys.0.iter_mut().zip(USUAL) {
            let code = match saved.and_then(|saved| saved.get(action)) {
                Some(Variant::Int(code)) => assignable(*code),
                _ => None,
            };
            *key = code.unwrap_or(*key);
        }
        let mut others = keys.0.iter().enumerate();
        let twice = others.any(|(i, key)| keys.0[..i].contains(key));
        if twice {
            Self::default()
        } else {
            keys
        }
    }

    /// Обычная клавиша вместо нажатой. `None` — действие с неё ушло, и её никто не занял.
    pub fn logical(&self, pressed: u8) -> Option<u8> {
        let mut pairs = self.0.iter().zip(USUAL);
        match pairs.find(|(&key, _)| key == pressed) {
            Some((_, (_, usual))) => Some(usual),
            None => {
                let left = USUAL.iter().any(|&(_, usual)| usual == pressed);
                (!left).then_some(pressed)
            }
        }
    }

    /// Где сейчас действие с этой обычной клавиши.
    pub fn physical(&self, usual: u8) -> u8 {
        let mut pairs = self.0.iter().zip(USUAL);
        let moved = pairs.find(|(_, (_, key))| *key == usual);
        moved.map_or(usual, |(&key, _)| key)
    }
}
