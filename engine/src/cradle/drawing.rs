//! Что котёнок рисует сам (docs/adr/0039-answer-me.md, глава 5, «Котёнок строит сам»). Ночью он повторял за котиком тенью, а в
//! новом мире повторяет наяву: уголок двора, где построено больше всего, или то, что ему приснилось, если дома повторять
//! нечего. Рисунок стоит пунктиром и ждёт имени, как любое место без имени.

use super::WIDE;
use crate::{
    catalog::Tile,
    state::State,
    terrain::{HEIGHT, WIDTH},
    worldgen::{Area, Cell},
};
use alloc::{string::String, vec, vec::Vec};

/// Рядов в уголке не больше.
const ROWS: i32 = 11;
/// Меньше построенных клеток — повторять ещё нечего.
const ENOUGH: i32 = 12;
/// Столько построенных клеток в самый раз: домик с окнами лучше сплошной стены.
const FULL: i32 = 130;

/// Рисунок котёнка.
#[derive(Clone, Debug, PartialEq, State)]
pub enum Drawing {
    Corner(Corner),
    /// Сон, номер в [`DREAMS`].
    Dream(u8),
}

/// Уголок двора, который котёнок повторил: левая верхняя клетка окна, в которое он смотрел, и ряды рисунка.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Corner {
    pub from: Cell,
    pub rows: Vec<String>,
}

/// Что котик поставил в клетке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Stuff {
    Tile(Tile),
    /// Стена позади.
    Back,
}

/// Что снится котёнку: то же, что его сёстрам и братьям на звёздах.
const DREAMS: [(&str, &[&str]); 7] = [
    (
        "Лапа",
        &[
            "...AA...AA...AA..",
            "..AAAA.AAAA.AAAA.",
            "..ABBA.ABBA.ABBA.",
            "..ABBAAABBAAABBA.",
            "..AAAAAAAAAAAAAA.",
            "...AAABBBBBBAAA..",
            "...AABBBBBBBBAA..",
            "...AABBBBBBBBAA..",
            "....AABBBBBBAA...",
            ".....AAAAAAAA....",
            ".....AAAAAAAA....",
        ],
    ),
    (
        "Рыба",
        &[
            "B......AAAAA.....",
            "BB...AAABAAAAA...",
            "BBB.AAABBAAAoAA..",
            ".BBAAABBBAAAAAAA.",
            "BBB.AAABBAAAAAA..",
            "BB...AAABAAAAA...",
            "B......AAAAA.....",
            ".......t...t.....",
            ".......t...t.....",
        ],
    ),
    (
        "Клубок",
        &[
            "....AAAAAAA......",
            "..AABBAAABBAA....",
            ".AABBAAABBAAAA...",
            ".ABBAAABBAAABA...",
            "ABBAAABBAAABBAA..",
            "ABAAABBAAABBAAA..",
            "AAAABBAAABBAAAA..",
            ".AABBAAABBAAAA...",
            ".AABAAABBAAABA...",
            "..AAAABBAAABA....",
            "....AAAAAAABBBBBB",
        ],
    ),
    (
        "Котолёт",
        &[
            "....A.......A....",
            "....AA.....AA....",
            "....AAAAAAAAA....",
            "...AAAAAAAAAAA...",
            "...AAA%%%%%AAA...",
            "...AAA%%o%%AAA...",
            "...AAA%%%%%AAA...",
            "...AAAAAAAAAAA...",
            "...BBBBBBBBBBB...",
            "..BAAAAAAAAAAAB..",
            ".BBBAAAAAAAAABBB.",
            ".BB...A...A...BB.",
        ],
    ),
    (
        "Колокольчик",
        &[
            ".......BBB.......",
            ".......B.B.......",
            ".......AAA.......",
            ".....AAAAAAA.....",
            "....AAAAAAAAA....",
            "....AAAAAAAAA....",
            "....BBBBBBBBB....",
            "...AAAAAAAAAAA...",
            "...AAAAAAAAAAA...",
            "..AAAAAAAAAAAAA..",
            ".......BoB.......",
            "........t........",
        ],
    ),
    (
        "Звезда",
        &[
            "........A........",
            ".......AAA.......",
            ".......ABA.......",
            "......AABAA......",
            "AAAAAAABBBAAAAAAA",
            ".AAAABBBoBBBAAAA.",
            "...AAABBBBBAAA...",
            "....AAABBBAAA....",
            "....AAAABAAAA....",
            "...AAAA...AAAA...",
            "...AA.......AA...",
        ],
    ),
    (
        "Носок",
        &[
            "....BBBBBBBB.....",
            "....BBBBBBBB.....",
            ".....AAAAAA......",
            ".....BBBBBB......",
            ".....AAAAAA......",
            ".....BBBBBB......",
            ".....AAAAAA......",
            ".....BBBBBBB.....",
            "....BAAAAAAAAA...",
            "....BBAAAAAAABB..",
            ".....BAAAAAABBB..",
        ],
    ),
];
/// Сколько у него разных снов.
pub const NIGHTS: usize = DREAMS.len();

impl Drawing {
    /// Как это зовут, пока у рисунка нет имени.
    pub fn name(&self) -> &'static str {
        match self {
            Self::Corner(_) => "Уголок",
            Self::Dream(night) => dream(*night).0,
        }
    }

    pub(super) fn rows(&self) -> impl Iterator<Item = &str> {
        let (corner, dream) = match self {
            Self::Corner(corner) => (&corner.rows[..], &[][..]),
            Self::Dream(night) => (&[][..], dream(*night).1),
        };
        let corner = corner.iter().map(String::as_str);
        corner.chain(dream.iter().copied())
    }

    /// Чем его помнят дома: откуда он, а у сна — его номер за краем карты.
    pub fn sign(&self) -> Cell {
        match self {
            Self::Corner(corner) => corner.from,
            Self::Dream(night) => Cell {
                x: -1,
                y: (*night).into(),
            },
        }
    }
}

/// Что котёнок видит из этой клетки.
fn window(Cell { x, y }: Cell) -> Area {
    let (w, h) = (WIDE, ROWS);
    Area { x, y, w, h }
}

fn dream(night: u8) -> (&'static str, &'static [&'static str]) {
    DREAMS[usize::from(night) % NIGHTS]
}

impl Corner {
    /// Рисунок из файла. `None` — такого котёнок нарисовать не мог.
    pub fn read(from: Cell, rows: Vec<String>) -> Option<Self> {
        let is_whole = |row: &String| {
            let mut signs = row.bytes();
            row.len() == WIDE as usize && signs.all(|sign| b"AB=#%o\"np.".contains(&sign))
        };
        let fits = (1..=ROWS as usize).contains(&rows.len()) && rows.iter().all(is_whole);
        fits.then_some(Self { from, rows })
    }

    /// Уголок, где построено больше всего. `drawn` — те, что котёнок уже повторил: что в них стоит, второй раз не считаем.
    /// `camp` — столбец лагеря: из двух одинаковых берут тот, что ближе. `None` — повторять нечего.
    pub fn find(built: &[(Cell, Stuff)], drawn: &[Cell], camp: i32) -> Option<Self> {
        let windows: Vec<Area> = drawn.iter().map(|&from| window(from)).collect();
        let fresh = built.iter().map(|(cell, _)| cell).filter(|Cell { x, y }| {
            let mut windows = windows.iter();
            !windows.any(|window| window.contains(*x, *y))
        });
        // Сколько построено левее и выше: счёт по любому окну виден по четырём его углам.
        let wide = WIDTH + 1;
        let mut sums = vec![0_i32; wide * (HEIGHT + 1)];
        for Cell { x, y } in fresh {
            sums[(*y as usize + 1) * wide + *x as usize + 1] += 1;
        }
        for i in wide..sums.len() {
            if i % wide != 0 {
                sums[i] += sums[i - 1] + sums[i - wide] - sums[i - wide - 1];
            }
        }
        let sum = |x: i32, y: i32| sums[y as usize * wide + x as usize];
        let mut best = None;
        for y in 0..=HEIGHT as i32 - ROWS {
            for x in 0..=WIDTH as i32 - WIDE {
                let (right, low) = (x + WIDE, y + ROWS);
                let count = sum(right, low) + sum(x, y) - sum(right, y) - sum(x, low);
                if count < ENOUGH {
                    continue;
                }
                let score = (count.min(2 * FULL - count), -(x + WIDE / 2 - camp).abs());
                if best.is_none_or(|(other, _)| score > other) {
                    best = Some((score, Cell { x, y }));
                }
            }
        }
        let (_, from) = best?;
        Self::draw(built, from)
    }

    /// Нарисовать то, что стоит в окне. Из чего построено больше всего, то и поёт первым слогом имени, из чего поменьше —
    /// вторым.
    fn draw(built: &[(Cell, Stuff)], from: Cell) -> Option<Self> {
        let window = window(from);
        let inside = built
            .iter()
            .filter(|(Cell { x, y }, _)| window.contains(*x, *y));
        let mut walls: Vec<(Tile, usize)> = Vec::new();
        for (_, stuff) in inside.clone() {
            let Some(tile) = stuff.wall() else {
                continue;
            };
            match walls.iter_mut().find(|(other, _)| *other == tile) {
                Some((_, count)) => *count += 1,
                None => walls.push((tile, 1)),
            }
        }
        walls.sort_by_key(|&(tile, count)| (core::cmp::Reverse(count), tile.0));
        let mut rows = vec![[b'.'; WIDE as usize]; ROWS as usize];
        for (Cell { x, y }, stuff) in inside {
            let place = &mut rows[(y - from.y) as usize][(x - from.x) as usize];
            *place = stuff.sign(&walls);
        }
        // Построено из чего-то одного — второй голос у крыши.
        if walls.len() < 2 {
            for x in 0..WIDE as usize {
                if let Some(roof) = rows.iter_mut().find(|row| row[x] != b'.') {
                    roof[x] = b'B';
                }
            }
        }
        // Лишнего неба вокруг не берём, а сам рисунок стоит посередине.
        let is_bare = |row: &[u8; WIDE as usize]| row.iter().all(|&sign| sign == b'.');
        let top = rows.iter().position(|row| !is_bare(row))?;
        let low = rows.iter().rposition(|row| !is_bare(row))?;
        let rows = &rows[top..=low];
        let is_used = |x: &usize| rows.iter().any(|row| row[*x] != b'.');
        let left = (0..WIDE as usize).find(is_used)?;
        let right = (0..WIDE as usize).rfind(is_used)?;
        let wide = right + 1 - left;
        let aside = (WIDE as usize - wide) / 2;
        let row = |row: &[u8; WIDE as usize]| {
            let mut centered = [b'.'; WIDE as usize];
            centered[aside..aside + wide].copy_from_slice(&row[left..=right]);
            centered.iter().map(|&sign| char::from(sign)).collect()
        };
        Some(Self {
            from,
            rows: rows.iter().map(row).collect(),
        })
    }
}

impl Stuff {
    /// Из чего сложена стена. Окна, фонари, гирлянды, снег и двери — не стена.
    fn wall(self) -> Option<Tile> {
        match self {
            Self::Tile(tile) if plain(tile).is_none() => Some(tile),
            _ => None,
        }
    }

    /// Каким знаком это рисует котёнок. `walls` — из чего тут построено, начиная с главного.
    fn sign(self, walls: &[(Tile, usize)]) -> u8 {
        let Self::Tile(tile) = self else {
            return b'p';
        };
        if let Some(sign) = plain(tile) {
            // Стены в уголке из одних окон нет: поют они.
            return if walls.is_empty() && sign == b'%' {
                b'A'
            } else {
                sign
            };
        }
        match walls.iter().position(|(other, _)| *other == tile) {
            Some(0) => b'A',
            Some(1) => b'B',
            _ if tile == Tile::PLANKS => b'=',
            _ => b'#',
        }
    }
}

/// Знак того, что остаётся собой: окна, фонаря, гирлянды и снега. Дверь — проём.
fn plain(tile: Tile) -> Option<u8> {
    Some(match tile {
        Tile::GLASS | Tile::ATOM_GLASS | Tile::ICE | Tile::CRYSTAL_BLOCK => b'%',
        Tile::LIGHT_CRYSTAL => b'o',
        Tile::GARLAND => b'"',
        Tile::SNOW | Tile::SNOW_HALF | Tile::SNOW_RAMP_L | Tile::SNOW_RAMP_R => b'n',
        Tile::DOOR | Tile::DOOR_OPEN | Tile::AIRLOCK | Tile::AIRLOCK_OPEN => b'.',
        Tile::LIGHT_DOOR | Tile::LIGHT_DOOR_OPEN => b'.',
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cradle::{Brick, Model};

    /// Что построено, по рисунку: `=` — доски, `#` — камень, `%` — окно, `|` — дверь, `p` — стена позади.
    fn yard(at: Cell, rows: &[&str]) -> Vec<(Cell, Stuff)> {
        let stuff = |sign| match sign {
            b'=' => Some(Stuff::Tile(Tile::PLANKS)),
            b'#' => Some(Stuff::Tile(Tile::STONE)),
            b'%' => Some(Stuff::Tile(Tile::GLASS)),
            b'|' => Some(Stuff::Tile(Tile::DOOR)),
            b'*' => Some(Stuff::Tile(Tile::ROOF)),
            b'p' => Some(Stuff::Back),
            _ => None,
        };
        let cells = (0..).zip(rows).flat_map(|(down, row)| {
            let signs = (0..).zip(row.bytes());
            signs.filter_map(move |(right, sign)| {
                let cell = Cell {
                    x: at.x + right,
                    y: at.y + down,
                };
                Some((cell, stuff(sign)?))
            })
        });
        cells.collect()
    }

    const HOUSE: [&str; 6] = [
        "...***...",
        "..*****..",
        ".=======.",
        ".=p%p%p=.",
        ".=ppppp|.",
        ".=ppppp|.",
    ];

    #[test]
    fn a_house_is_copied_with_its_windows_and_door() {
        let at = Cell { x: 300, y: 60 };
        let corner = Corner::find(&yard(at, &HOUSE), &[], 320).unwrap();
        let rows = [
            ".......BBB.......",
            "......BBBBB......",
            ".....AAAAAAA.....",
            ".....Ap%p%pA.....",
            ".....Appppp......",
            ".....Appppp......",
        ];
        assert_eq!(corner.rows, rows);
        let read = Corner::read(corner.from, corner.rows.clone());
        assert_eq!(read, Some(corner));
    }

    #[test]
    fn a_house_of_one_kind_still_has_two_voices() {
        let at = Cell { x: 100, y: 70 };
        let corner = Corner::find(&yard(at, &["=====", "=...=", "=====", "=...="]), &[], 320);
        assert_eq!(
            corner.unwrap().rows,
            [
                "......BBBBB......",
                "......A...A......",
                "......AAAAA......",
                "......A...A......",
            ]
        );
    }

    #[test]
    fn a_little_is_not_a_corner_and_the_same_one_is_not_copied_twice() {
        let at = Cell { x: 300, y: 60 };
        assert_eq!(Corner::find(&yard(at, &["====", "===="]), &[], 320), None);
        assert_eq!(Corner::find(&[], &[], 320), None);
        let mut built = yard(at, &HOUSE);
        let first = Corner::find(&built, &[], 320).unwrap();
        assert_eq!(Corner::find(&built, &[first.from], 320), None);
        // Построил ещё что-то в стороне — котёнок повторит и это.
        let tower = Cell { x: 340, y: 50 };
        built.extend(yard(tower, &["###", "#.#", "#.#", "###", "#.#", "#.#"]));
        let second = Corner::find(&built, &[first.from], 320).unwrap();
        assert!((tower.x - WIDE + 3..=tower.x).contains(&second.from.x));
        assert_eq!(second.rows[0], ".......BBB.......");
    }

    #[test]
    fn a_house_is_better_than_a_solid_wall() {
        let wall = yard(Cell { x: 100, y: 60 }, &["#################"; 11]);
        let house = ["=================", "=ppppppppppppppp="].repeat(5);
        let house = yard(Cell { x: 400, y: 60 }, &house);
        let built: Vec<_> = wall.into_iter().chain(house).collect();
        assert!(Corner::find(&built, &[], 320).unwrap().from.x > 300);
    }

    #[test]
    fn a_broken_file_is_not_a_drawing() {
        let at = Cell { x: 1, y: 1 };
        let tall = |row: &str, tall| Corner::read(at, vec![String::from(row); tall]);
        assert!(tall("AAAAAAAAAAAAAAAAA", 11).is_some());
        for bad in [
            "A",
            "AAAAAAAAAAAAAAAA~",
            "AAAAAAAAAAAAAAAAt",
            "ААААААААААААААААА",
        ] {
            assert_eq!(tall(bad, 1), None, "{bad}");
        }
        for wrong in [0, 12] {
            assert_eq!(tall("AAAAAAAAAAAAAAAAA", wrong), None);
        }
    }

    #[test]
    fn every_dream_stands_on_its_isle_and_has_two_voices() {
        for night in 0..NIGHTS as u8 {
            let model = Model::Own(Drawing::Dream(night));
            let (name, rows) = dream(night);
            assert_eq!(model.name(), name);
            let is_even = rows.iter().all(|row| row.len() == WIDE as usize);
            assert!(is_even && rows.len() <= 13, "{name}");
            let known = rows.iter().flat_map(|row| row.bytes());
            assert!(
                known.into_iter().all(|sign| b"ABo%t.".contains(&sign)),
                "{name}"
            );
            let bricks: Vec<Brick> = model.cells().map(|(.., brick)| brick).collect();
            assert!(
                bricks.contains(&Brick::First) && bricks.contains(&Brick::Second),
                "{name}"
            );
            assert!(
                model.cells().any(|(_, y, _)| y == model.tall() - 1),
                "{name}"
            );
        }
    }
}
