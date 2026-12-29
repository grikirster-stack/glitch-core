//! ДНК котика одним числом: цвета и рамка нашивки, окрас (scripts/core/dna.gd).
//! Дерево берёт её у того, кто его посадил, и растёт по ней.

mod appearance;

pub use appearance::{
    bark, bloom, bloom_density, color, crown_scale, holes, leaf, lean_px, petals, PALETTE,
};
pub(crate) use appearance::{hsv, thread, tones};

use crate::{hash, math::round, rng::Rng};

/// Грудка из ателье: номер нитки в каждой клетке, 0 — пусто. Восемь клеток в ряду, семь рядов.
pub type Patch = [u8; CELLS];
/// Шапка из ателье. Своя сетка 8×4, в ДНК дерева не входит.
pub type HatPatch = [u8; WIDE * 4];

const CELLS: usize = WIDE * TALL;
const WIDE: usize = 8;
const TALL: usize = 7;
const THREADS: usize = 16;
/// Рисунок сдвинут от середины холста не дальше чем на столько клеток.
const LEAN: i32 = 3;

/// Где ген начинается и сколько бит занимает.
type Gene = (u32, u32);
/// Цвета от самого частого. По первому — листва, по второму — цветки.
const COLORS: [Gene; 3] = [(0, 4), (4, 4), (8, 4)];
/// Сколько клеток вышито.
const MASS: Gene = (12, 6);
/// Ширина и высота рисунка без единицы, сдвиг от середины плюс три.
const FRAME: [Gene; 3] = [(18, 3), (21, 3), (24, 3)];
/// Доли пустых клеток в рамке и клеток не главного цвета, восьмыми.
const SHARES: [Gene; 2] = [(27, 3), (30, 3)];
/// Номер окраса плюс один, 0 — неизвестен.
const COAT: Gene = (33, 5);
const COATS: i64 = 16;
const BITS: u32 = 38;

fn read(dna: i64, (shift, bits): Gene) -> i64 {
    dna >> shift & ((1 << bits) - 1)
}

/// Номера ниток палитры ателье в трёх генах цвета: главный, второй и третий (`Dna.color_index`).
pub fn threads(dna: i64) -> [usize; 3] {
    COLORS.map(|gene| read(dna, gene) as usize)
}

/// Чужое число вместо ДНК превращается в ноль: по генам рисуется дерево.
pub fn clean(dna: i64) -> i64 {
    let [_, tall, lean] = FRAME.map(|gene| read(dna, gene));
    let known = COLORS.iter().all(|&gene| read(dna, gene) != 0)
        && (1..=CELLS as i64).contains(&read(dna, MASS))
        && tall < TALL as i64
        && lean <= i64::from(2 * LEAN)
        && read(dna, COAT) <= COATS;
    if (1..1 << BITS).contains(&dna) && known {
        dna
    } else {
        0
    }
}

/// Нашивка из профиля: по шестнадцатеричной цифре на клетку (`Atelier.decode`).
pub fn patch(text: &str) -> Option<Patch> {
    decode(text)
}

/// Нулевая шапка оставляет котику убор края и бантик.
pub fn hat_patch(text: &str) -> Option<HatPatch> {
    decode(text).filter(|cells: &HatPatch| cells.iter().any(|&v| v != 0))
}

fn decode<const N: usize>(text: &str) -> Option<[u8; N]> {
    let mut cells = [0; N];
    let mut digits = text.chars();
    for cell in &mut cells {
        *cell = digits.next()?.to_digit(16)? as u8;
    }
    digits.next().is_none().then_some(cells)
}

/// ДНК с нашивки и окраса. Без нашивки её нет: 0 (`Dna.from_patch`, `Dna.with_coat`).
pub fn of(patch: &Patch, coat: u8) -> i64 {
    let mut count = [0; THREADS];
    for &thread in patch {
        count[usize::from(thread)] += 1;
    }
    // Поровну — раньше тот, что раньше в палитре.
    let mut threads: [usize; THREADS - 1] = core::array::from_fn(|i| i + 1);
    threads.sort_by_key(|&thread| core::cmp::Reverse(count[thread]));
    let first = threads[0];
    if count[first] == 0 {
        return 0;
    }
    let or = |thread: usize, other| if count[thread] > 0 { thread } else { other };
    let second = or(threads[1], first);
    let third = or(threads[2], second);

    let sewn = (0..CELLS).filter(|&i| patch[i] != 0);
    let columns = sewn.clone().map(|i| i % WIDE);
    let rows = sewn.clone().map(|i| i / WIDE);
    let span = |from: Option<usize>, to: Option<usize>| to.unwrap_or(0) - from.unwrap_or(0);
    let (wide, tall) = (
        span(columns.clone().min(), columns.clone().max()),
        span(rows.clone().min(), rows.max()),
    );
    let mass = CELLS - count[0];
    let middle = columns.map(|x| x as f64 + 0.5).sum::<f64>() / mass as f64;
    let lean = round(middle - WIDE as f64 * 0.5).clamp(-LEAN, LEAN);
    let eighths = |part: usize, whole: usize| {
        let share = round(part as f64 / whole as f64 * 8.0);
        share.clamp(0, 7).into()
    };
    let frame = (wide + 1) * (tall + 1);
    let genes = [
        (COLORS[0], first as i64),
        (COLORS[1], second as i64),
        (COLORS[2], third as i64),
        (MASS, mass as i64),
        (FRAME[0], wide as i64),
        (FRAME[1], tall as i64),
        (FRAME[2], i64::from(lean + LEAN)),
        (SHARES[0], eighths(frame - mass, frame)),
        (SHARES[1], eighths(mass - count[first], mass)),
        (COAT, i64::from(coat & 15) + 1),
    ];
    let place = |((shift, _), value): (Gene, i64)| value << shift;
    genes.into_iter().map(place).sum()
}

/// Росток из семечка, которое помнит дерево, — помесь дерева и того, кто его посадил
/// (`Dna.cross`). Листва от одного, цветки от другого, остальное — от кого выпадет.
pub fn cross(tree: i64, planter: i64, salt: i64) -> i64 {
    let (tree, planter) = (clean(tree), clean(planter));
    if tree == 0 || planter == 0 || tree == planter {
        return if tree == 0 { planter } else { tree };
    }
    let mut rng = Rng::new(hash::ints(&[tree, planter, salt]).into());
    let leaves = rng.pick(2) == 0;
    let genes = COLORS.into_iter().chain([MASS]).chain(FRAME);
    let genes = genes.chain(SHARES).chain([COAT]);
    let mut child = 0;
    for gene in genes {
        let drawn = rng.pick(2) == 0;
        let from_tree = match gene {
            _ if gene == COLORS[0] => leaves,
            _ if gene == COLORS[1] => !leaves,
            _ => drawn,
        };
        child |= read(if from_tree { tree } else { planter }, gene) << gene.0;
    }
    match clean(child) {
        0 => tree,
        child => child,
    }
}
