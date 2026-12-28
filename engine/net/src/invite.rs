//! Код приглашения: адрес мира в интернете и ключ от него. Двенадцать знаков легко продиктовать, а спутать их
//! нечем: гласных и похожих знаков среди них нет (алфавит `ShareCodes`, scripts/net/share_codes.gd).

use crate::{PORT, PORTS};
use std::net::{Ipv4Addr, SocketAddr};

const SIGNS: &str = "CDFGHJKLMNPQRTVWXYZ234679";
const BASE: usize = SIGNS.len();
const LENGTH: usize = 12;
/// Бит в ключе. Перебрать их не даст хозяин мира: он глохнет после двадцати промахов.
const KEY: u32 = 17;
/// Те же буквы кириллицей: друг мог набрать код по-русски.
const TWINS: [(char, char); 8] = [
    ('С', 'C'),
    ('Н', 'H'),
    ('К', 'K'),
    ('М', 'M'),
    ('Р', 'P'),
    ('Т', 'T'),
    ('Х', 'X'),
    ('У', 'Y'),
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Invite {
    pub ip: Ipv4Addr,
    /// Один из портов игры, [`PORT`] и следующие.
    pub port: u16,
    pub key: u32,
}

/// Ключ из случайного числа. Нулём его не бывает: ноль — это «без ключа».
pub(crate) fn key(lot: u32) -> u32 {
    (lot >> (32 - KEY)).max(1)
}

/// Последний знак по остальным. Одну ошибку или двух соседей, которые поменялись местами, он выдаёт всегда.
fn check(signs: &[usize]) -> usize {
    // На пять ни один множитель не делится, поэтому подмену видно в любом месте.
    const WEIGHTS: [usize; LENGTH - 1] = [1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13];
    let sums = signs
        .iter()
        .zip(WEIGHTS)
        .map(|(sign, weight)| sign * weight);
    sums.sum::<usize>() % BASE
}

impl Invite {
    /// Знаки кода по порядку клавиатуры, по рядам.
    pub const KEYS: [&str; 4] = ["234679", "QWRTYP", "DFGHJKL", "ZXCVNM"];
    pub const LENGTH: usize = LENGTH;

    pub fn address(self) -> SocketAddr {
        (self.ip, self.port).into()
    }

    /// Двенадцать знаков подряд.
    pub fn code(self) -> String {
        let port = u64::from(self.port.wrapping_sub(PORT) % PORTS);
        let bits = u64::from(u32::from(self.ip)) << 2 | port;
        let mut bits = bits << KEY | u64::from(self.key);
        let mut signs = [0; LENGTH - 1];
        for sign in signs.iter_mut().rev() {
            *sign = (bits % BASE as u64) as usize;
            bits /= BASE as u64;
        }
        let signs = signs.into_iter().chain([check(&signs)]);
        signs
            .map(|sign| char::from(SIGNS.as_bytes()[sign]))
            .collect()
    }

    /// Четвёрками, как его показывают: `7H9K-P3W2-QM4T`. Недописанный — тоже.
    pub fn spell(code: &str) -> String {
        let signs: Vec<char> = code.chars().collect();
        let fours: Vec<String> = signs.chunks(4).map(|four| four.iter().collect()).collect();
        fours.join("-")
    }

    /// Найти код в том, что набрали или вставили: друг мог прислать его вместе с письмом.
    pub fn find(text: &str) -> Option<Self> {
        let text: Vec<char> = text.chars().flat_map(char::to_uppercase).collect();
        let is_start = |i: &usize| *i == 0 || !text[i - 1].is_alphanumeric();
        let mut starts = (0..text.len()).filter(is_start);
        starts.find_map(|from| Self::read(&text[from..]))
    }

    fn read(text: &[char]) -> Option<Self> {
        let value = |ch: char| {
            let twin = TWINS.iter().find(|(twin, _)| *twin == ch);
            SIGNS.find(twin.map_or(ch, |(_, sign)| *sign))
        };
        let mut signs = Vec::new();
        for &ch in text {
            match value(ch) {
                // Тринадцатый знак — это уже не код.
                Some(_) if signs.len() == LENGTH => return None,
                Some(sign) => signs.push(sign),
                None if signs.len() < LENGTH && matches!(ch, '-' | '–' | '—' | ' ') => {}
                None if ch.is_alphanumeric() => return None,
                None => break,
            }
        }
        let (last, signs) = signs.split_last()?;
        if signs.len() + 1 != LENGTH || check(signs) != *last {
            return None;
        }
        let bits = signs
            .iter()
            .fold(0, |bits, &sign| bits * BASE as u64 + sign as u64);
        Some(Self {
            ip: u32::try_from(bits >> (KEY + 2)).ok()?.into(),
            port: PORT + (bits >> KEY) as u16 % PORTS,
            key: bits as u32 & ((1 << KEY) - 1),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn samples() -> [Invite; 3] {
        let sample = |ip: [u8; 4], port, lot| Invite {
            ip: ip.into(),
            port: PORT + port,
            key: key(lot),
        };
        [
            sample([93, 184, 216, 34], 0, 0x1234_5678),
            sample([1, 2, 3, 4], 3, 0),
            sample([255, 255, 255, 255], 2, u32::MAX),
        ]
    }

    #[test]
    fn a_code_survives_dictation_and_a_letter() {
        for invite in samples() {
            let code = invite.code();
            assert_eq!(code.chars().count(), LENGTH);
            let shown = Invite::spell(&code);
            assert_eq!(shown.len(), LENGTH + 2);
            let letter = format!("Заходи ко мне! Код: {shown}. В игре жми «Играть вместе».");
            let russian = TWINS.iter().fold(shown.clone(), |text, (twin, sign)| {
                text.replace(*sign, &twin.to_string())
            });
            for text in [&code.to_lowercase(), &shown, &letter, &russian] {
                assert_eq!(Invite::find(text), Some(invite), "{text}");
            }
            assert_eq!(Invite::find(&format!("{code}7")), None);
        }
        assert_eq!(Invite::spell("7H9KP3"), "7H9K-P3");
        for text in ["", "192.168.1.5", "привет", "MUR-7H9K-P3W2", "------------"] {
            assert_eq!(Invite::find(text), None, "{text}");
        }
    }

    #[test]
    fn a_code_notices_a_wrong_sign_and_swapped_neighbours() {
        for invite in samples() {
            let code: Vec<char> = invite.code().chars().collect();
            let finds = |code: &[char]| Invite::find(&code.iter().collect::<String>()).is_some();
            for i in 0..LENGTH {
                let others = SIGNS.chars().filter(|&sign| sign != code[i]);
                for other in others {
                    let mut typed = code.clone();
                    typed[i] = other;
                    assert!(!finds(&typed));
                }
                if i > 0 && code[i] != code[i - 1] {
                    let mut typed = code.clone();
                    typed.swap(i, i - 1);
                    assert!(!finds(&typed));
                }
            }
        }
    }

    #[test]
    fn every_sign_has_a_key() {
        let mut keys: Vec<char> = Invite::KEYS.concat().chars().collect();
        let mut signs: Vec<char> = SIGNS.chars().collect();
        keys.sort_unstable();
        signs.sort_unstable();
        assert_eq!(keys, signs);
    }
}
