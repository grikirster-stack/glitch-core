//! Вид дерева по генам нашивки и окраса (Dna, scripts/core/dna.gd).

use super::{read, CELLS, COAT, COATS, COLORS, FRAME, LEAN, MASS, SHARES, TALL, THREADS, WIDE};
use crate::{cat::Look, catalog::Rgba, math::Vec2};

/// Нитки ателье от ластика до персиковой (`Atelier.PALETTE`).
pub const PALETTE: [Rgba; THREADS] = [
    Rgba::hex(0),
    Rgba::opaque(0xF4F0E6),
    Rgba::opaque(0x1E1A22),
    Rgba::opaque(0x8C8794),
    Rgba::opaque(0xE0483E),
    Rgba::opaque(0xF08A2E),
    Rgba::opaque(0xF2D03B),
    Rgba::opaque(0x8ED443),
    Rgba::opaque(0x3E9E55),
    Rgba::opaque(0x2FB5A8),
    Rgba::opaque(0x5CC3F0),
    Rgba::opaque(0x3E6FD8),
    Rgba::opaque(0x7B4BC8),
    Rgba::opaque(0xF07AB0),
    Rgba::opaque(0x8E623E),
    Rgba::opaque(0xF4C89A),
];

/// Нитка нашивки по частоте. Нулевая — главный цвет, вторая и дальше — третий.
pub(crate) fn thread(dna: i64, k: usize) -> u8 {
    read(dna, COLORS[k.min(2)]) as u8
}

/// Цвет этой нитки.
pub fn color(dna: i64, k: usize) -> Rgba {
    PALETTE[usize::from(thread(dna, k))]
}

/// К светлой коре примешивается цвет шёрстки, к тёмной — цвет её рисунка.
pub fn bark<const N: usize>(dna: i64, base: [Rgba; N]) -> [Rgba; N] {
    let coat = read(dna, COAT);
    if !(1..=COATS).contains(&coat) {
        return base;
    }
    let [fur, mark, _] = Look((coat - 1) as u16).colors();
    core::array::from_fn(|i| {
        let t = i as f64 / N.saturating_sub(1).max(1) as f64;
        let shade = fur.lerp(mark, t).darkened(0.12 + 0.42 * t);
        base[i].lerp(shade, 0.55)
    })
}

// Color.h и Color.s считаются в f32, а в выражениях GDScript становятся f64.
fn hue_saturation(Rgba { r, g, b, .. }: Rgba) -> (f64, f64) {
    let max = r.max(g).max(b);
    let delta = max - r.min(g).min(b);
    if delta == 0. {
        return (0., 0.);
    }
    let h = if r == max {
        (g - b) / delta
    } else if g == max {
        2. + (b - r) / delta
    } else {
        4. + (r - g) / delta
    } / 6.;
    (
        f64::from(if h < 0. { h + 1. } else { h }),
        f64::from(delta / max),
    )
}

// Color.from_hsv для тона в пределах одного оборота.
pub(crate) fn hsv(h: f64, s: f64, v: f32) -> Rgba {
    let sector = h as f32 * 6.;
    let i = sector as u8;
    let f = sector - f32::from(i);
    let s = s as f32;
    let low = v * (1. - s);
    let down = v * (1. - s * f);
    let up = v * (1. - s * (1. - f));
    match i % 6 {
        0 => Rgba::rgb(v, up, low),
        1 => Rgba::rgb(down, v, low),
        2 => Rgba::rgb(low, v, up),
        3 => Rgba::rgb(low, down, v),
        4 => Rgba::rgb(up, low, v),
        _ => Rgba::rgb(v, low, down),
    }
}

/// Тона цвета от блика до холодной тени.
pub(crate) fn tones(base: Rgba) -> [Rgba; 6] {
    let (h, s) = hue_saturation(base);
    let shade = hsv((h + 0.06) % 1., (s * 0.8 + 0.25).min(1.), 0.13);
    let light = hsv(h, s * 0.25, 1.);
    [
        base.lerp(light, 0.66),
        base.lerp(light, 0.36),
        base,
        base.lerp(shade, 0.24),
        base.lerp(shade, 0.46),
        base.lerp(shade, 0.66),
    ]
}

/// Тона листвы.
pub fn leaf(dna: i64) -> [Rgba; 6] {
    tones(color(dna, 0))
}

/// Две пары цветов для серединок и лепестков.
pub fn bloom(dna: i64) -> [Rgba; 4] {
    let center = |c: Rgba| {
        let (h, s) = hue_saturation(c);
        c.lerp(hsv(h, s * 0.25, 1.), 0.45)
    };
    let (a, b) = (color(dna, 1), color(dna, 2));
    [center(a), a, center(b), b]
}

/// Чем осыпается крона и устлана земля под ней.
pub fn petals(dna: i64) -> [Rgba; 6] {
    let [glint, light, base, ..] = leaf(dna);
    [light, glint, light, color(dna, 1), base, color(dna, 2)]
}

// Границы интервала в Dna хранятся в Vector2, а lerpf работает в f64.
fn lerp(from: f32, to: f32, t: f64) -> f64 {
    let (from, to) = (f64::from(from), f64::from(to));
    from + (to - from) * t
}

/// Доля цветков в сетке кроны растёт с пестротой рисунка.
pub fn bloom_density(dna: i64) -> f64 {
    lerp(0.24, 0.55, read(dna, SHARES[1]) as f64 / 8.)
}

/// Масштаб полуосей кроны по заполнению холста и рамке нашивки.
pub fn crown_scale(dna: i64) -> Vec2 {
    let full = (read(dna, MASS) - 1) as f64 / (CELLS - 1) as f64;
    let size = lerp(0.86, 1.12, full);
    let axis =
        |gene, limit: usize| size * lerp(0.9, 1.1, read(dna, gene) as f64 / (limit - 1) as f64);
    Vec2::new(axis(FRAME[0], WIDE), axis(FRAME[1], TALL))
}

/// Сдвиг кроны в пикселях относительно ствола.
pub fn lean_px(dna: i64) -> f64 {
    (read(dna, FRAME[2]) - i64::from(LEAN)) as f64 * 3.
}

/// Доля просветов в кроне.
pub fn holes(dna: i64) -> f64 {
    read(dna, SHARES[0]) as f64 / 8. * 0.07
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dna::of;

    #[test]
    fn bark_keeps_old_trees_and_accepts_a_single_tone() {
        let wood = Rgba::opaque(0x7B4D33);
        let old = 0x1111;
        assert_eq!(bark(old, [wood]), [wood]);
        let dna = of(&[1; CELLS], 15);
        assert!(bark(dna, []).is_empty());
        let top = wood.lerp(Rgba::opaque(0x4E3F5C).darkened(0.12), 0.55);
        let foot = wood.lerp(Rgba::opaque(0x7FE6D2).darkened(0.54), 0.55);
        assert_eq!(bark(dna, [wood]), [top]);
        assert_eq!(bark(dna, [wood; 2]), [top, foot]);
    }

    #[test]
    fn petals_keep_the_three_threads_in_order() {
        let dna = 0x3fa1;
        let [glint, light, base, ..] = leaf(dna);
        let [_, blue, _, peach] = bloom(dna);
        assert_eq!(base, Rgba::opaque(0xF4F0E6));
        assert_eq!(blue, Rgba::opaque(0x5CC3F0));
        assert_eq!(peach, Rgba::opaque(0xF4C89A));
        assert_eq!(color(dna, usize::MAX), peach);
        assert_eq!(petals(dna), [light, glint, light, blue, base, peach]);
        assert_eq!(color(0, 0), Rgba::default());
        assert_eq!(tones(Rgba::WHITE)[0], Rgba::WHITE);
    }

    #[test]
    fn crown_at_the_edges_of_the_patch() {
        let mut patch = [0; CELLS];
        patch[0] = 4;
        let left = of(&patch, 0);
        assert_eq!(lean_px(left), -9.);
        assert_eq!(crown_scale(left).x, 0.86_f32 * 0.9);
        assert_eq!(holes(left), 0.);
        assert_eq!(bloom_density(left), f64::from(0.24_f32));
        patch[CELLS - 1] = 5;
        let sparse = of(&patch, 0);
        let full = of(&[4; CELLS], 0);
        assert_eq!(holes(sparse), 7. / 8. * 0.07);
        assert!(bloom_density(sparse) > bloom_density(full));
        assert_eq!(crown_scale(full).y, 1.12_f32 * 1.1);
        patch[0] = 0;
        assert_eq!(lean_px(of(&patch, 0)), 9.);
    }
}
