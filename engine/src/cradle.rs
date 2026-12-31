//! Новый мир котёнка (docs/adr/0039-answer-me.md, глава 5, «Свой сад»). В линзу на него смотрят издали, а когда семечко
//! посажено, сюда прилетают. Всё, у чего есть имя, стоит тут на парящих островках по-настоящему, а чему имени не дали, того
//! ещё нет: видно только контур.
//!
//! Здесь рисунки мест, поющие кубики и слова тех, кто встречает гостя. Земля — в `worldgen::cradle`, правила — в
//! `world::cradle`. На Godot этого мира нет.

pub mod art;
pub mod words;

use crate::{
    art::{Pattern, Style},
    catalog::{Item, PackBlock, Tile},
    echo::{
        song::{step_of, title, Shape, Song, Word, SCALE, SYLLABLES},
        tone,
    },
};
use alloc::{format, string::String, vec::Vec};

/// Сколько клеток в ширину у любого рисунка места.
pub const WIDE: i32 = 17;
/// Как поющие кубики зовут в файлах.
const KEYS: [&str; SCALE.len()] = ["lu", "na", "mi", "ra", "mur", "lya", "vi"];

/// Поющие кубики, по одному на каждый голос гаммы. Есть они только в новом мире.
pub fn blocks() -> Vec<PackBlock> {
    let voices = SCALE.into_iter().zip(KEYS).zip(SYLLABLES);
    let block = |((color, key), syllable): ((u8, &str), &str)| {
        let base = tone(color);
        PackBlock {
            key: key.into(),
            name: format!("Поющий кубик «{syllable}»"),
            solid: true,
            hard: 0.4,
            light: 0.3,
            bouncy: false,
            slippery: false,
            style: Style {
                pattern: Pattern::Glow,
                colors: [base, base.darkened(0.3), base.lightened(0.4)],
            },
            spread: None,
        }
    };
    voices.map(block).collect()
}

/// Кубик, который поёт голосом этого цвета.
pub fn cube(color: u8) -> Tile {
    let step = step_of(color).unwrap_or(0) as u8;
    Tile(Tile::CUSTOM_0.0 + step)
}

/// Он же в лапах у того из семёрки, чей это голос.
pub fn toy(seat: usize) -> Item {
    Item(Item::CUSTOM_0.0 + seat as u16)
}

/// Каким голосом поёт эта клетка. `None` — это не поющий кубик.
pub fn voice(tile: Tile) -> Option<u8> {
    let step = tile.0.checked_sub(Tile::CUSTOM_0.0)?;
    SCALE.get(usize::from(step)).copied()
}

/// Что стоит на островках, от ближних к поляне до дальних: два первых имени, за ними места, которым имени дома не дали, —
/// до них идти недалеко, — а дальше остальные. У места без имени нот нет.
pub fn places(song: &Song) -> Vec<Word> {
    let grove = Word {
        shape: Shape::Grove,
        color: song.color,
        notes: [song.color].repeat(song.beats.into()),
    };
    let mut places: Vec<Word> = [grove].into_iter().chain(song.words.clone()).collect();
    let is_known = |shape: &Shape| places.iter().any(|place| place.shape == *shape);
    let last = Shape::ALL.into_iter().filter(|shape| !is_known(shape));
    let last = last.map(|shape| {
        let named = song.late.iter().find(|word| word.shape == shape);
        named.cloned().unwrap_or(Word {
            shape,
            ..Word::default()
        })
    });
    let last: Vec<Word> = last.collect();
    let near = places.len().min(2);
    places.splice(near..near, last);
    places
}

/// Имя места: «Озеро «Ми-лу»».
pub fn place_title(place: &Word) -> String {
    format!("{} «{}»", place.shape.name(), title(&place.notes))
}

/// Из чего сложено место, ряд за рядом сверху вниз. Последний ряд стоит на траве.
///
/// `A` и `B` — кубики первого и второго слога имени, `=` — доски, `#` — камень, `t` — столбик, сквозь который проходят, `"` —
/// гирлянда, `o` — фонарь, `%` — стекло, `n` — снег, `~` — вода, `p` — дощатая стена позади, точка — ничего.
fn sketch(shape: Shape) -> &'static [&'static str] {
    match shape {
        Shape::Grove => &[
            "......AAAAA......",
            ".....AAAAAAA.....",
            ".....AABAAAA.....",
            ".AAA.AAAAABA.....",
            "AAAAA.AAAAA..AAA.",
            "ABAAA...t...AAAAA",
            ".AAA....t...AAABA",
            "..t.....t....AAA.",
            "..t.....t.....t..",
            "..t.....t.....t..",
            "..t.....t.....t..",
        ],
        Shape::Lake => &[
            "........t........",
            ".......At........",
            "......AAtB.......",
            ".....AAAtBB......",
            "....AAAAtBBB.....",
            "...AAAAAtBBBB....",
            "........t........",
            "........t........",
            "..~~=======~~~...",
            "..~~~=====~~~~...",
        ],
        Shape::Cottage => &[
            "..........##.....",
            ".......A..##.....",
            "......AAA.##.....",
            ".....AAAAA##.....",
            "....AAABAAAA.....",
            "...AAABBBAAAA....",
            "..AAAAABAAAAAA...",
            ".AAAAAAAAAAAAAA..",
            "...=ppppppppp=...",
            "...%ppppoppp.%...",
            "...pppppppppp....",
            "...pppppppppp....",
        ],
        Shape::Market => &[
            "........t........",
            ".......AAA.......",
            ".....ABBABBA.....",
            "...AABBAAABBAA...",
            ".AABBAABBAABBAAA.",
            r#"..t"""""""""""t.."#,
            "..t...........t..",
            "..t...........t..",
            "..t...=====...t..",
            "..t...=o=o=...t..",
        ],
        Shape::Mountain => &[
            "........n........",
            ".......nnn.......",
            "......nAnnn......",
            ".....AAAAnAA.....",
            "....AAABAAAA..n..",
            "...AAAAAAABAAnnn.",
            "..AABAAAAAAAAAAA.",
            ".AAAAAAABAAAABAAA",
            "AAAAAAAAAAAAAAAAA",
        ],
        Shape::Bridge => &[
            "...A.........A...",
            r#"...B"......."B..."#,
            r#"...A.".....".A..."#,
            r#"...A.."""""..A..."#,
            "=================",
            "...B.........B...",
            "..=A.........A=..",
            ".==A.........A==.",
            "===A.........A===",
        ],
        Shape::Gate => &[
            "....AAAAAAAAA....",
            "...ABBBBBBBBBA...",
            "..ABBAAAAAAABBA..",
            "..ABA...o...ABA..",
            "..ABA.......ABA..",
            "..AAA.......AAA..",
            "..ABA.......ABA..",
            "..ABA.......ABA..",
            "..ABA.......ABA..",
            "..AAA.......AAA..",
        ],
        Shape::Beacon => &[
            ".......AAA.......",
            "......%%%%%......",
            "......%.o.%......",
            ".....=======.....",
            "......BBBBB......",
            "......AAAAA......",
            "......BBBBB......",
            "......AA%AA......",
            ".....BBBBBBB.....",
            ".....AAAAAAA.....",
            ".....BppppoB.....",
            ".....ppppppp.....",
            ".....ppppppp.....",
        ],
        Shape::Mill => &[
            "...B.........B...",
            "....B.......B....",
            ".....B..A..B.....",
            "......BAAAB......",
            "......ABABA......",
            "......AABAA......",
            "......ABABA......",
            "......BAAAB......",
            ".....B=====B.....",
            "....B.=p%p=.B....",
            "...B..=ppp=..B...",
            "......ppppp......",
            "......ppppp......",
        ],
    }
}

/// Сколько нижних рядов уходит в землю островка: озеро лежит в ней, а не на ней.
pub fn sunk(shape: Shape) -> i32 {
    if shape == Shape::Lake {
        2
    } else {
        0
    }
}

/// Рядов в рисунке места.
pub fn tall(shape: Shape) -> i32 {
    sketch(shape).len() as i32
}

/// Непустые клетки рисунка: столбец и ряд от левого верхнего угла и что там стоит.
pub fn cells(shape: Shape) -> impl Iterator<Item = (i32, i32, Brick)> {
    (0..).zip(sketch(shape)).flat_map(|(y, row)| {
        let signs = (0..).zip(row.bytes());
        signs.filter_map(move |(x, sign)| Some((x, y, Brick::read(sign)?)))
    })
}

/// Клетка рисунка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Brick {
    /// Поющий кубик: первый слог имени или второй.
    First,
    Second,
    Block(Tile),
    /// Стена позади: сквозь неё ходят.
    Back,
}

impl Brick {
    fn read(sign: u8) -> Option<Self> {
        Some(Self::Block(match sign {
            b'A' => return Some(Self::First),
            b'B' => return Some(Self::Second),
            b'p' => return Some(Self::Back),
            b'=' => Tile::PLANKS,
            b'#' => Tile::STONE,
            b't' => Tile::TREE,
            b'"' => Tile::GARLAND,
            b'o' => Tile::LIGHT_CRYSTAL,
            b'%' => Tile::GLASS,
            b'n' => Tile::SNOW,
            b'~' => Tile::WATER,
            _ => return None,
        }))
    }

    /// Какой блок тут встанет, если у места такое имя. `None` — только стена позади.
    pub fn tile(self, notes: &[u8]) -> Option<Tile> {
        let first = notes.first().copied().unwrap_or(1);
        match self {
            Self::First => Some(cube(first)),
            Self::Second => Some(cube(notes.get(1).copied().unwrap_or(first))),
            Self::Block(tile) => Some(tile),
            Self::Back => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    #[test]
    fn every_place_has_a_drawing_that_stands_on_its_isle() {
        for shape in Shape::ALL {
            let rows = sketch(shape);
            let is_even = rows.iter().all(|row| row.len() == WIDE as usize);
            assert!(is_even && rows.len() <= 13, "{shape:?}");
            let signs = rows.iter().flat_map(|row| row.bytes());
            let mut unknown = signs.filter(|&sign| sign != b'.' && Brick::read(sign).is_none());
            assert_eq!(unknown.next(), None, "{shape:?}");
            // У имени два голоса, и оба видно, а внизу есть на чём стоять.
            let bricks: Vec<Brick> = cells(shape).map(|(.., brick)| brick).collect();
            assert!(
                bricks.contains(&Brick::First) && bricks.contains(&Brick::Second),
                "{shape:?}"
            );
            assert!(
                cells(shape).any(|(_, y, _)| y == tall(shape) - 1),
                "{shape:?}"
            );
        }
    }

    #[test]
    fn a_cube_knows_its_voice_and_nothing_else_sings() {
        for (seat, color) in SCALE.into_iter().enumerate() {
            assert_eq!(voice(cube(color)), Some(color));
            assert_eq!(
                cube(color).0 - Tile::CUSTOM_0.0,
                (toy(seat).0 - Item::CUSTOM_0.0) as u8
            );
        }
        assert_eq!(voice(Tile::PLANKS), None);
        assert_eq!(voice(Tile(Tile::CUSTOM_0.0 + 7)), None);
        assert_eq!(blocks().len(), SCALE.len());
        assert_eq!(blocks()[4].name, "Поющий кубик «Мур»");
    }

    #[test]
    fn nameless_places_are_near_and_named_ones_keep_their_order() {
        let mut song = Song::default();
        (song.color, song.beats) = (1, 3);
        assert_eq!(places(&song).len(), Shape::ALL.len());
        for (shape, color) in [(Shape::Mill, 2), (Shape::Lake, 4), (Shape::Gate, 3)] {
            assert!(song.remember(shape));
            assert!(song.learn(shape, color, &[color, 1]));
        }
        let places = places(&song);
        let shapes: Vec<Shape> = places.iter().map(|place| place.shape).collect();
        assert_eq!(shapes[..2], [Shape::Grove, Shape::Mill]);
        assert_eq!(shapes[7..], [Shape::Lake, Shape::Gate]);
        let is_named: Vec<bool> = places.iter().map(|place| !place.notes.is_empty()).collect();
        assert_eq!(
            is_named,
            [[true; 2].as_slice(), &[false; 5], &[true; 2]].concat()
        );
        assert_eq!(place_title(&places[0]), "Роща «Лу-лу-лу»");
        assert_eq!(places[1].notes, vec![2, 1]);
    }
}
