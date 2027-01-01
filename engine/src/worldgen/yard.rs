//! Двор у Большого дерева над лагерем (ADR-012). Встаёт только на лугу.

use super::lakes::Lake;
use super::{Area, Cell, Machine, World, H, W};
use crate::catalog::Item;
use crate::inventory::Stack;
use crate::terrain::{tile::*, Biome};

/// Рисунок сверху вниз из scripts/world/home_yard.gd. L — листва, T — кора, p — доски,
/// R — черепица, o — гирлянда, G — стекло. Фоны: w — дощатая стенка, h — дупло,
/// C — сундук с гостинцами у той же стенки. Пробел не трогаем.
const ROWS: [&str; 23] = [
    "          LLLLLLLLLLL          ",
    "    LLLLLLLLLLoLLLLLLLLLLLL    ",
    "  LLLLLLLLLLLLLLLLLLoLLLLLLLL  ",
    " LLLLLLoLLLLLLLLLLLLLLLLoLLLLL ",
    "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL",
    "LLLLLLLLLoLLLLLLLLLLLLLLLLLLLLL",
    "LLoLLLLLLLLL     TLLLLLLLLLoLLL",
    " LLLRRRRLLL      TLLLLLoLLLLLL ",
    " LRRRRRRRRL TTTTTTLLLLLLLLLLL  ",
    " RRRRRRRRRR TTTTTT LoLLLLLL    ",
    "  pwwowwwpo  TTTTT             ",
    "  Gwwwwww    TTTTT             ",
    "  pwCwwww    TTTTT             ",
    "  ppppppppp  TTTTT             ",
    "         TThTTTTTT             ",
    "             TTTTT             ",
    "             TTTTT             ",
    "             ThhhT             ",
    "             hhhhh             ",
    "             hhhhh             ",
    "             hhhhh             ",
    "             hhhhh             ",
    "             hhhhh             ",
];
/// Коды World.SHEATH_PLANK и SHEATH_HOLLOW.
const PLANK: u8 = 2;
const HOLLOW: u8 = 3;
/// HomeYard.GIFTS.
const GIFTS: [(Item, u32); 4] = [
    (Item::APPLE, 6),
    (Item::FIREWORK, 6),
    (Item::SEED_APPLE, 2),
    (Item::LAMP, 4),
];

/// Рядов в рисунке, нижний — на настиле лагеря.
pub(crate) const HEIGHT: i32 = ROWS.len() as i32;

/// Высоты, где посреди ствола стоит кора: все три на месте — дерево стоит.
const TRUNK: [i32; 3] = [6, 9, 13];
/// Иначе дерево узнают по рисунку, пока цела хотя бы четверть его клеток.
const KEEP: usize = 4;

/// Клетки рисунка над лагерем и их символы.
fn drawing(camp: Cell) -> impl Iterator<Item = (Cell, u8)> {
    (0..).zip(ROWS).flat_map(move |(r, row)| {
        let y = camp.y - (HEIGHT - 1 - r);
        (0..).zip(row.bytes()).map(move |(i, symbol)| {
            (
                Cell {
                    x: camp.x - 15 + i,
                    y,
                },
                symbol,
            )
        })
    })
}

/// Рамка всего рисунка (`HomeYard.rect`).
pub(crate) fn area(camp: Cell) -> Area {
    Area {
        x: camp.x - 15,
        y: camp.y - (HEIGHT - 1),
        w: ROWS[0].len() as i32,
        h: HEIGHT,
    }
}

/// Макушка: где стоит герой на верху ствола, и клетка над ним (`HomeYard.top_rect`).
pub(crate) fn top(camp: Cell) -> Area {
    Area {
        x: camp.x - 3,
        y: camp.y - 16,
        w: 5,
        h: 2,
    }
}

/// Стоит ли над лагерем Большое дерево (`World.yard_stands`). В старом файле его нет,
/// а игрок мог разобрать его или устроить в стволе комнату.
pub(crate) fn stands(camp: Cell, biome: Biome, tile: impl Fn(i32, i32) -> u8) -> bool {
    if TRUNK.iter().all(|h| tile(camp.x, camp.y - h) == BARK) {
        return true;
    }
    let own = |id| matches!(id, BARK | FOLIAGE | PLANKS | ROOF | GARLAND | GLASS);
    let (mut all, mut kept) = (0, 0);
    for (Cell { x, y }, symbol) in drawing(camp) {
        if b"LTpRoG".contains(&symbol) && (0..W).contains(&x) && (0..H).contains(&y) {
            all += 1;
            kept += usize::from(own(tile(x, y)));
        }
    }
    biome == Biome::Meadow && all > 0 && kept * KEEP >= all
}

impl World {
    pub(super) fn place_yard(&mut self) {
        let camp = self.camp;
        if self.biome != Biome::Meadow || camp.y - HEIGHT + 1 < 2 {
            return;
        }
        for (Cell { x, y }, symbol) in drawing(camp) {
            let material = match symbol {
                b' ' => continue,
                b'w' | b'C' | b'h' => {
                    // За фоном клетка остаётся прежней: воздух или вещь лагеря.
                    let back = if symbol == b'h' { HOLLOW } else { PLANK };
                    self.backs.push((Cell { x, y }, back));
                    if symbol == b'C' {
                        let gifts = GIFTS.map(|(item, count)| Stack::new(item, count));
                        let gifts = Machine::Chest {
                            items: gifts.to_vec(),
                            permanent: false,
                        };
                        self.place_machine(Cell { x, y }, gifts);
                    }
                    continue;
                }
                b'L' => FOLIAGE,
                b'T' => BARK,
                b'p' => PLANKS,
                b'R' => ROOF,
                b'o' => GARLAND,
                _ => GLASS,
            };
            if !solid(self.tile(x, y)) {
                self.set(x, y, material);
            }
        }
        // Батут слева от лагеря и лужа с рыбкой на настиле.
        let Cell { x: middle, y: top } = crate::yard::trampoline(camp);
        for x in middle - 1..=middle + 1 {
            self.set(x, top, RUBBER);
            self.set(x, top + 1, RUBBER);
        }
        self.set(camp.x - 8, camp.y, WATER);
        self.set(camp.x - 7, camp.y, WATER);
        self.lakes.push(Lake {
            x: camp.x - 8,
            w: 2,
            y: camp.y,
            depth: 1,
            fish: Some(3),
        });
        self.has_yard = true;
    }
}
