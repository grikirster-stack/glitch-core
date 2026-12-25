//! Двор у Большого дерева над лагерем (ADR-012). Встаёт только на лугу.

use super::lakes::Lake;
use super::{Cell, Machine, World};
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

impl World {
    pub(super) fn place_yard(&mut self) {
        let camp = self.camp;
        let height = ROWS.len() as i32;
        if self.biome != Biome::Meadow || camp.y - height + 1 < 2 {
            return;
        }
        for (r, row) in (0..).zip(ROWS) {
            for (i, symbol) in (0..).zip(row.bytes()) {
                let (x, y) = (camp.x - 15 + i, camp.y - (height - 1 - r));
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
        }
        // Батут слева от лагеря и лужа с рыбкой на настиле.
        for x in camp.x - 17..=camp.x - 15 {
            self.set(x, camp.y + 1, RUBBER);
            self.set(x, camp.y + 2, RUBBER);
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
