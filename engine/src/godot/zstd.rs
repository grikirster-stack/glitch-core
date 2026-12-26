//! ZSTD для сохранений и сообщений Godot: полная распаковка и простая упаковка.
//! Формат — [RFC 8878](https://www.rfc-editor.org/rfc/rfc8878). `PackedByteArray.compress`
//! пишет кадры без словаря и контрольной суммы, поэтому такие кадры не принимаем.

use alloc::{vec, vec::Vec};

const MAGIC: [u8; 4] = [0x28, 0xb5, 0x2f, 0xfd];
const BLOCK_MAX: usize = 128 * 1024;
const HUFFMAN_LOG: u32 = 11;

/// Дополнительные биты кодов длины. Начало каждого следующего кода больше предыдущего
/// на 2^биты, поэтому отдельная таблица начал не нужна.
const LITERAL_BITS: [u8; 36] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11,
    12, 13, 14, 15, 16,
];
const MATCH_BITS: [u8; 53] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
];
const LITERAL_BASE: [u32; 36] = bases(LITERAL_BITS, 0);
const MATCH_BASE: [u32; 53] = bases(MATCH_BITS, 3);

/// Распределения RFC 8878, раздел 3.1.1.3.2.2. Минус единица — вероятность меньше одной ячейки.
const LITERAL_DEFAULT: [i16; 36] = [
    4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1,
    -1, -1, -1, -1,
];
const MATCH_DEFAULT: [i16; 53] = [
    1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1,
];
const OFFSET_DEFAULT: [i16; 29] = [
    1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1,
];

const fn bases<const N: usize>(bits: [u8; N], first: u32) -> [u32; N] {
    let mut out = [first; N];
    let mut i = 1;
    while i < N {
        out[i] = out[i - 1] + (1 << bits[i - 1]);
        i += 1;
    }
    out
}

/// Упаковать в кадр, который прочтёт любая программа. Повторы одного байта, из которых почти
/// целиком состоят слои карты, сжимаются в четыре байта, остальное лежит как есть.
pub fn compress(data: &[u8]) -> Vec<u8> {
    /// Повтор короче дешевле оставить на месте: лишний блок стоит трёх байт заголовка.
    const RUN: usize = 16;
    let mut blocks = Vec::new();
    let mut plain = 0;
    let mut at = 0;
    while at < data.len() {
        let same = |byte: &&u8| **byte == data[at];
        let run = data[at..].iter().take(BLOCK_MAX).take_while(same).count();
        if run >= RUN {
            blocks.extend(data[plain..at].chunks(BLOCK_MAX).map(|part| (0, part)));
            blocks.push((1, &data[at..at + run]));
            plain = at + run;
        }
        at += run;
    }
    blocks.extend(data[plain..].chunks(BLOCK_MAX).map(|part| (0, part)));
    if blocks.is_empty() {
        blocks.push((0, data));
    }

    let mut out = MAGIC.to_vec();
    // Один сегмент, длина содержимого в четырёх байтах.
    out.push(0b1010_0000);
    out.extend((data.len() as u32).to_le_bytes());
    let last = blocks.len() - 1;
    for (i, (kind, part)) in blocks.into_iter().enumerate() {
        let header = usize::from(i == last) | kind << 1 | part.len() << 3;
        out.extend_from_slice(&header.to_le_bytes()[..3]);
        out.extend_from_slice(if kind == 1 { &part[..1] } else { part });
    }
    out
}

/// Распаковать кадр ровно в `size` байт. `None` — данные повреждены.
pub fn decompress(mut data: &[u8], size: usize) -> Option<Vec<u8>> {
    let input = &mut data;
    if take(input, 4)? != MAGIC {
        return None;
    }
    let descriptor = byte(input)?;
    let single_segment = descriptor & 0x20 != 0;
    if descriptor & 0x0f != 0 {
        return None; // Зарезервированный бит, контрольная сумма или словарь.
    }
    let mut block_max = BLOCK_MAX;
    if !single_segment {
        let window = byte(input)?;
        let base = 1_u64 << (10 + (window >> 3));
        let bytes = base + base / 8 * u64::from(window & 7);
        block_max = block_max.min(usize::try_from(bytes).unwrap_or(BLOCK_MAX));
    }
    let content = match (descriptor >> 6, single_segment) {
        (0, false) => None,
        (0, true) => Some(u64::from(byte(input)?)),
        (1, _) => Some(little(take(input, 2)?) + 256),
        (2, _) => Some(little(take(input, 4)?)),
        _ => Some(little(take(input, 8)?)),
    };
    if content.is_some_and(|content| content != size as u64) {
        return None;
    }

    let mut out = Vec::new();
    let mut tables = Tables::default();
    loop {
        let header = little(take(input, 3)?) as usize;
        let length = header >> 3;
        if length > block_max {
            return None;
        }
        match (header >> 1) & 3 {
            0 => out.extend_from_slice(take(input, length)?),
            1 => out.resize(out.len() + length, byte(input)?),
            2 => tables.block(take(input, length)?, &mut out, size)?,
            _ => return None,
        }
        if out.len() > size {
            return None;
        }
        if header & 1 == 1 {
            break;
        }
    }
    (input.is_empty() && out.len() == size).then_some(out)
}

fn take<'a>(input: &mut &'a [u8], count: usize) -> Option<&'a [u8]> {
    let (head, tail) = input.split_at_checked(count)?;
    *input = tail;
    Some(head)
}

fn byte(input: &mut &[u8]) -> Option<u8> {
    Some(take(input, 1)?[0])
}

fn little(bytes: &[u8]) -> u64 {
    bytes
        .iter()
        .rev()
        .fold(0, |value, &b| (value << 8) | u64::from(b))
}

/// Таблицы, которые следующий блок может взять у предыдущего, и последние смещения.
struct Tables {
    huffman: Vec<(u8, u8)>,
    literal: Vec<Cell>,
    offset: Vec<Cell>,
    matching: Vec<Cell>,
    recent: [usize; 3],
}

impl Default for Tables {
    fn default() -> Self {
        Self {
            huffman: Vec::new(),
            literal: Vec::new(),
            offset: Vec::new(),
            matching: Vec::new(),
            recent: [1, 4, 8],
        }
    }
}

impl Tables {
    fn block(&mut self, mut data: &[u8], out: &mut Vec<u8>, limit: usize) -> Option<()> {
        let input = &mut data;
        let literals = self.literals(input)?;
        let mut rest = literals.as_slice();
        let first = usize::from(byte(input)?);
        let count = match first {
            0..128 => first,
            128..255 => ((first - 128) << 8) + usize::from(byte(input)?),
            _ => little(take(input, 2)?) as usize + 0x7f00,
        };
        if count > 0 {
            let modes = byte(input)?;
            if modes & 3 != 0 {
                return None;
            }
            table(
                &mut self.literal,
                modes >> 6,
                &LITERAL_DEFAULT,
                6,
                9,
                35,
                input,
            )?;
            table(
                &mut self.offset,
                modes >> 4,
                &OFFSET_DEFAULT,
                5,
                8,
                31,
                input,
            )?;
            table(
                &mut self.matching,
                modes >> 2,
                &MATCH_DEFAULT,
                6,
                9,
                52,
                input,
            )?;
            let mut bits = Backward::new(input)?;
            let mut literal = bits.read(log(&self.literal)) as usize;
            let mut offset = bits.read(log(&self.offset)) as usize;
            let mut matching = bits.read(log(&self.matching)) as usize;
            for left in (0..count).rev() {
                let (l, o, m) = (
                    self.literal[literal],
                    self.offset[offset],
                    self.matching[matching],
                );
                let distance = (1 << o.symbol) + bits.read(u32::from(o.symbol)) as usize;
                let code = usize::from(m.symbol);
                let length =
                    MATCH_BASE[code] as usize + bits.read(MATCH_BITS[code].into()) as usize;
                let code = usize::from(l.symbol);
                let plain =
                    LITERAL_BASE[code] as usize + bits.read(LITERAL_BITS[code].into()) as usize;
                out.extend_from_slice(take(&mut rest, plain)?);
                let distance = self.distance(distance, plain == 0)?;
                if length > limit.saturating_sub(out.len()) {
                    return None;
                }
                repeat(out, distance, length)?;
                if left > 0 {
                    literal = l.next(&mut bits);
                    matching = m.next(&mut bits);
                    offset = o.next(&mut bits);
                }
            }
            if bits.left != 0 {
                return None;
            }
        } else if !input.is_empty() {
            return None;
        }
        out.extend_from_slice(rest);
        Some(())
    }

    /// Коды 1–3 повторяют одно из трёх последних смещений. После пустых литералов
    /// первое из них занято, поэтому нумерация сдвигается.
    fn distance(&mut self, code: usize, shifted: bool) -> Option<usize> {
        let [first, second, third] = self.recent;
        let (value, keep) = match code + usize::from(shifted && code <= 3) {
            1 => return Some(first),
            2 => (second, [first, third]),
            3 => (third, [first, second]),
            4 if shifted && code == 3 => (first.checked_sub(1)?, [first, second]),
            _ => (code - 3, [first, second]),
        };
        self.recent = [value, keep[0], keep[1]];
        Some(value)
    }

    fn literals(&mut self, input: &mut &[u8]) -> Option<Vec<u8>> {
        let first = *input.first()?;
        let format = (first >> 2) & 3;
        if first & 3 < 2 {
            let (bytes, shift) = match format {
                1 => (2, 4),
                3 => (3, 4),
                _ => (1, 3),
            };
            let size = (little(take(input, bytes)?) >> shift) as usize;
            if size > BLOCK_MAX {
                return None;
            }
            return Some(match first & 3 {
                0 => take(input, size)?.to_vec(),
                _ => vec![byte(input)?; size],
            });
        }

        let (bytes, width) = match format {
            0 | 1 => (3, 10),
            2 => (4, 14),
            _ => (5, 18),
        };
        let header = little(take(input, bytes)?) >> 4;
        let size = (header & ((1 << width) - 1)) as usize;
        let mut body = take(input, (header >> width) as usize)?;
        if size > BLOCK_MAX {
            return None;
        }
        if first & 3 == 2 {
            self.huffman = huffman(&mut body)?;
        } else if self.huffman.is_empty() {
            return None;
        }
        let mut out = Vec::with_capacity(size);
        if format == 0 {
            self.stream(body, size, &mut out)?;
        } else {
            let sizes = take(&mut body, 6)?;
            let part = size.div_ceil(4);
            for pair in sizes.as_chunks::<2>().0 {
                let stream = take(&mut body, usize::from(u16::from_le_bytes(*pair)))?;
                self.stream(stream, part, &mut out)?;
            }
            self.stream(body, size.checked_sub(part * 3)?, &mut out)?;
        }
        Some(out)
    }

    fn stream(&self, data: &[u8], count: usize, out: &mut Vec<u8>) -> Option<()> {
        let width = self.huffman.len().ilog2();
        let mut bits = Backward::new(data)?;
        for _ in 0..count {
            let (symbol, used) = self.huffman[bits.peek(width) as usize];
            bits.left -= isize::from(used);
            out.push(symbol);
        }
        (bits.left == 0).then_some(())
    }
}

/// Скопировать `length` байт с расстояния `distance`. Участки могут перекрываться.
fn repeat(out: &mut Vec<u8>, distance: usize, length: usize) -> Option<()> {
    let start = out.len().checked_sub(distance)?;
    if distance == 0 {
        return None;
    }
    let end = out.len() + length;
    while out.len() < end {
        let part = (out.len() - start).min(end - out.len());
        out.extend_from_within(start..start + part);
    }
    Some(())
}

/// Биты читаются от конца к началу. Старший единичный бит последнего байта — метка конца.
struct Backward<'a> {
    data: &'a [u8],
    left: isize,
}

impl<'a> Backward<'a> {
    fn new(data: &'a [u8]) -> Option<Self> {
        let mark = data.last()?.checked_ilog2()? as usize;
        let left = isize::try_from((data.len() - 1) * 8 + mark).ok()?;
        Some(Self { data, left })
    }

    /// Следующие биты. За началом потока формат предписывает нули.
    fn peek(&self, count: u32) -> u64 {
        let position = self.left - count as isize;
        let start = position.max(0) as usize;
        let mut window = [0; 8];
        let bytes = self.data.get(start / 8..).unwrap_or_default();
        let length = bytes.len().min(8);
        window[..length].copy_from_slice(&bytes[..length]);
        let known = count as isize - (start as isize - position);
        if known <= 0 {
            return 0;
        }
        let value = (u64::from_le_bytes(window) >> (start % 8)) & ((1 << known) - 1);
        value << (start as isize - position)
    }

    fn read(&mut self, count: u32) -> u64 {
        let value = self.peek(count);
        self.left -= count as isize;
        value
    }
}

/// Состояние FSE: символ и правило перехода.
#[derive(Clone, Copy)]
struct Cell {
    symbol: u8,
    bits: u8,
    base: u16,
}

impl Cell {
    fn next(self, bits: &mut Backward) -> usize {
        usize::from(self.base) + bits.read(self.bits.into()) as usize
    }
}

fn log(table: &[Cell]) -> u32 {
    table.len().ilog2()
}

/// Таблица последовательностей по её режиму: готовая, один символ, из потока или прежняя.
fn table(
    table: &mut Vec<Cell>,
    mode: u8,
    default: &[i16],
    default_log: u32,
    max_log: u32,
    max_symbol: u8,
    input: &mut &[u8],
) -> Option<()> {
    *table = match mode & 3 {
        0 => spread(default, default_log)?,
        1 => {
            let symbol = byte(input)?;
            if symbol > max_symbol {
                return None;
            }
            vec![Cell {
                symbol,
                bits: 0,
                base: 0,
            }]
        }
        2 => distribution(input, max_log, max_symbol)?,
        _ => return (!table.is_empty()).then_some(()),
    };
    Some(())
}

/// Прочитать распределение вероятностей. Эти биты, в отличие от потока, идут от начала.
fn distribution(input: &mut &[u8], max_log: u32, max_symbol: u8) -> Option<Vec<Cell>> {
    let mut position = 0;
    let mut read = |count: usize| {
        let mut window = [0; 4];
        let bytes = input.get(position / 8..)?;
        let length = bytes.len().min(4);
        window[..length].copy_from_slice(&bytes[..length]);
        let value = (u32::from_le_bytes(window) >> (position % 8)) & ((1 << count) - 1);
        position += count;
        Some(value as i32)
    };
    let log = read(4)? as u32 + 5;
    if log > max_log {
        return None;
    }
    let mut remaining = 1_i32 << log;
    let mut counts: Vec<i16> = Vec::new();
    while remaining > 0 {
        // Возможны значения от 0 до remaining + 1. Меньшие из них занимают на бит меньше.
        let short = (remaining + 1).ilog2() as usize;
        let short_count = (2 << short) - 2 - remaining;
        let mut value = read(short)?;
        if value >= short_count && read(1)? == 1 {
            value += (1 << short) - short_count;
        }
        let count = value - 1;
        remaining -= count.abs();
        counts.push(count as i16);
        // За нулём идут пары битов: сколько ещё нулей подряд. Тройка — читать дальше.
        let mut zeros = if count == 0 { 3 } else { 0 };
        let mut skipped = 0;
        while zeros == 3 {
            zeros = read(2)?;
            skipped += zeros as usize;
        }
        counts.resize(counts.len() + skipped, 0);
        if counts.len() > usize::from(max_symbol) + 1 {
            return None;
        }
    }
    take(input, position.div_ceil(8))?;
    spread(&counts, log)
}

/// Разложить символы по ячейкам и посчитать переходы.
fn spread(counts: &[i16], log: u32) -> Option<Vec<Cell>> {
    let size = 1_usize << log;
    let empty = Cell {
        symbol: 0,
        bits: 0,
        base: 0,
    };
    let mut cells = vec![empty; size];
    let mut next = Vec::with_capacity(counts.len());
    let mut top = size;
    for (symbol, &count) in counts.iter().enumerate() {
        if count < 0 {
            top = top.checked_sub(1)?;
            cells[top].symbol = symbol as u8;
        }
        next.push(count.unsigned_abs());
    }
    let step = (size >> 1) + (size >> 3) + 3;
    let mut position = 0;
    for (symbol, &count) in counts.iter().enumerate() {
        for _ in 0..count.max(0) {
            cells[position].symbol = symbol as u8;
            loop {
                position = (position + step) & (size - 1);
                if position < top {
                    break;
                }
            }
        }
    }
    if position != 0 {
        return None;
    }
    for cell in &mut cells {
        let state = &mut next[usize::from(cell.symbol)];
        cell.bits = (log - state.checked_ilog2()?) as u8;
        cell.base = ((usize::from(*state) << cell.bits) - size) as u16;
        *state += 1;
    }
    Some(cells)
}

/// Таблица Хаффмана: по следующим битам — символ и длина его кода.
fn huffman(input: &mut &[u8]) -> Option<Vec<(u8, u8)>> {
    let header = usize::from(byte(input)?);
    let mut weights = Vec::new();
    if header >= 128 {
        let count = header - 127;
        for pair in take(input, count.div_ceil(2))? {
            weights.extend([pair >> 4, pair & 15]);
        }
        weights.truncate(count);
    } else {
        let mut packed = take(input, header)?;
        let cells = distribution(&mut packed, 6, 255)?;
        let mut bits = Backward::new(packed)?;
        let mut states = [0; 2];
        for state in &mut states {
            *state = bits.read(log(&cells)) as usize;
        }
        // Два состояния чередуются, пока для перехода хватает битов.
        for turn in (0..2).cycle() {
            let cell = cells[states[turn]];
            weights.push(cell.symbol);
            states[turn] = cell.next(&mut bits);
            if bits.left < 0 {
                weights.push(cells[states[1 - turn]].symbol);
                break;
            }
            if weights.len() > 255 {
                return None;
            }
        }
    }

    // Вес последнего символа не записан: он дополняет сумму до степени двойки.
    let mut sum = 0_u32;
    for &weight in &weights {
        if u32::from(weight) > HUFFMAN_LOG {
            return None;
        }
        sum += (1 << weight) >> 1;
    }
    let width = sum.checked_ilog2()? + 1;
    let rest = (1 << width) - sum;
    if width > HUFFMAN_LOG || !rest.is_power_of_two() || weights.len() > 255 {
        return None;
    }
    weights.push(rest.ilog2() as u8 + 1);

    let mut table = Vec::with_capacity(1 << width);
    for weight in 1..=width as u8 {
        for (symbol, _) in weights.iter().enumerate().filter(|(_, &w)| w == weight) {
            let entry = (symbol as u8, width as u8 + 1 - weight);
            table.resize(table.len() + (1 << (weight - 1)), entry);
        }
    }
    Some(table)
}
