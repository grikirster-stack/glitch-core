//! Нотка: взлетает над островком, чьё имя поют, и над котиком, который напевает в меню.

use crate::{catalog::Rgba, echo::tone};

/// Рисунок по строкам, контур вокруг него и огонёк, с которым смешан цвет голоса.
const NOTE: [&str; 9] = [
    "...##..", "...###.", "...#.##", "...#..#", "...#...", "...#...", "####...", "####...",
    ".##....",
];
const INK: Rgba = Rgba::opaque(0x3e3157);
const SPARK: Rgba = Rgba::rgb(1., 0.96, 0.65);

/// Ширина и высота без контура.
pub const SIZE: (i32, i32) = (NOTE[0].len() as i32, NOTE.len() as i32);

/// Нотка этого голоса с тёмным контуром: её видно и днём, и ночью. `dot` ставит точку: вправо и вниз от угла рисунка,
/// краска и какой долей она ложится.
pub fn draw(voice: u8, share: f32, dot: &mut dyn FnMut(i32, i32, Rgba, f32)) {
    let is_drawn = |x: i32, y: i32| {
        let row = usize::try_from(y).ok().and_then(|y| NOTE.get(y));
        let cell = usize::try_from(x).ok().and_then(|x| row?.as_bytes().get(x));
        cell == Some(&b'#')
    };
    let light = tone(voice).lerp(SPARK, 0.45);
    for y in -1..=SIZE.1 {
        for x in -1..=SIZE.0 {
            if is_drawn(x, y) {
                dot(x, y, light, share);
            } else if is_drawn(x - 1, y)
                || is_drawn(x + 1, y)
                || is_drawn(x, y - 1)
                || is_drawn(x, y + 1)
            {
                dot(x, y, INK, 0.7 * share);
            }
        }
    }
}
