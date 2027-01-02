//! Четыре открытки из WorldList.WORLDS. Адресов здесь нет: их называет файл канала, когда мир переехал на Rust.
use crate::{
    atlas,
    render::{blend, Canvas},
};
use mur_glitch_core::{dna::PALETTE, terrain::Biome};

/// Размер открытки в файле и в эталоне.
pub(super) const WIDE: usize = 32;
pub(super) const TALL: usize = 14;

pub(super) struct Print {
    pub id: &'static str,
    pub title: &'static str,
    pub about: &'static str,
    /// Кто там живёт: доска котолёта дома зовёт в гости к нему.
    pub keeper: &'static str,
    pub biome: Biome,
    pub rows: [&'static str; TALL],
}

pub(super) static PRINTS: [Print; 4] = [
    Print {
        id: "murgrad",
        title: "Мурград",
        about: "Дом: городок котиков, хозяйство и котолёт",
        keeper: "Пончик",
        biome: Biome::Meadow,
        rows: [
            "................................",
            ".........................66.....",
            "........................6666....",
            "......4.................6666....",
            ".....444..........c......66.....",
            "....44444........ccc............",
            "...4444444......ccccc.....888...",
            "..444444444....ccccccc...84888..",
            "..fffffffff....1111111...88848..",
            "..faafffaaf5.5.1a111a1....888...",
            "..fffeeffff525.111e111.....e....",
            "..fffeeffff5555111e111.....e....",
            "77777777777777777777777777777777",
            "88888888888888888888888888888888",
        ],
    },
    Print {
        id: "kosmosklon",
        title: "Космосклон",
        about: "Снежный курорт: канатка, трамплин и рекорды",
        keeper: "Иней",
        biome: Biome::Snow,
        rows: [
            ".......6............6...........",
            "...333......6.............11....",
            ".6.3..33333...............11..6.",
            "...3....8..33333.......6........",
            "...3...888....3.3333............",
            "aaaaa...e....4a4....33333.......",
            "11111aaaaa...444..54..8..333....",
            "1111111111aaaa....5..888...3....",
            "11111111111111aaabbb..e....3....",
            "1111111111111111111aaaa....3....",
            "11111111111111111111111aaaaa....",
            "1111111111111111111111111111aaaa",
            "11111111111111111111111111111111",
            "11111111111111111111111111111111",
        ],
    },
    Print {
        id: "rubber_forest",
        title: "Резиновый лес",
        about: "Грибной лес: батуты и резиновая горка",
        keeper: "Попрыгун",
        biome: Biome::Mushroom,
        rows: [
            "................................",
            "..............................9.",
            ".............9..................",
            "....4444444.......5..5..9.......",
            "...441444144......5555..........",
            "..44444144444.....5225...9......",
            "..41444444414.....5555..........",
            "......fff.....9....55......cc9c.",
            "......fff.................cc9ccc",
            "......fff......3........3...ff..",
            "......fff......3........3...ff..",
            "......fff......3222222223...ff..",
            "dddddddddddddddddddddddddddddddd",
            "cccccccccccccccccccccccccccccccc",
        ],
    },
    Print {
        id: "clockwork_yard",
        title: "Заводной двор",
        about: "Горы: заводные котики, салют и шарманка",
        keeper: "Винтик",
        biome: Biome::Mountains,
        rows: [
            "................................",
            "......................6.........",
            "....................d...5.......",
            "......................1.........",
            ".....1.............6.....d......",
            "....111..............5.6..1.....",
            "...33333..............d..111....",
            "..3333333......1..1.....33333...",
            ".333333333..9f61111...63333333..",
            "33333333344.ff61212..4443333333.",
            "333333333443ff.1111..44433333333",
            "33333333555555555555555553333333",
            "88888888888888888888888888888888",
            "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
        ],
    },
];

/// Небо открытки по краю, точка — просвет, цифра — нитка из палитры ателье.
pub(super) fn paint(
    c: &mut Canvas<'_>,
    x: i32,
    y: i32,
    biome: Biome,
    rows: Option<&[&str; TALL]>,
    dim: bool,
) {
    use Biome::*;
    let (top, bottom) = match biome {
        Meadow => (0x78bef0, 0xfae1be),
        Snow => (0x181c3c, 0x46507e),
        Mushroom => (0x2a1b45, 0x7a4fa0),
        City => (0x1b2233, 0x5a6b8c),
        Mountains => (0x6fa8dc, 0xd9e6f2),
        Hell => (0x3a0f12, 0xb5482a),
        Forest => (0x0e2a1e, 0x4e8a6a),
        Bones => (0x3a2418, 0xc88a50),
    };
    const DOT: i32 = 3;
    let ink = |color| {
        if dim {
            blend(color, 0x0d101a, 141)
        } else {
            color
        }
    };
    c.rect(x - 1, y - 1, 32 * DOT + 2, 14 * DOT + 2, 0x0d101a);
    for row in 0..14 {
        let ground = rows.is_none() && row >= 11;
        let sky = if ground {
            bottom
        } else {
            blend(top, bottom, row * 256 / 13)
        };
        c.rect(x, y + row * DOT, 32 * DOT, DOT, ink(sky));
        if let Some(rows) = rows {
            for (i, sign) in rows[row as usize].bytes().enumerate() {
                if let Some(thread) = char::from(sign).to_digit(16) {
                    let color = atlas::ink(PALETTE[thread as usize]);
                    c.rect(x + i as i32 * DOT, y + row * DOT, DOT, DOT, ink(color));
                }
            }
        }
    }
}
