//! Картинка файлом PNG. Карта мира — палитрой: точки в ней — номера красок. Открытка — всеми цветами, и каждая её точка
//! крупная: мессенджер сожмёт картинку, а пиксели останутся ровными.

use crate::{deflate, pixels::Image};
use alloc::vec::Vec;

/// С этого начинается любой PNG.
const MAGIC: [u8; 8] = *b"\x89PNG\r\n\x1A\n";

/// Записать картинку без прозрачности. `None` — красок в ней больше, чем помещается в палитру: 256.
pub(crate) fn png(image: &Image) -> Option<Vec<u8>> {
    let mut paints = Vec::new();
    let mut rows = Vec::new();
    for row in image.pixels.chunks(image.width.max(1) as usize) {
        // Точки строки записаны как есть, без разницы с соседними.
        rows.push(0);
        for dot in row {
            let known = paints.iter().position(|paint| paint == dot);
            let number = known.unwrap_or_else(|| {
                paints.push(*dot);
                paints.len() - 1
            });
            rows.push(u8::try_from(number).ok()?);
        }
    }
    let palette = paints.iter().flat_map(|&[r, g, b, _]| [r, g, b]).collect();
    // Цвет из палитры.
    let head = head([image.width, image.height], 3);
    Some(pack(&[(b"IHDR", head), (b"PLTE", palette)], &rows))
}

/// Начало файла: размеры, восемь бит на цвет, сжатие и порядок строк обычные.
fn head(size: [i32; 2], colors: u8) -> Vec<u8> {
    let [wide, tall] = size.map(i32::to_be_bytes);
    [&wide[..], &tall, &[8, colors, 0, 0, 0]].concat()
}

/// Сложить части в файл: после них — сжатые строки.
fn pack(parts: &[(&[u8; 4], Vec<u8>)], rows: &[u8]) -> Vec<u8> {
    let rest = [(b"IDAT", deflate::zlib(rows)), (b"IEND", Vec::new())];
    let mut file = MAGIC.to_vec();
    for (name, body) in parts.iter().chain(&rest) {
        file.extend((body.len() as u32).to_be_bytes());
        let part = [&name[..], body].concat();
        file.extend(&part);
        file.extend(deflate::crc32(&part).to_be_bytes());
    }
    file
}

/// Снимок экрана всеми цветами: точки `0xRRGGBB` ряд за рядом, `wide` в каждом. Каждая станет квадратом `zoom` на `zoom`.
/// Строки записаны разницей с соседними, поэтому повторы ничего не весят.
pub fn photo(dots: &[u32], wide: usize, zoom: usize) -> Vec<u8> {
    const SUB: u8 = 1;
    const UP: u8 = 2;
    let (wide, zoom) = (wide.max(1), zoom.max(1));
    let tall = dots.len() / wide;
    let long = 1 + 3 * wide * zoom;
    let mut rows = Vec::with_capacity(tall * zoom * long);
    for row in dots.chunks_exact(wide) {
        rows.push(SUB);
        let mut left = [0; 3];
        for dot in row {
            let [_, r, g, b] = dot.to_be_bytes();
            let now = [r, g, b];
            rows.extend((0..3).map(|i| now[i].wrapping_sub(left[i])));
            rows.resize(rows.len() + 3 * (zoom - 1), 0);
            left = now;
        }
        for _ in 1..zoom {
            rows.push(UP);
            rows.resize(rows.len() + long - 1, 0);
        }
    }
    let size = [wide, tall].map(|side| (side * zoom) as i32);
    pack(&[(b"IHDR", head(size, 2))], &rows)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::Rgba;

    /// Две точки: чёрная и белая. Те же байты прочёл Pillow.
    #[test]
    fn a_picture_becomes_a_file() {
        let mut image = Image::new(2, 1);
        image.set(0, 0, Rgba::rgb(0., 0., 0.));
        image.set(1, 0, Rgba::rgb(1., 1., 1.));
        let file = [
            137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 2, 0, 0, 0, 1,
            8, 3, 0, 0, 0, 195, 252, 143, 184, 0, 0, 0, 6, 80, 76, 84, 69, 0, 0, 0, 255, 255, 255,
            165, 217, 159, 221, 0, 0, 0, 11, 73, 68, 65, 84, 120, 1, 99, 96, 96, 4, 0, 0, 4, 0, 2,
            139, 47, 60, 19, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
        ];
        assert_eq!(png(&image).unwrap(), file);
    }

    /// Две точки втрое крупнее: красная и синяя. Каждая строка снова складывается из тех же точек.
    #[test]
    fn a_photo_keeps_every_color_and_grows_evenly() {
        let file = photo(&[0xff0000, 0x3366ff], 2, 3);
        assert_eq!(file[..8], MAGIC);
        let number = |at: usize| u32::from_be_bytes(file[at..at + 4].try_into().unwrap());
        assert_eq!((number(16), number(20), file[25]), (6, 3, 2));
        let long = number(33) as usize;
        assert_eq!(&file[37..41], b"IDAT");
        let rows = deflate::decompress(&file[41..41 + long], 3 * (1 + 6 * 3)).unwrap();
        let mut above = [0u8; 18];
        for row in rows.chunks_exact(19) {
            let mut now = [0u8; 18];
            for (i, &byte) in row[1..].iter().enumerate() {
                let left = if i >= 3 { now[i - 3] } else { 0 };
                let known = if row[0] == 1 { left } else { above[i] };
                now[i] = byte.wrapping_add(known);
            }
            let (red, blue) = now.split_at(9);
            assert_eq!(red, [255, 0, 0].repeat(3));
            assert_eq!(blue, [0x33, 0x66, 0xff].repeat(3));
            above = now;
        }
    }

    #[test]
    fn the_palette_has_room_for_so_many_paints() {
        let mut image = Image::new(257, 1);
        for (dot, paint) in image.pixels.iter_mut().zip(0u32..) {
            *dot = paint.min(255).to_le_bytes();
        }
        assert!(png(&image).is_some());
        image.pixels[256] = [0, 1, 0, 0];
        assert_eq!(png(&image), None);
    }
}
