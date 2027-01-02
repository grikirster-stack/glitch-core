//! Картинки заглавий истории и дел на её странице: шестнадцать клеток в ширину и в высоту, буква — краска, точка — пусто.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
};

/// Клеток в строке и строк в картинке.
pub const SIZE: usize = 16;
pub type Emblem = [&'static str; SIZE];

/// Краска под этой буквой. Большая — светлая, маленькая — её тень.
fn ink(mark: u8) -> Option<Rgba> {
    let color = match mark {
        b'K' => 0x2a1f2e,
        b'W' => 0xfff8ec,
        b'w' => 0xd9c7a8,
        b'G' => 0xffc94d,
        b'g' => 0xc98a2b,
        b'Y' => 0xfff0a8,
        b'B' => 0x4a7fd9,
        b'b' => 0x2d4a8a,
        b'C' => 0x8fd3f0,
        b'P' => 0xff9fb8,
        b'p' => 0xd96a8c,
        b'V' => 0x8a6fd1,
        b'v' => 0x4b3a78,
        b'N' => 0x8a5a3a,
        b'n' => 0x5a3826,
        b'L' => 0x7cc95f,
        b'l' => 0x4a8a44,
        b'R' => 0xe85d5d,
        b'r' => 0xa83a4a,
        b'O' => 0xff9d4d,
        b'M' => 0xb9c0cf,
        b'm' => 0x7c8496,
        b'S' => 0x23353a,
        b's' => 0x8cf0c8,
        _ => return None,
    };
    Some(Rgba::opaque(color))
}

/// Нарисовать картинку от этого угла, клетка — `side` точек. Соседние клетки одной краски ложатся одним мазком.
pub fn draw(canvas: &mut Canvas, emblem: &Emblem, at: Vec2, side: f32) {
    for (y, row) in emblem.iter().enumerate() {
        let mut x = 0;
        for cells in row.as_bytes().chunk_by(|a, b| a == b) {
            if let Some(color) = ink(cells[0]) {
                let corner = (x as f32 * side, y as f32 * side);
                let dab = Rect::new(corner.0, corner.1, cells.len() as f32 * side, side);
                canvas.rect(dab.moved(at), color);
            }
            x += cells.len();
        }
    }
}

/// Колокольчик двора, а под ним — тук, тук, ту-у-ук.
pub const BELL: Emblem = [
    ".......KK.......",
    "......KYGK......",
    ".....KKGgKK.....",
    "....KYGGGGgK....",
    "....KYGGGGgK....",
    "...KYWGGGGGgK...",
    "...KYWGGGGGgK...",
    "...KYGGGGGGgK...",
    "...KYGGGGGGgK...",
    "..KYGGGGGGGGgK..",
    ".KYGGGGGGGGGGgK.",
    ".KKKKKKKKKKKKKK.",
    "......KggK......",
    ".......KK.......",
    ".CC..CC..CCCCCC.",
    ".BB..BB..BBBBBB.",
];

/// Лапа тянется из воды.
pub const PAW: Emblem = [
    "................",
    "....KKK..KKK....",
    "...KVVVKKVVVK...",
    ".KKKVPPVVPPVKKK.",
    "KVVKVPPVVPPVKVVK",
    "KVPPvVVVVVVvPPVK",
    "KVPPVVVPPVVVPPVK",
    "KVVVVPPPPPPVVVVK",
    ".KVVPPPPPPPPVVK.",
    ".KVVPPPPPPPPVVK.",
    "..KVVPPVVPPVVK..",
    "..KVVVVVVVVVVK..",
    "C..KVVVVVVVVK..C",
    "BCCKvVVVVVVvKCCB",
    "BBBCCCCCCCCCCBBB",
    "bbBBBBBBBBBBBBbb",
];

/// Роща на островке: глазки открыты, она поёт.
pub const GROVE: Emblem = [
    ".....KKKKKK.....",
    "...KKPPPPPPKK...",
    "..KPPWWPPPPPPK..",
    ".KPPWPPPPPPPPpK.",
    ".KPPPPPPPPPPPpK.",
    ".KpPPPPpPPPPppK.",
    "..KppPPppPPppK..",
    "...KKppNNppKK...",
    ".....KKNNKK.....",
    "..KKK.KNnK.KKK..",
    ".KLLLKKNnKKLLLK.",
    "KLLLLLLLLLLLLLLK",
    "KlLlWKLLLLWKlLlK",
    ".KNNKKNNNNKKNNK.",
    "..KKNNnPPnNNKK..",
    "....KKKKKKKK....",
];

/// Письмо с печатью-цветком.
pub const LETTER: Emblem = [
    "................",
    ".KKKKKKKKKKKKKK.",
    "KWWWWWWWWWWWWWWK",
    "KwWWWWWWWWWWWWwK",
    "KWwWWWWWWWWWWwWK",
    "KWWwWWWWWWWWwWWK",
    "KWWWwWWRRWWwWWWK",
    "KWWWWwRRRRwWWWWK",
    "KWWWWRRYYRRWWWWK",
    "KWWWWRRYYRRWWWWK",
    "KWWWwWRRRRWwWWWK",
    "KWWwWWWRRWWWwWWK",
    "KWwWWWWWWWWWWwWK",
    "KwwwwwwwwwwwwwwK",
    ".KKKKKKKKKKKKKK.",
    "................",
];

/// Радужное ядро и все его дуги.
pub const CORE: Emblem = [
    "...RRRRRRRRRR...",
    "..ROOOOOOOOOOR..",
    ".ROYYYYYYYYYYOR.",
    "ROYLLLLLLLLLLYOR",
    "ROYLCCCCCCCCLYOR",
    "ROYLC..KK..CLYOR",
    "ROYLC.KYYK.CLYOR",
    ".....KYWWYK.....",
    ".....KGYYGK.....",
    "......KGGK......",
    ".......KK.......",
    ".....KKKKKK.....",
    "....KVVVVVVK....",
    "...KVVVvvVVVK...",
    "...KvvvvvvvvK...",
    "...KKKKKKKKKK...",
];

/// Поляна в телескопе: роща и семь огоньков вокруг.
pub const LENS: Emblem = [
    ".....KKKKKK.....",
    "...KKGGGGGGKK...",
    "..KGGvvRRvvGgK..",
    ".KGvvvvRRvvvvgK.",
    ".KGVVvvvvvvOOgK.",
    "KGvVVvPPPPvOOvgK",
    "KGvvvPWPPPPvvvgK",
    "KGvvvPPPPPpvvvgK",
    "KGWWvpPPPppvYYgK",
    "KGWWvvpNNpvvYYgK",
    "KGvvvvvNNvvvvvgK",
    ".KGvBBvNNvLLvgK.",
    ".KGvBBllllLLvgK.",
    "..KGgvvllvvggK..",
    "...KKggggggKK...",
    ".....KKKKKK.....",
];

/// Огонёк с ушками: им прилетает котёнок.
pub const WISP: Emblem = [
    "................",
    "..KK........KK..",
    ".KGGK......KGGK.",
    ".KGPGK....KGPGK.",
    ".KGGGGKKKKGGGGK.",
    ".KGGGGGGGGGGGGK.",
    "KGGGYYYYYYYYGGGK",
    "KGGYYYYYYYYYYGGK",
    "KGYYKKYYYYKKYYGK",
    "KGYYYYYYYYYYYYGK",
    "KGYPPYYKKYYPPYGK",
    "KGGYYYYYYYYYYGGK",
    ".KGGGYYYYYYGGGK.",
    "..KKgggggggGKK..",
    "Y...KKKKKKKK...Y",
    "...Y...Y....Y...",
];

/// Звезда спит: и она — чья-то кошка.
pub const STAR: Emblem = [
    "................",
    ".......KK.......",
    "......KYYK......",
    "......KYGK......",
    ".....KYYGGK.....",
    "KKKKKKYGGGKKKKKK",
    "KYYYYYGGGGGGGGgK",
    ".KYGGKKGGKKGGgK.",
    "..KYGGGGGGGGgK..",
    "...KYGPGGPGgK...",
    "...KYGGKKGGgK...",
    "..KYGGGGGGGGgK..",
    "..KYGGgKKgGGgK..",
    ".KYGgKK..KKgGgK.",
    ".KKKK......KKKK.",
    "................",
];

/// Бумажный фонарик улетает с воды, а вокруг огоньки.
pub const LANTERN: Emblem = [
    "Y......KK.......",
    "......KNNK....Y.",
    ".....KKKKKK.....",
    "....KOYYYYOK....",
    "...KOYYWWYYOK...",
    "...KOYWWWWYOK..Y",
    "Y..KOYWWWWYOK...",
    "...KOYWWWWYOK...",
    "...KOYYWWYYOK...",
    "....KOYYYYOK....",
    ".....KKKKKK.....",
    ".Y....KRRK...Y..",
    ".......RR.......",
    "...C...RR..C....",
    ".CCCCC....CCCCC.",
    "BBBBBBBBBBBBBBBB",
];

/// Стемнело: месяц и звёзды.
pub const MOON: Emblem = [
    "................",
    "......KKKK......",
    "....KKYYK.......",
    "...KYYYK....Y...",
    "..KYYYK....YWY..",
    "..KYYK......Y...",
    ".KYYYK..........",
    ".KYYYK..........",
    ".KYYYK.......Y..",
    ".KYYYYK.........",
    "..KYYYYK....KK..",
    "..KYYYYYKKKKYK..",
    "...KYYYYYYYYK...",
    "....KKYYYYKK....",
    "......KKKK......",
    "................",
];

/// Утро.
pub const SUN: Emblem = [
    ".......OO.......",
    "..O....OO....O..",
    "...O........O...",
    "......KKKK......",
    "....KKYYYYKK....",
    "....KYWWYYYK....",
    "...KYWWYYYYGK...",
    "OO.KYWYYYYYGK.OO",
    "OO.KYYYYYYYGK.OO",
    "...KYYYYYYGGK...",
    "....KYYYYGGK....",
    "....KKGGGGKK....",
    "......KKKK......",
    "...O........O...",
    "..O....OO....O..",
    ".......OO.......",
];

/// Из шахты — наверх.
pub const UP: Emblem = [
    ".......KK.......",
    "......KLLK......",
    ".....KLLLLK.....",
    "....KLLLLLLK....",
    "...KLLLLLLLLK...",
    "..KLLLLLLLLLLK..",
    ".KKKKKLLLLKKKKK.",
    ".....KLLLLK.....",
    ".....KLLLLK.....",
    ".....KLLLLK.....",
    ".....KLLllK.....",
    ".....KKKKKK.....",
    "................",
    "NNNNN......NNNNN",
    "nnnnN......Nnnnn",
    "nnnnN......Nnnnn",
];

/// Котолёт летит.
pub const ROCKET: Emblem = [
    ".......KK.......",
    "......KRRK......",
    ".....KRRRRK.....",
    ".....KOOOOK.....",
    "....KOOOOOOK....",
    "....KOKCCKOK....",
    "....KOKCBKOK....",
    "....KOOOOOOK....",
    "....KOOOOOOK....",
    "...KKOOOOOOKK...",
    "..KRKOOOOOOKRK..",
    ".KRRKOOOOOOKRRK.",
    ".KRRKKKKKKKKRRK.",
    ".KKK..KYYK..KKK.",
    "......KYYK......",
    ".......GG.......",
];

/// Котик, с которым говорят.
pub const FRIEND: Emblem = [
    "................",
    ".KK..........KK.",
    ".KOK........KOK.",
    ".KOPK......KPOK.",
    ".KOOOKKKKKKOOOK.",
    ".KOOOOOOOOOOOOK.",
    "KOOOOOOOOOOOOOOK",
    "KOOKKOOOOOOKKOOK",
    "KOOKKOOOOOOKKOOK",
    "KOPOOKOOOOKOOPOK",
    "KOPPOOKKKKOOPPOK",
    ".KOOOOOOOOOOOOK.",
    "..KKOOOOOOOOKK..",
    "...KRRRRRRRRK...",
    "....KRRRRRRK....",
    ".....KKKKKK.....",
];

/// Имя или слово, которое споют.
pub const NOTES: Emblem = [
    "................",
    "......KKKKKKKKK.",
    "......KPPPPPPPK.",
    "......KPPPPPPPK.",
    "......KPKKKKKPK.",
    "......KPK...KPK.",
    "......KPK...KPK.",
    "......KPK...KPK.",
    "......KPK...KPK.",
    "...KKKKPK.KKKPK.",
    "..KWPPPPKKWPPPK.",
    ".KPPPPPPKPPPPPK.",
    ".KPPPPpKKPPPpK..",
    "..KpppKKKpppK...",
    "...KKK...KKK....",
    "................",
];

/// Домик, который построит сам котик.
pub const HOUSE: Emblem = [
    ".......KK.......",
    "......KRRK......",
    ".....KRRRRK.....",
    "....KRRRRRRK....",
    "...KRRRRRRRRK...",
    "..KRRRRRRRRRRK..",
    ".KRRRRRRRRRRRRK.",
    "KKKKKKKKKKKKKKKK",
    "..KWWWWWWWWWWK..",
    "..KWKKKWWKKKWK..",
    "..KWKCKWWKNKWK..",
    "..KWKKKWWKNKWK..",
    "..KWWWWWWKNKWK..",
    "..KwwwwwwKNKwK..",
    "..KKKKKKKKKKKK..",
    "................",
];

/// Своя лапа над местом, где светится земля.
pub const KNOCK: Emblem = [
    "....KKK..KKK....",
    "...KWWWKKWWWK...",
    ".KKKWPPWWPPWKKK.",
    "KWWKWPPWWPPWKWWK",
    "KWPPwWWWWWWwPPWK",
    "KWPPWWWPPWWWPPWK",
    "KWWWWPPPPPPWWWWK",
    ".KWWPPPPPPPPWWK.",
    ".KWWPPPPPPPPWWK.",
    "..KWWPPWWPPWWK..",
    "...KKKKKKKKKK...",
    "..Y..........Y..",
    "....Y..YY..Y....",
    "nnnnYYWWWWYYnnnn",
    "nnnnnGYYYYGnnnnn",
    "nnnnnnGGGGnnnnnn",
];

/// Телескоп Звёздочки смотрит на звезду.
pub const TELESCOPE: Emblem = [
    "...........KK...",
    "..Y.......KGCK..",
    ".YWY.....KGGCCK.",
    "..Y.....KBGGCCK.",
    ".......KCBBGGK..",
    "......KCBBBGK...",
    ".....KCBBBBK....",
    "...KKCBBBBK.....",
    "..KGGKBBBK......",
    "..KgGGKKK.......",
    "...KgK.KNK......",
    "....K.KNKNK.....",
    ".....KNK.KNK....",
    "....KNK...KNK...",
    "...KNK.....KNK..",
    "...KK.......KK..",
];

/// Кукольный театр: занавес открыт, на сцене кот.
pub const THEATER: Emblem = [
    ".KKKKKKKKKKKKKK.",
    "KRRRRRRRRRRRRRRK",
    "KRrRRrRRrRRrRRrK",
    "KGGGGGGGGGGGGGGK",
    "KRRRRrvvvvrRRRRK",
    "KRRRrvvvvvvrRRRK",
    "KRRrvKvvvvKvrRRK",
    "KRrvKOKKKKOKvrRK",
    "KGGvKOOOOOOKvGGK",
    "KRrvKOKOOKOKvrRK",
    "KRrvKOOPPOOKvrRK",
    "KRRrvKOOOOKvrRRK",
    "KRRrvvKOOKvvrRRK",
    "KNNNNNNNNNNNNNNK",
    "KnnnnnnnnnnnnnnK",
    ".KKKKKKKKKKKKKK.",
];

/// Терминал с кошачьими ушами, как он и стоит в мире.
pub const TERMINAL: Emblem = [
    "..K..........K..",
    ".KMK........KMK.",
    ".KMPK......KPMK.",
    "KMPPMKKKKKKMPPMK",
    "KMMMMMMMMMMMMMMK",
    "KMKKKKKKKKKKKKMK",
    "KMKSSSSSSSSSSKMK",
    "KMKSssssssSSSKMK",
    "KMKSSSSSSSSSSKMK",
    "KMKSssssSSSSSKMK",
    "KMKKKKKKKKKKKKMK",
    "KMMGMGMGMMMMMMMK",
    "KMMMGGGMMMCMMCMK",
    "KMMMGGGMMMMMMMMK",
    "KmmmmmmmmmmmmmmK",
    ".KKKKKKKKKKKKKK.",
];

#[cfg(test)]
mod tests {
    use super::*;

    /// Лишняя буква сдвинула бы строку, а незнакомая оставила бы дырку.
    #[test]
    fn every_row_is_whole_and_every_ink_is_known() {
        let parts = [BELL, PAW, GROVE, LETTER, CORE, LENS, WISP, STAR, LANTERN];
        let deeds = [MOON, SUN, UP, ROCKET, FRIEND, NOTES, HOUSE, KNOCK];
        let things = [TELESCOPE, THEATER, TERMINAL];
        for emblem in parts.into_iter().chain(deeds).chain(things) {
            for row in emblem {
                assert_eq!(row.len(), SIZE, "{row}");
                let is_known = |mark: &u8| *mark == b'.' || ink(*mark).is_some();
                assert!(row.as_bytes().iter().all(is_known), "{row}");
            }
        }
    }
}
