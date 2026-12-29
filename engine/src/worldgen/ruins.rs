//! Шаг 8: семь погребённых мастерских с терминалами и тайниками.
//! Комната вырезается в породе, а ход ведёт в пещеру, а не на траву.

use super::hidden::Hollow;
use super::{clamp, index, Cell, Machine, Terminal, World, CAMP, H, W};
use crate::catalog::{balance::ELYTRA_RUIN_CHANCE, Item};
use crate::inventory::Stack;
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::tile::*;
use alloc::{vec, vec::Vec};

const COUNT: usize = 7;
/// Пять рядов воздуха между полом и потолком.
const ROOM: i32 = 5;
/// Пол не ближе к самой низкой траве над комнатой.
const COVER: i32 = 9;
const DEPTH_SALT: i64 = 0x4255_5259;
const LOOT_SALT: i64 = 0x5255_4e53;
const RARE_SALT: i64 = 0x454c_5954;

/// Предмет, от и до. Строка — роль хозяина, номера как в [`crate::lore::ROLES`].
const LOOT: [[(Item, i32, i32); 6]; 7] = [
    [
        (Item::CRYSTAL, 2, 4),
        (Item::GLASS, 2, 4),
        (Item::IRON_INGOT, 3, 6),
        (Item::COPPER_INGOT, 2, 4),
        (Item::LAMP, 1, 3),
        (Item::COLLECTOR, 1, 1),
    ],
    [
        (Item::COPPER_INGOT, 4, 8),
        (Item::IRON_INGOT, 4, 8),
        (Item::COAL, 4, 8),
        (Item::GLASS, 2, 6),
        (Item::BURNER, 1, 1),
        (Item::CHEST, 1, 1),
    ],
    [
        (Item::SCRAP, 4, 10),
        (Item::GLASS, 3, 6),
        (Item::SAND, 4, 8),
        (Item::LAMP, 1, 2),
        (Item::CRYSTAL, 1, 3),
        (Item::COAL, 2, 4),
    ],
    [
        (Item::COPPER_ORE, 6, 12),
        (Item::IRON_ORE, 6, 12),
        (Item::CRYSTAL, 2, 5),
        (Item::COAL, 6, 12),
        (Item::STONE, 6, 12),
        (Item::IRON_INGOT, 2, 4),
    ],
    [
        (Item::COPPER_INGOT, 3, 6),
        (Item::CRYSTAL, 2, 5),
        (Item::GLASS, 2, 4),
        (Item::IRON_INGOT, 2, 4),
        (Item::PHAROS, 1, 1),
        (Item::COLLECTOR, 1, 1),
    ],
    [
        (Item::COAL, 8, 16),
        (Item::CRYSTAL, 1, 2),
        (Item::IRON_INGOT, 3, 6),
        (Item::GLASS, 2, 4),
        (Item::BURNER, 1, 1),
        (Item::LAMP, 1, 3),
    ],
    [
        (Item::IRON_INGOT, 3, 6),
        (Item::COPPER_INGOT, 3, 6),
        (Item::GLASS, 2, 6),
        (Item::CHEST, 1, 2),
        (Item::COAL, 4, 8),
        (Item::STONE, 4, 8),
    ],
];

/// Комната занимает столбцы cx ± half, стальной пол лежит в ряду floor.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Ruin {
    pub cx: i32,
    pub half: i32,
    pub floor: i32,
    pub chest: Cell,
    /// Таблички нет, если в мире из старого файла этой руины не нашлось.
    pub sign: Option<Cell>,
}

/// Место комнаты до постройки. Дверь слева (-1) или справа (1), link — воздух пещеры.
struct Spot {
    cx: i32,
    half: i32,
    floor: i32,
    door: i32,
    link: Option<Cell>,
}

impl Spot {
    fn door_x(&self) -> i32 {
        self.cx + self.door * self.half
    }
}

impl World {
    pub(super) fn place_ruins(&mut self, rng: &mut Rng) {
        let hollow = self.sky_hollow();
        for i in 0..COUNT {
            let middle = (i as f64 + 0.5) / COUNT as f64 * f64::from(W);
            let mut cx = clamp(middle as i32 + rng.int(-18, 18), 12, W - 20);
            // Мимо площадки лагеря.
            if (cx - CAMP).abs() < 34 {
                cx = clamp(cx + 44, 12, W - 20);
            }
            self.place_ruin(cx, rng, i, hollow);
        }
    }

    fn place_ruin(&mut self, cx: i32, rng: &mut Rng, i: usize, hollow: Option<Hollow>) {
        let half = rng.int(3, 6);
        // Когда-то руины стояли на траве, и здесь выбиралась высота каждой стены.
        // Числа тратим по-прежнему, иначе сдвинется остальной мир.
        for _ in 0..=2 * half {
            rng.int(1, 3);
        }
        let scrap = [(); 4].map(|()| rng.int(-half, half));
        let mut spot = self.bury(cx, half, i, hollow);
        let base = spot.floor;
        self.carve_room(&spot);
        self.link(&mut spot);
        self.plug_pits(&spot);

        // Нижний ряд: окна через клетку, лампа в центре, терминал у правой стены.
        for x in [cx - half + 1, cx - half + 3, cx - half + 5] {
            if x < cx + half {
                self.set(x, base - 1, GLASS);
            }
        }
        self.set(cx, base - 1, LIGHT_CRYSTAL);
        let desk = (cx + half - 1).min(W - 2);
        self.set(desk, base - 1, TERMINAL);
        for y in base - 3..base - 1 {
            if solid(self.tile(desk, y)) {
                self.set(desk, y, AIR);
            }
        }
        self.terminals.push(Terminal {
            cell: Cell {
                x: desk,
                y: base - 1,
            },
            chapter: Some(2 + i as u8),
        });
        for dx in scrap {
            let x = clamp(cx + dx, cx - half + 1, cx + half - 1);
            if self.tile(x, base - 1) == AIR {
                self.set(x, base - 1, SCRAP_ORE);
            }
        }
        self.place_cache(i, &spot);
    }

    fn bury(&self, cx: i32, half: i32, i: usize, hollow: Option<Hollow>) -> Spot {
        let n = i as i32;
        let seed = (self.seed ^ DEPTH_SALT).wrapping_add(i64::from(n) * 7919);
        let mut rng = Rng::new(seed);
        let top = self.top(cx);
        // Две первые руины неглубоко, до остальных надо спускаться.
        let (from, to, step) = if i < 2 { (8, 18, 2) } else { (22, 62, 4) };
        let want = top + rng.int(from, to) + n % 5 * step;
        // На склоне считаем от самой низкой травы над комнатой. Под небесным
        // островом земля потом опустится до дна ложбины.
        let mut low = top;
        for x in cx - half - 1..=cx + half + 1 {
            low = low.max(self.top(x));
            if let Some(hollow) = hollow {
                if (hollow.left..=hollow.right).contains(&x) {
                    low = low.max(hollow.ground);
                }
            }
        }
        let bottom = H - 8;
        let mut floor = clamp(want.max(low + COVER), top + 7, bottom);
        // Соседние руины не лежат на одной глубине.
        if let Some(prev) = self.ruins.last() {
            if (floor - prev.floor).abs() < 6 {
                let shift = if floor <= prev.floor { 8 } else { -8 };
                floor = clamp(floor + shift, low + COVER, bottom);
            }
        }
        let door = if rng.randf() < 0.5 { -1 } else { 1 };
        let mut spot = Spot {
            cx,
            half,
            floor,
            door,
            link: None,
        };
        spot.link = self.nearest_cave(&spot);
        // Ход, который вышел бы на траву, опускаем вместе с комнатой.
        for _ in 0..6 {
            match spot.link {
                Some(cave) if self.opens_to_grass(&spot, cave) => {
                    spot.floor = (spot.floor + 8).min(bottom);
                    spot.link = self.nearest_cave(&spot);
                }
                _ => break,
            }
        }
        spot
    }

    fn nearest_cave(&self, spot: &Spot) -> Option<Cell> {
        self.cave_beside(spot, spot.door)
            .or_else(|| self.cave_beside(spot, -spot.door))
    }

    /// Ближайший воздух сбоку от комнаты, не у поверхности.
    fn cave_beside(&self, spot: &Spot, side: i32) -> Option<Cell> {
        let edge = spot.cx + side * (spot.half + 1);
        let row = spot.floor - 2;
        let mut best = None;
        let mut nearest = 999;
        for dx in 1..=28 {
            let x = edge + side * dx;
            if !(2..W - 2).contains(&x) {
                continue;
            }
            for y in row - 8..=row + 8 {
                let distance = dx + (y - row).abs();
                if y > self.top(x) + 4 && y < H - 5 && distance < nearest && self.tile(x, y) == AIR
                {
                    nearest = distance;
                    best = Some(Cell { x, y });
                }
            }
        }
        best
    }

    fn opens_to_grass(&self, spot: &Spot, cave: Cell) -> bool {
        let (x0, y0) = (spot.door_x(), spot.floor - 2);
        let step = if cave.x >= x0 { 1 } else { -1 };
        let span = (cave.x - x0).abs();
        for i in 0..=span {
            let x = x0 + i * step;
            if !(1..W - 1).contains(&x) {
                break;
            }
            let y = if span == 0 {
                y0
            } else {
                y0 + (cave.y - y0) * i / span
            };
            let grass = self.top(x);
            if y <= grass + 3 || (y <= grass + 5 && self.tile(x, y) == AIR) {
                return true;
            }
        }
        false
    }

    /// Стальной пол, панельные стены и потолок. Снаружи закрываем воду и лаву камнем.
    fn carve_room(&mut self, spot: &Spot) {
        let (left, right) = (spot.cx - spot.half, spot.cx + spot.half);
        let (ceiling, floor) = (spot.floor - ROOM, spot.floor);
        for x in (left - 1).max(1)..=(right + 1).min(W - 2) {
            for y in (ceiling - 1).max(1)..=(floor + 1).min(H - 3) {
                let outside = x < left || x > right || y < ceiling || y > floor;
                let material = if outside {
                    if !matches!(self.tile(x, y), AIR | WATER | LAVA) {
                        continue;
                    }
                    STONE
                } else if y == floor {
                    STEEL
                } else if x == left || x == right || y == ceiling {
                    PANEL
                } else {
                    AIR
                };
                self.set(x, y, material);
            }
        }
        for x in left.max(1)..=right.min(W - 2) {
            if ceiling > self.top(x) + 2 && !solid(self.tile(x, ceiling - 1)) {
                self.set(x, ceiling - 1, STONE);
            }
        }
    }

    /// Дверь и клетка оболочки снаружи неё: иначе карман упирается в панель.
    fn cut_door(&mut self, spot: &Spot) {
        let x = spot.door_x();
        for x in [x, x + spot.door] {
            self.set(x, spot.floor - 2, AIR);
            self.set(x, spot.floor - 3, AIR);
            self.set(x, spot.floor, STEEL);
        }
    }

    /// Карман ведёт из двери в найденную пещеру. Если по нему можно выйти на траву,
    /// возвращаем породу, прорезаем дверь снова и пробиваем глухую вертикальную трещину в стороне.
    fn link(&mut self, spot: &mut Spot) {
        let (x, y) = (spot.door_x(), spot.floor - 2);
        let door = spot.door;
        let saved = spot.link.map(|cave| {
            self.copy(
                x.min(cave.x) - 2,
                y.min(cave.y) - 10,
                (x + door).max(cave.x) + 2,
                y.max(cave.y) + 3,
            )
        });
        self.cut_door(spot);
        if let (Some(cave), Some(saved)) = (spot.link, saved) {
            self.carve_pocket(x + door * 2, y, cave);
            if !self.reaches_grass(x, y) {
                return;
            }
            for (i, id) in saved {
                self.tiles[i] = id;
            }
            self.cut_door(spot);
            spot.link = None;
        }
        let shaft = clamp(x + door * 6, 2, W - 3);
        for row in self.top(shaft) + 6..=(spot.floor + 16).min(H - 6) {
            for x in [shaft, (shaft + 1).min(W - 2)] {
                if row > self.top(x) + 3 {
                    self.set(x, row, AIR);
                    if self.tile(x, row + 1) == LAVA {
                        self.set(x, row + 1, STONE);
                    }
                }
            }
        }
        self.carve_pocket(x + door * 2, y, Cell { x: shaft, y });
    }

    fn copy(&self, x0: i32, y0: i32, x1: i32, y1: i32) -> Vec<(usize, u8)> {
        let mut saved = Vec::new();
        for y in y0.max(0)..=y1.min(H - 1) {
            for x in x0.max(0)..=x1.min(W - 1) {
                saved.push((index(x, y), self.tiles[index(x, y)]));
            }
        }
        saved
    }

    /// Обход в глубину из двери. Порядок соседей и предел в 600 клеток значат
    /// для ответа столько же, сколько сама карта.
    fn reaches_grass(&self, x: i32, y: i32) -> bool {
        let door = (x, y);
        let mut seen = vec![false; self.tiles.len()];
        let mut stack = vec![door];
        for _ in 0..600 {
            let Some((x, y)) = stack.pop() else {
                break;
            };
            if !(1..W - 1).contains(&x) || !(1..H - 2).contains(&y) || seen[index(x, y)] {
                continue;
            }
            seen[index(x, y)] = true;
            if self.tile(x, y) != AIR && (x, y) != door {
                continue;
            }
            if y <= self.top(x) + 1 {
                return true;
            }
            stack.extend([(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]);
        }
        false
    }

    /// Проход высотой в две клетки с полом. К траве ближе четырёх клеток не подходит.
    fn carve_pocket(&mut self, x0: i32, y0: i32, end: Cell) {
        let step = if end.x >= x0 { 1 } else { -1 };
        let span = (end.x - x0).abs();
        for i in 0..=span {
            let x = x0 + i * step;
            if !(1..W - 1).contains(&x) {
                break;
            }
            let line = if span == 0 {
                y0
            } else {
                y0 + (end.y - y0) * i / span
            };
            let y = clamp(line, self.top(x) + 4, y0 + 1);
            if y <= self.top(x) + 3 {
                break;
            }
            self.set(x, y, AIR);
            self.set(x, y - 1, AIR);
            let below = self.tile(x, y + 1);
            if below != AIR && !solid(below) {
                self.set(x, y + 1, STONE);
            }
        }
    }

    /// Воронку из-под дёрна прямо к потолку засыпаем, оставляем ямку в две клетки.
    fn plug_pits(&mut self, spot: &Spot) {
        let ceiling = spot.floor - ROOM;
        for x in (spot.cx - spot.half - 1).max(1)..=(spot.cx + spot.half + 1).min(W - 2) {
            let top = self.top(x);
            let run = (top + 1..spot.floor - 1)
                .take_while(|&y| self.tile(x, y) == AIR)
                .count() as i32;
            if run >= 5 && top + run >= ceiling - 6 {
                for y in top + 3..(top + 1 + run).min(ceiling - 1) {
                    self.set(x, y, STONE);
                }
            }
        }
    }

    fn place_cache(&mut self, i: usize, spot: &Spot) {
        let (cx, half, base) = (spot.cx, spot.half, spot.floor);
        // Не вплотную к терминалу, иначе рядом с сундуком негде встать.
        let desk = cx + half - 1;
        let chest = [-1, -2, 0, 1, -3, 2, 3]
            .into_iter()
            .map(|dx| cx + dx)
            .find(|&x| (x - desk).abs() >= 2 && self.is_floor(x, base))
            .unwrap_or_else(|| {
                self.set(cx, base - 1, AIR);
                cx
            });
        let chest = Cell {
            x: chest,
            y: base - 1,
        };
        let hoard = Machine::Chest {
            items: loot(self.seed, i, self.lore.ruin_owner[i]),
            permanent: true,
        };
        self.place_machine(chest, hoard);

        let sign = if self.is_floor(cx - half + 1, base) && cx - half + 1 != chest.x {
            cx - half + 1
        } else if self.is_floor(cx - half + 2, base) {
            cx - half + 2
        } else {
            chest.x - 1
        };
        self.clear_stand(chest.x, base);
        self.ruins.push(Ruin {
            cx,
            half,
            floor: base,
            chest,
            sign: Some(Cell {
                x: sign,
                y: base - 1,
            }),
        });
    }

    fn is_floor(&self, x: i32, base: i32) -> bool {
        self.tile(x, base - 1) == AIR && solid(self.tile(x, base))
    }

    /// Две свободные клетки рядом с сундуком, чтобы герою было где встать.
    fn clear_stand(&mut self, chest: i32, base: i32) {
        let mut cleared = 0;
        for x in [-1, 1, -2, 2, -3, 3].map(|dx| chest + dx) {
            if (1..W - 1).contains(&x)
                && self.tile(x, base - 1) != TERMINAL
                && matches!(self.tile(x, base), STEEL | PANEL | AIR)
            {
                self.set(x, base, STEEL);
                self.set(x, base - 1, AIR);
                self.set(x, base - 2, AIR);
                cleared += 1;
                if cleared == 2 {
                    break;
                }
            }
        }
    }
}

fn loot(seed: i64, i: usize, role: usize) -> Vec<Stack> {
    let n = i as i64;
    let mut rng = Rng::new((seed ^ LOOT_SALT).wrapping_add(n * 7919));
    let mut pool = LOOT[role];
    let kinds = rng.int(3, 6) as usize;
    rng.shuffle(&mut pool);
    let mut items: Vec<Stack> = pool[..kinds]
        .iter()
        .map(|&(item, from, to)| Stack::new(item, rng.int(from, to) as u32))
        .collect();
    let mut rare = Rng::new((seed ^ RARE_SALT).wrapping_add(n * 104_729));
    if f64::from(rare.randf()) < ELYTRA_RUIN_CHANCE {
        items.push(Stack::new(Item::ELYTRA, 1));
    }
    items
}
