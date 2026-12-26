//! Свои клавиши: игрок переставил действие с одной клавиши на другую (docs/adr/0031-key-remap.md).
//! Правила — scripts/core/key_map.gd: занять можно букву, пробел или Shift, у действия одна клавиша.

use crate::godot::{Dictionary, Variant};
use alloc::vec::Vec;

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

/// Код Godot — нашей клавишей.
fn from_godot(code: i64) -> Option<u8> {
    match code {
        GODOT_SHIFT => Some(SHIFT),
        code => u8::try_from(code)
            .ok()
            .filter(|&key| key != SHIFT && is_free(key)),
    }
}

/// Можно ли занять эту клавишу: Esc, Enter, цифры и стрелки держат окна и быстрый ряд.
pub fn is_free(key: u8) -> bool {
    key == SHIFT || key == b' ' || key.is_ascii_uppercase()
}

impl Keymap {
    /// Раскладка из профиля, `[access] keys`: там только переставленные действия. Две клавиши на
    /// одно — файл правили руками, и вся раскладка остаётся обычной.
    pub fn read(saved: Option<&Variant>) -> Self {
        let mut keys = Self::default();
        for (key, (action, _)) in keys.0.iter_mut().zip(USUAL) {
            let code = match saved.and_then(|saved| saved.get(action)) {
                Some(Variant::Int(code)) => from_godot(*code),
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

    /// Раскладка для настроек, в том же виде: только переставленные действия, по алфавиту, как
    /// их пишет Godot.
    pub fn save(&self) -> Variant {
        let moved = USUAL.iter().zip(self.0);
        let moved = moved.filter(|((_, usual), key)| usual != key);
        let mut moved: Vec<_> = moved.map(|((action, _), key)| (*action, key)).collect();
        moved.sort();
        let fields = moved.into_iter().map(|(action, key)| {
            let code = match key {
                SHIFT => GODOT_SHIFT,
                key => key.into(),
            };
            (Variant::from(action), Variant::Int(code))
        });
        Variant::Dictionary(Dictionary(fields.collect()))
    }

    /// Повесить действие с обычной клавиши `usual` на `key`. Занята — меняются местами, ответ —
    /// обычная клавиша того, с кем поменялись.
    pub fn assign(&mut self, usual: u8, key: u8) -> Option<u8> {
        let own = USUAL.iter().position(|&(_, known)| known == usual)?;
        let other = self.0.iter().position(|&known| known == key);
        if !is_free(key) || other == Some(own) {
            return None;
        }
        let old = core::mem::replace(&mut self.0[own], key);
        let other = other?;
        self.0[other] = old;
        Some(USUAL[other].1)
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
