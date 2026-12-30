//! Картинка файлом PNG: краски — палитрой, точки — их номерами, повторы сжаты.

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
    let [wide, tall] = [image.width, image.height].map(i32::to_be_bytes);
    // Восемь бит на точку, цвет из палитры, сжатие и порядок строк обычные.
    let head = [&wide[..], &tall, &[8, 3, 0, 0, 0]].concat();
    let palette = paints.iter().flat_map(|&[r, g, b, _]| [r, g, b]).collect();
    let mut file = MAGIC.to_vec();
    let parts = [
        (b"IHDR", head),
        (b"PLTE", palette),
        (b"IDAT", deflate::zlib(&rows)),
        (b"IEND", Vec::new()),
    ];
    for (name, body) in parts {
        file.extend((body.len() as u32).to_be_bytes());
        let part = [&name[..], &body].concat();
        file.extend(&part);
        file.extend(deflate::crc32(&part).to_be_bytes());
    }
    Some(file)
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
