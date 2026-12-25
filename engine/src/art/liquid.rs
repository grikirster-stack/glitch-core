//! Вода и лава.
use super::{pal, Picture, SIZE};
use crate::rng::Rng;

/// Клеток воды, после которых цвет больше не темнеет (`DB.WATER_DEPTH`).
const DEPTH: i32 = 4;

/// Вода под столбом в `height` пикселей от низа этой клетки до поверхности.
/// Цвет меняется ступенями по четыре пикселя, на границе клеток шва нет.
pub(super) fn water(height: i32) -> Picture {
    let mut t = Picture::new();
    for y in 0..SIZE {
        let depth = height - SIZE + y;
        if depth < 0 {
            continue;
        }
        let pressure = (f64::from(depth / 4 * 4) / f64::from(DEPTH * SIZE)).min(1.0);
        let water = pal::WATER_TOP
            .lerp(pal::WATER_DEEP, pressure)
            .alpha(0.55 + (0.91 - 0.55) * pressure);
        for x in 0..SIZE {
            let color = if depth == 0 {
                pal::WATER_HI.alpha(0.95)
            } else if depth == 1 && matches!(x, 1 | 2 | 6 | 7 | 8 | 13) {
                pal::WATER_HI.alpha(0.64)
            } else if y % 4 == 2 && ((x >> 2) + (y >> 2)) % 2 == 0 {
                water.lightened(0.08)
            } else {
                water
            };
            t.set(x, y, color);
        }
    }
    t
}

pub(super) fn lava(t: &mut Picture, rng: &mut Rng) {
    let cells: [f32; 64] = core::array::from_fn(|_| rng.randf());
    for y in 0..SIZE {
        for x in 0..SIZE {
            let n = f64::from(cells[((y >> 1) * 8 + (x >> 1)) as usize]);
            let color = if n > 0.82 {
                pal::LAVA_HI
            } else if n < 0.18 {
                pal::LAVA.darkened(0.25)
            } else {
                pal::LAVA
            };
            t.set(x, y, color);
        }
    }
}
