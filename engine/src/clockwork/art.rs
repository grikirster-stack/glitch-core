//! Лента рисунком: значки команд, цвета блоков и число кругов. Так её видно над пультом, в его окне и на
//! перфокарте.

use super::{
    Blocks,
    Cmd::{self, If, Repeat, While},
    Tape,
};
use crate::catalog::Rgba;

/// Чернила значков и клетка, на которой котик встал.
pub const INK: Rgba = Rgba::opaque(0xFFE7A0);
pub const STUCK: Rgba = Rgba::opaque(0xB0392C);
/// «Иначе» и «конец» без своего блока.
const STRAY: Rgba = Rgba::opaque(0x5C4646);

/// Значки 5×5 по порядку номеров: строка — пять бит слева направо. Лапка, две встречные стрелки, пауза,
/// стрелка наискосок вверх и вниз, стрелка из лотка и в лоток, «раз» (вместо него рисуют [`times`]),
/// «вперёд до упора», вопрос, развилка и скобка, кисть над полом, блок, лопата, мячик, стрелка в пол.
const GLYPHS: [[u8; 5]; 17] = [
    [21, 0, 14, 31, 14],
    [8, 31, 0, 31, 2],
    [0, 27, 27, 27, 0],
    [15, 3, 5, 9, 16],
    [16, 9, 5, 3, 15],
    [4, 14, 0, 17, 31],
    [14, 4, 0, 17, 31],
    [17, 10, 4, 10, 17],
    [17, 25, 29, 25, 17],
    [14, 17, 6, 0, 4],
    [17, 10, 4, 4, 4],
    [14, 2, 2, 2, 14],
    [2, 4, 8, 31, 31],
    [31, 17, 17, 17, 31],
    [4, 4, 4, 14, 14],
    [14, 17, 21, 17, 14],
    [4, 21, 14, 4, 31],
];
/// Крестик 3×3 знака «×N» и цифры 3×5.
const CROSS: [u8; 3] = [5, 2, 5];
const DIGITS: [[u8; 5]; 10] = [
    [7, 5, 5, 5, 7],
    [2, 6, 2, 2, 7],
    [7, 1, 7, 4, 7],
    [7, 1, 7, 1, 7],
    [5, 5, 7, 1, 1],
    [7, 4, 7, 1, 7],
    [7, 4, 7, 5, 7],
    [7, 1, 2, 2, 2],
    [7, 5, 7, 5, 7],
    [7, 5, 7, 1, 7],
];

/// Закрашенные точки рисунка: `wide` бит в строке, старший — левый.
fn dots(rows: &'static [u8], wide: i32) -> impl Iterator<Item = (i32, i32)> {
    let cells = (0..)
        .zip(rows)
        .flat_map(move |(y, &row)| (0..wide).map(move |x| (x, y, row)));
    let inked = cells.filter(move |&(x, _, row)| row >> (wide - 1 - x) & 1 == 1);
    inked.map(|(x, y, _)| (x, y))
}

/// Точки значка команды, 5×5.
pub fn glyph(cmd: Cmd) -> impl Iterator<Item = (i32, i32)> {
    dots(&GLYPHS[usize::from(cmd.number()) - 1], 5)
}

/// Точки «×N», 7×5: столько кругов у «повтори».
pub fn times(rounds: u8) -> impl Iterator<Item = (i32, i32)> {
    let cross = dots(&CROSS, 3).map(|(x, y)| (x, y + 1));
    let digit = dots(&DIGITS[usize::from(rounds.min(9))], 3);
    cross.chain(digit.map(|(x, y)| (x + 4, y)))
}

/// Полоска на командах блока и заливка его клеток.
fn colors(head: Cmd) -> (Rgba, Rgba) {
    let (band, fill) = match head {
        Repeat(_) => (0xE8A04A, 0x8A4E1C),
        While => (0x45C2B0, 0x1D675E),
        _ => (0xB58AF0, 0x5A3C90),
    };
    (Rgba::opaque(band), Rgba::opaque(fill))
}

/// Чем залита клетка блока (`cell_fill`). `None` — у команды заливка обычная.
pub fn fill(tape: &Tape, blocks: &Blocks, i: usize) -> Option<Rgba> {
    tape.get(i).filter(|cmd| cmd.is_block())?;
    let head = blocks.head[i].and_then(|head| tape.get(head));
    Some(head.map_or(STRAY, |head| colors(head).1))
}

/// Цвета блоков, которые обнимают клетку: внешнего и вложенного (`cell_bands`). Свой блок заголовок,
/// «иначе» и «конец» полоской не показывают, они залиты его цветом.
pub fn bands(tape: &Tape, blocks: &Blocks, i: usize) -> [Option<Rgba>; 2] {
    let mut bands = [None; 2];
    let mut head = blocks.head[i];
    if tape.get(i).is_some_and(Cmd::is_block) {
        head = head.and_then(|head| blocks.parent[head]);
    }
    while let Some(at) = head {
        let level = blocks.depth[at].wrapping_sub(1);
        if let (Some(band), Some(cmd)) = (bands.get_mut(level), tape.get(at)) {
            *band = Some(colors(cmd).0);
        }
        head = blocks.parent[at];
    }
    bands
}

/// Цвет кнопки блока на палитре: «иначе» — цвета своего «если».
pub fn button(cmd: Cmd) -> Option<Rgba> {
    match cmd {
        Repeat(_) | While | If | Cmd::Else => Some(colors(cmd).1),
        _ => None,
    }
}
