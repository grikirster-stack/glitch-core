//! Руды по рисункам детей. Маска задаёт форму, блик, тень и контур считаются по соседям.
use super::{brush, chance, pal, pal::id, round, Picture, Rgba, SIZE};
use crate::sort::sort_custom;
use alloc::vec::Vec;

type Rows = [&'static str; 16];
const SIDES: [(i32, i32); 4] = [(1, 0), (-1, 0), (0, 1), (0, -1)];

const NUGGETS: Rows = [
    "................",
    "................",
    ".....###........",
    "....#####.......",
    "...######.......",
    "...#####........",
    "....###.....##..",
    "...........###..",
    "..........####..",
    "...##.....####..",
    "..####....###...",
    "..#####...##....",
    "..#####.........",
    "...###..........",
    "................",
    "................",
];
const CRYSTAL: Rows = [
    "................",
    "................",
    "......####......",
    ".....#######....",
    "....########....",
    "...###.######...",
    "...##..##.####..",
    "...#..##..##.#..",
    ".....##...##....",
    ".....##...##....",
    "....##....#.....",
    "....#...........",
    "................",
    "................",
    "................",
    "................",
];
const SULFUR: Rows = [
    "................",
    "....#...........",
    "...###.....#....",
    "..#####...###...",
    "...###...#####..",
    "....#.....###...",
    "...........#....",
    "................",
    ".......#........",
    "......###.......",
    ".....#####......",
    "......###.......",
    ".......#........",
    "................",
    "................",
    "................",
];
const FOSSIL: Rows = [
    "................",
    "..##............",
    ".####...........",
    ".#####..........",
    "..#####.........",
    "...#####........",
    "....#####.......",
    ".....#####......",
    "......#####.....",
    ".......#####....",
    "........#####...",
    ".........#####..",
    "..##.......####.",
    ".####.......##..",
    "..##............",
    "................",
];

/// Клетки маски в порядке строк. От порядка зависит, какой самородок рисуется первым.
struct Mask {
    cells: Vec<(i32, i32)>,
    filled: [bool; 256],
}

impl Mask {
    fn new(rows: &Rows, mirror: bool, transpose: bool) -> Self {
        let mut mask = Self {
            cells: Vec::new(),
            filled: [false; 256],
        };
        for (y, row) in (0..).zip(rows) {
            for (x, ch) in (0..).zip(row.bytes()) {
                if ch == b'#' {
                    let (x, y) = if transpose { (y, x) } else { (x, y) };
                    let x = if mirror { SIZE - 1 - x } else { x };
                    mask.cells.push((x, y));
                    mask.filled[(y * SIZE + x) as usize] = true;
                }
            }
        }
        mask
    }

    fn has(&self, x: i32, y: i32) -> bool {
        (0..SIZE).contains(&x) && (0..SIZE).contains(&y) && self.filled[(y * SIZE + x) as usize]
    }

    /// Край, обращённый вниз или вправо.
    fn shaded(&self, x: i32, y: i32) -> bool {
        !self.has(x, y + 1) || !self.has(x + 1, y)
    }

    /// Край, обращённый вверх или влево.
    fn lit(&self, x: i32, y: i32) -> bool {
        !self.has(x, y - 1) || !self.has(x - 1, y)
    }

    fn outline(&self, t: &mut Picture, color: Rgba) {
        for y in 0..SIZE {
            for x in 0..SIZE {
                let beside = SIDES.iter().any(|(dx, dy)| self.has(x + dx, y + dy));
                if beside && !self.has(x, y) {
                    t.set(x, y, color);
                }
            }
        }
    }

    /// Связные куски. Обход идёт со стека, порядок клеток нужен патине меди.
    fn blobs(&self) -> Vec<Vec<(i32, i32)>> {
        let mut left = self.filled;
        let mut blobs = Vec::new();
        for &(x, y) in &self.cells {
            if !core::mem::take(&mut left[(y * SIZE + x) as usize]) {
                continue;
            }
            let mut blob = Vec::new();
            let mut stack = Vec::from([(x, y)]);
            while let Some((x, y)) = stack.pop() {
                blob.push((x, y));
                for (dx, dy) in SIDES {
                    let (x, y) = (x + dx, y + dy);
                    if self.has(x, y) && core::mem::take(&mut left[(y * SIZE + x) as usize]) {
                        stack.push((x, y));
                    }
                }
            }
            blobs.push(blob);
        }
        blobs
    }
}

/// Узор руды на прозрачном фоне. Пары фактур делят разброс, нечётная — зеркальная.
pub(super) fn pattern(tile: u8, texture: usize) -> Picture {
    let mut t = Picture::new();
    let mirror = texture & 1 == 1;
    match tile {
        id::CRYSTAL_ORE => crystal(&mut t, mirror),
        id::SULFUR_ORE => sulfur(&mut t, mirror),
        id::FOSSIL => fossil(&mut t, mirror),
        id::SCRAP_ORE => scrap(&mut t, mirror),
        _ => {
            let transpose = chance(&mut brush(tile, 0, texture >> 1, 3), 0.5);
            nuggets(&mut t, tile, mirror, transpose);
        }
    }
    t
}

fn nuggets(t: &mut Picture, tile: u8, mirror: bool, transpose: bool) {
    // Контур, светлый край, тело, тёмный край, блик и акцент (крапинки угля, патина меди).
    let [outline, light, body, dark, shine, accent] = match tile {
        id::COAL_ORE => [0x4E4A56, 0x2E2B36, 0x1C1A22, 0x100E14, 0x6A6676, 0x2A2731],
        id::IRON_ORE => [0x6E4C3A, 0xC9A888, 0xE2CDB2, 0xA88262, 0xF8F0E4, 0xE2CDB2],
        _ => [0x8A4426, 0xFFC48A, 0xFFA862, 0xD9783C, 0xFFE2BC, 0xB9B45E],
    }
    .map(Rgba::opaque);
    let mask = Mask::new(&NUGGETS, mirror, transpose);
    mask.outline(t, outline);
    for mut blob in mask.blobs() {
        let (mut lo, mut hi) = ((SIZE, SIZE), (-1, -1));
        for &(x, y) in &blob {
            lo = (lo.0.min(x), lo.1.min(y));
            hi = (hi.0.max(x), hi.1.max(y));
        }
        for &(x, y) in &blob {
            let color = if mask.shaded(x, y) {
                dark
            } else if mask.lit(x, y) {
                light
            } else if tile == id::COAL_ORE && (x * 2 + y) % 3 == 0 {
                accent
            } else {
                body
            };
            t.set(x, y, color);
        }
        let third = |lo: i32, hi: i32| round(f64::from(lo) + f64::from(hi - lo) * 0.3);
        let (x, y) = (third(lo.0, hi.0), third(lo.1, hi.1));
        if mask.has(x, y) {
            t.set(x, y, shine);
            if blob.len() > 14 && mask.has(x + 1, y) {
                t.set(x + 1, y, shine);
            }
        }
        if tile == id::COPPER_ORE {
            // Патина — два пикселя дальше всего вниз и влево от середины самородка.
            let corner = |&(x, y): &(i32, i32)| (lo.0 + hi.0 - 2 * x) + (2 * y - lo.1 - hi.1);
            sort_custom(&mut blob, |a, b| corner(a) > corner(b));
            t.dots(&blob[..blob.len().min(2)], accent);
        }
    }
}

fn crystal(t: &mut Picture, mirror: bool) {
    let mask = Mask::new(&CRYSTAL, mirror, false);
    mask.outline(t, pal::CRYSTAL_D);
    for &(x, y) in &mask.cells {
        let color = if !mask.has(x, y + 1) && y >= 8 {
            Rgba::WHITE
        } else if !mask.has(x + 1, y) {
            pal::CRYSTAL.lightened(0.4)
        } else if !mask.has(x - 1, y) && y >= 6 {
            pal::CRYSTAL.darkened(0.3)
        } else if !mask.has(x, y - 1) {
            pal::CRYSTAL.lightened(0.4)
        } else if (x + y) % 5 == 0 && y < 7 {
            pal::CRYSTAL.darkened(0.15)
        } else {
            pal::CRYSTAL
        };
        t.set(x, y, color);
    }
}

fn sulfur(t: &mut Picture, mirror: bool) {
    let mask = Mask::new(&SULFUR, mirror, false);
    mask.outline(t, pal::SULFUR_D);
    for &(x, y) in &mask.cells {
        let color = if mask.shaded(x, y) {
            pal::SULFUR.darkened(0.22)
        } else if mask.lit(x, y) {
            pal::SULFUR_HI
        } else {
            pal::SULFUR
        };
        t.set(x, y, color);
    }
}

fn fossil(t: &mut Picture, mirror: bool) {
    let mask = Mask::new(&FOSSIL, mirror, false);
    mask.outline(t, pal::BONE_OUT);
    for &(x, y) in &mask.cells {
        let color = if mask.shaded(x, y) {
            pal::BONE_D
        } else if mask.lit(x, y) {
            pal::BONE_HI
        } else {
            pal::BONE
        };
        t.set(x, y, color);
    }
}

/// Хлам: пластина с заклёпками, стержень и обрывок жёлтой полосы в тёмном контуре.
fn scrap(t: &mut Picture, mirror: bool) {
    let mut drawn = Picture::new();
    drawn.rect(3, 5, 7, 4, pal::SCRAP);
    drawn.dots(&[(3, 5), (9, 5), (3, 8), (9, 8)], pal::SCRAP_D);
    drawn.rect(11, 6, 1, 5, pal::SCRAP.darkened(0.2));
    drawn.set(6, 11, pal::HAZARD.darkened(0.2));
    drawn.set(5, 12, pal::SCRAP_D);
    let shape = drawn.clone();
    let has =
        |x: i32, y: i32| (0..SIZE).contains(&x) && (0..SIZE).contains(&y) && !shape.empty(x, y);
    for y in 0..SIZE {
        for x in 0..SIZE {
            if !has(x, y) && SIDES.iter().any(|(dx, dy)| has(x + dx, y + dy)) {
                drawn.set(x, y, pal::SCRAP_D);
            }
        }
    }
    if mirror {
        for row in drawn.0.chunks_mut(SIZE as usize) {
            row.reverse();
        }
    }
    t.blend(&drawn);
}
