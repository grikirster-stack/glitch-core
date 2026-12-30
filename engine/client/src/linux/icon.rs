//! Значок окна: тот же, что у программы Windows. X11 ждёт точки, поэтому рисунки PNG распаковываем сами.
use mur_glitch_core::deflate;

const ICON: &[u8] = include_bytes!("../../../../assets/icon/icon.ico");
/// Какие размеры отдаём: для списка окон и для переключения Alt+Tab.
const SIZES: [u8; 3] = [32, 64, 128];

/// Рисунок PNG без чересстрочности, восемь бит на цвет, с прозрачностью: ширина, высота и точки ARGB.
fn decode(png: &[u8]) -> Option<Vec<u32>> {
    let word = |at: usize| Some(u32::from_be_bytes(*png.get(at..)?.first_chunk()?));
    let (wide, tall) = (word(16)?, word(20)?);
    if png.get(24..29)? != [8, 6, 0, 0, 0] {
        return None;
    }
    let mut packed = Vec::new();
    let mut at = 8;
    while let (Some(size), Some(kind)) = (word(at), png.get(at + 4..at + 8)) {
        let size = size as usize;
        if kind == b"IDAT" {
            packed.extend_from_slice(png.get(at + 8..at + 8 + size)?);
        }
        at += 12 + size;
    }
    let row = wide as usize * 4;
    // Вокруг сжатых данных — два байта заголовка zlib и четыре байта суммы.
    let packed = packed.get(2..packed.len().checked_sub(4)?)?;
    let data = deflate::unpack(packed, (row + 1) * tall as usize)?;
    let mut above = vec![0u8; row];
    let mut dots = vec![wide, tall];
    for line in data.chunks_exact(row + 1) {
        let (filter, line) = (line[0], &line[1..]);
        let mut now = vec![0u8; row];
        for i in 0..row {
            let left = if i < 4 { 0 } else { now[i - 4] };
            let corner = if i < 4 { 0 } else { above[i - 4] };
            let guess = match filter {
                0 => 0,
                1 => left,
                2 => above[i],
                3 => ((u16::from(left) + u16::from(above[i])) / 2) as u8,
                4 => nearest(left, above[i], corner),
                _ => return None,
            };
            now[i] = line[i].wrapping_add(guess);
        }
        let argb = |dot: &[u8]| u32::from_be_bytes([dot[3], dot[0], dot[1], dot[2]]);
        dots.extend(now.chunks_exact(4).map(argb));
        above = now;
    }
    Some(dots)
}

/// Сосед, к которому ближе всего сумма левого и верхнего без углового (фильтр Paeth).
fn nearest(left: u8, above: u8, corner: u8) -> u8 {
    let [a, b, c] = [left, above, corner].map(i32::from);
    let guess = a + b - c;
    let far = |side: i32| (guess - side).abs();
    if far(a) <= far(b) && far(a) <= far(c) {
        left
    } else if far(b) <= far(c) {
        above
    } else {
        corner
    }
}

/// Значок всех размеров подряд, как его ждёт рабочий стол.
pub fn icon() -> Vec<u32> {
    let half = |at: usize| usize::from(u16::from_le_bytes([ICON[at], ICON[at + 1]]));
    let word = |at: usize| half(at) | half(at + 2) << 16;
    let entries = (0..half(4)).map(|i| 6 + i * 16);
    let wanted = entries.filter(|&at| SIZES.contains(&ICON[at]));
    let pictures = wanted.filter_map(|at| {
        let (size, start) = (word(at + 8), word(at + 12));
        decode(ICON.get(start..start + size)?)
    });
    pictures.flatten().collect()
}

#[test]
fn the_icon_has_a_cat_on_a_clear_ground() {
    let icon = icon();
    let mut rest = &icon[..];
    for size in SIZES.map(usize::from) {
        let (picture, tail) = rest.split_at(2 + size * size);
        assert_eq!(picture[..2], [size as u32; 2]);
        let solid = picture[2..].iter().filter(|dot| **dot >> 24 == 255).count();
        assert!(solid > size * size / 4, "{size}: {solid}");
        rest = tail;
    }
    assert!(rest.is_empty());
}
