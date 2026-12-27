//! Один слой наброска из PackedByteArray.compress(COMPRESSION_DEFLATE).
//! Обёртка zlib (RFC 1950), блоки DEFLATE (RFC 1951). Под выход выделяем
//! ровно площадь рамки, таблицы кодов имеют фиксированный размер.
use super::MAX_CELLS;
use alloc::vec::Vec;

pub(super) fn decompress(bytes: &[u8], size: usize) -> Option<Vec<u8>> {
    if !(1..=MAX_CELLS).contains(&size) {
        return None;
    }
    let (header, bytes) = bytes.split_first_chunk::<2>()?;
    let [method, flags] = *header;
    // Метод 8, окно до 32 КиБ, без внешнего словаря.
    if method & 15 != 8
        || method >> 4 > 7
        || flags & 32 != 0
        || !u16::from_be_bytes(*header).is_multiple_of(31)
    {
        return None;
    }
    let window = 1usize << (8 + (method >> 4));
    let (data, checksum) = bytes.split_last_chunk::<4>()?;
    let mut bits = Bits {
        data,
        value: 0,
        left: 0,
    };
    let mut out = Vec::with_capacity(size);
    loop {
        let last = bits.read(1)? != 0;
        match bits.read(2)? {
            0 => bits.stored(&mut out, size)?,
            kind @ (1 | 2) => {
                let (literals, distances) = if kind == 1 {
                    fixed()?
                } else {
                    dynamic(&mut bits)?
                };
                coded(&mut bits, &mut out, size, window, &literals, &distances)?;
            }
            _ => return None,
        }
        if last {
            break;
        }
    }
    // После конца допустимы только оставшиеся биты уже начатого байта.
    if !bits.data.is_empty() || out.len() != size || adler32(&out) != u32::from_be_bytes(*checksum)
    {
        return None;
    }
    Some(out)
}

pub(super) fn adler32(data: &[u8]) -> u32 {
    let (mut a, mut b) = (1u32, 0u32);
    for &byte in data {
        a = (a + u32::from(byte)) % 65521;
        b = (b + a) % 65521;
    }
    (b << 16) | a
}

struct Bits<'a> {
    data: &'a [u8],
    value: usize,
    left: usize,
}

impl Bits<'_> {
    /// Числа читаются младшим битом вперёд. За раз нужно не больше 13 бит.
    fn read(&mut self, n: usize) -> Option<usize> {
        while self.left < n {
            let (&byte, rest) = self.data.split_first()?;
            self.data = rest;
            self.value |= usize::from(byte) << self.left;
            self.left += 8;
        }
        let value = self.value & ((1 << n) - 1);
        self.value >>= n;
        self.left -= n;
        Some(value)
    }

    fn stored(&mut self, out: &mut Vec<u8>, size: usize) -> Option<()> {
        // Несжатый блок начинается с границы байта.
        self.value = 0;
        self.left = 0;
        let (&[a, b, c, d], rest) = self.data.split_first_chunk::<4>()?;
        let len = u16::from_le_bytes([a, b]);
        if len != !u16::from_le_bytes([c, d]) || usize::from(len) > size - out.len() {
            return None;
        }
        let (raw, rest) = rest.split_at_checked(len.into())?;
        out.extend_from_slice(raw);
        self.data = rest;
        Some(())
    }
}

enum Alphabet {
    Lengths,
    Literals,
    Distances,
}

/// Канонический код Хаффмана: сколько кодов каждой длины и символы
/// в порядке кодов. Длины 1..=15, нулевая означает отсутствие символа.
struct Codes {
    counts: [usize; 16],
    symbols: [u16; 288],
}

impl Codes {
    fn new(lengths: &[u8], alphabet: Alphabet) -> Option<Self> {
        let mut counts = [0usize; 16];
        for &length in lengths {
            *counts.get_mut(usize::from(length))? += 1;
        }
        let mut offsets = [0; 16];
        let (mut free, mut used) = (1usize, 0);
        for i in 1..=15 {
            // Каждую свободную ветку можно продлить нулём или единицей.
            free = (2 * free).checked_sub(counts[i])?;
            offsets[i] = used;
            used += counts[i];
        }
        if free != 0 {
            // Неполное дерево допустимо для одного однобитного символа.
            // Блок из одних литералов может совсем не иметь расстояний.
            match alphabet {
                Alphabet::Lengths => return None,
                Alphabet::Distances if lengths == [0] => (),
                _ if used == 1 && counts[1] == 1 => (),
                _ => return None,
            }
        }
        let mut symbols = [0; 288];
        for (symbol, &length) in lengths.iter().enumerate() {
            if length != 0 {
                let next = &mut offsets[usize::from(length)];
                *symbols.get_mut(*next)? = symbol as u16;
                *next += 1;
            }
        }
        Some(Self { counts, symbols })
    }

    fn symbol(&self, bits: &mut Bits) -> Option<usize> {
        // У кодов первым идёт старший бит. Храним номер относительно
        // первого кода этой длины, пропуская группы более коротких кодов.
        let (mut index, mut start) = (0, 0);
        for &count in &self.counts[1..] {
            index = 2 * index + bits.read(1)?;
            if index < count {
                return Some(usize::from(self.symbols[start + index]));
            }
            start += count;
            index -= count;
        }
        None
    }
}

fn fixed() -> Option<(Codes, Codes)> {
    let mut lengths = [8; 288];
    lengths[144..256].fill(9);
    lengths[256..280].fill(7);
    Some((
        Codes::new(&lengths, Alphabet::Literals)?,
        Codes::new(&[5; 32], Alphabet::Distances)?,
    ))
}

fn dynamic(bits: &mut Bits) -> Option<(Codes, Codes)> {
    // Порядок длин из RFC 1951 §3.2.7.
    const ORDER: [usize; 19] = [
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
    ];
    let literals = 257 + bits.read(5)?;
    let distances = 1 + bits.read(5)?;
    if literals > 286 || distances > 30 {
        return None;
    }
    let mut lengths = [0; 19];
    for &i in &ORDER[..4 + bits.read(4)?] {
        lengths[i] = bits.read(3)? as u8;
    }
    let codes = Codes::new(&lengths, Alphabet::Lengths)?;
    // Повтор может начаться в первом алфавите и закончиться во втором.
    let mut table = [0u8; 286 + 30];
    let table = &mut table[..literals + distances];
    let mut at = 0usize;
    while at < table.len() {
        let (length, count) = match codes.symbol(bits)? {
            n @ 0..=15 => (n as u8, 1),
            16 => (table[at.checked_sub(1)?], 3 + bits.read(2)?),
            17 => (0, 3 + bits.read(3)?),
            18 => (0, 11 + bits.read(7)?),
            _ => return None,
        };
        table.get_mut(at..at + count)?.fill(length);
        at += count;
    }
    if table[256] == 0 {
        return None; // нет кода конца блока
    }
    Some((
        Codes::new(&table[..literals], Alphabet::Literals)?,
        Codes::new(&table[literals..], Alphabet::Distances)?,
    ))
}

fn coded(
    bits: &mut Bits,
    out: &mut Vec<u8>,
    size: usize,
    window: usize,
    literals: &Codes,
    distances: &Codes,
) -> Option<()> {
    // Начала диапазонов из RFC 1951 §3.2.5. Разрядность добавки растёт
    // каждые четыре кода длины и каждые два кода расстояния.
    const LENGTH: [usize; 28] = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
        131, 163, 195, 227,
    ];
    const DISTANCE: [usize; 30] = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
        2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
    ];
    loop {
        let length = match literals.symbol(bits)? {
            byte @ 0..=255 if out.len() < size => {
                out.push(byte as u8);
                continue;
            }
            256 => return Some(()),
            symbol @ 257..=284 => {
                let code = symbol - 257;
                LENGTH[code] + bits.read((code / 4).saturating_sub(1))?
            }
            285 => 258,
            _ => return None,
        };
        let code = distances.symbol(bits)?;
        let back = *DISTANCE.get(code)? + bits.read((code / 2).saturating_sub(1))?;
        if back > window || back > out.len() || length > size - out.len() {
            return None;
        }
        // Начало копии может стать источником её же продолжения.
        for _ in 0..length {
            out.push(out[out.len() - back]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // zlib.compress(bytes(1)) и zlib.compress(b"abcde" * 2400).
    const ONE: &[u8] = &[120, 156, 99, 0, 0, 0, 1, 0, 1];
    const FULL: &[u8] = &[
        120, 156, 237, 196, 57, 1, 0, 0, 8, 4, 160, 172, 231, 211, 191, 130, 49, 92, 96, 32, 213,
        179, 145, 36, 73, 146, 36, 73, 146, 36, 73, 146, 36, 73, 146, 36, 73, 146, 36, 233, 183, 3,
        110, 82, 33, 175,
    ];

    #[test]
    fn fixed_blocks_keep_the_exact_number_of_cells() {
        assert_eq!(decompress(ONE, 1).unwrap(), [0]);
        let short = [
            120, 156, 99, 96, 100, 98, 102, 97, 101, 99, 231, 224, 228, 226, 230, 225, 229, 3, 0,
            2, 63, 0, 106,
        ];
        assert_eq!(
            decompress(&short, 15).unwrap(),
            (0..15).collect::<Vec<u8>>()
        );
        assert!(decompress(&short, 16).is_none());
        assert!(decompress(&short, 14).is_none());
    }

    #[test]
    fn stored_blocks_and_flush_do_not_reset_the_history() {
        let stored = b"\x78\x01\x01\x0c\x00\xf3\xffabcabcabcabc\x1d\xe0\x04\x99";
        // Z_SYNC_FLUSH после «abc» даёт пустой несжатый блок между двумя сжатыми.
        let flushed =
            b"\x78\x9c\x4a\x4c\x4a\x06\x00\x00\x00\xff\xff\x4b\x84\x21\x00\x1d\xe0\x04\x99";
        for data in [stored.as_slice(), flushed.as_slice()] {
            assert_eq!(decompress(data, 12).unwrap(), b"abcabcabcabc");
        }
        let mut bad = *stored;
        bad[5] ^= 1;
        assert!(decompress(&bad, 12).is_none());
        assert!(decompress(stored, 11).is_none());
    }

    #[test]
    fn dynamic_tables_with_overlapping_copies_and_without_distances() {
        assert_eq!(decompress(FULL, 12_000).unwrap(), b"abcde".repeat(2400));
        assert!(decompress(FULL, 11_999).is_none());
        // Два однобитных кода: нулевой байт и конец блока. Ссылок нет.
        let literal = [
            120, 156, 5, 192, 129, 8, 0, 0, 0, 0, 160, 253, 169, 79, 0, 1, 0, 1,
        ];
        assert_eq!(decompress(&literal, 1).unwrap(), [0]);
    }

    #[test]
    fn a_copy_must_fit_the_window_declared_in_the_header() {
        // 257 несжатых байт, затем копия первых трёх на расстоянии 257.
        let mut data = b"\x78\x9c\x00\x01\x01\xfe\xfe".to_vec();
        data.extend(0..=255);
        data.extend([b't', 3, 6, 0, 0, 173, 236, 127, 248]);
        assert_eq!(&decompress(&data, 260).unwrap()[257..], &[0, 1, 2]);
        data[..2].copy_from_slice(&[8, 29]); // допустимый заголовок с окном 256
        assert!(decompress(&data, 260).is_none());
    }

    #[test]
    fn rejects_bad_envelopes_truncation_and_trailing_data() {
        for size in [0, MAX_CELLS + 1, usize::MAX] {
            assert!(decompress(ONE, size).is_none());
        }
        for end in 0..FULL.len() {
            assert!(decompress(&FULL[..end], MAX_CELLS).is_none());
        }
        for header in [[120, 157], [121, 24], [136, 28], [120, 32]] {
            let mut bad = ONE.to_vec();
            bad[..2].copy_from_slice(&header);
            assert!(decompress(&bad, 1).is_none());
        }
        let mut bad = ONE.to_vec();
        bad[8] ^= 1;
        assert!(decompress(&bad, 1).is_none());
        let mut extra = ONE.to_vec();
        extra.insert(5, 0);
        assert!(decompress(&extra, 1).is_none());
    }

    #[test]
    fn rejects_invalid_codes_and_repeats() {
        let invalid: &[&[u8]] = &[
            &[7],                       // неизвестный тип блока
            &[27, 3, 0],                // код длины 286
            &[3, 2, 0],                 // ссылка до первого байта
            &[99, 0, 62, 0],            // код расстояния 30
            &[5, 0, 2, 36],             // повтор до первой длины
            &[5, 0, 128, 228, 255, 31], // два повтора выходят за конец таблицы
        ];
        for body in invalid {
            let mut bad = ONE[..2].to_vec();
            bad.extend_from_slice(body);
            bad.extend_from_slice(&ONE[5..]);
            assert!(decompress(&bad, 1).is_none());
        }
        assert!(Codes::new(&[1, 1, 1], Alphabet::Literals).is_none());
        assert!(Codes::new(&[2, 2], Alphabet::Literals).is_none());
        assert!(Codes::new(&[1], Alphabet::Lengths).is_none());
    }
}
