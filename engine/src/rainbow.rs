//! Радужный кот, его след и белый столб над запущенным ядром (scripts/entities/rainbow_cat.gd,
//! `_on_trail_draw` и `_draw_column` из scripts/ui/world_fx.gd).

use crate::{
    art::pal::BEAM,
    body::center,
    canvas::{Canvas, Rect},
    catalog::{balance::CAT_TRAIL_LIFE, Rgba},
    machines::RAINBOW,
    math::{round, sin, Vec2},
    worldgen::Cell,
};

const BODY: Rgba = Rgba::rgb(0.93, 0.94, 0.96);
const OUTLINE: Rgba = Rgba::rgb(0.17, 0.13, 0.22);
const EYE: Rgba = Rgba::rgb(0.12, 0.13, 0.16);
const NOSE: Rgba = Rgba::rgb(0.94, 0.45, 0.55);
/// Ширина следа и столба, пиксели.
const TRAIL: f64 = 9.0;
const COLUMN: f64 = 6.0;

/// Кот вокруг начала координат. `time` — сколько секунд он летает.
pub fn cat(canvas: &mut Canvas, facing: i32, time: f64) {
    let y = round(sin(time * 8.0)) as f32;
    // Лапы бегут в противофазе.
    let step = if sin(time * 14.0) > 0.0 { 1.0 } else { -1.0 };
    let mut part = |x: f32, y: f32, w: f32, h: f32, ink: Option<Rgba>| {
        let x = if facing < 0 { -x - w } else { x };
        let rect = Rect::new(x, y, w, h);
        match ink {
            Some(ink) => canvas.rect(rect, ink),
            None => {
                canvas.rect(rect.grow(1.0), OUTLINE);
                canvas.rect(rect, BODY);
            }
        }
    };
    for [left, top, wide, tall] in [
        [-7.0, -5.0, 14.0, 8.0],
        [5.0, -8.0, 6.0, 6.0],
        [6.0, -11.0, 2.0, 3.0],
        [9.0, -11.0, 2.0, 3.0],
        [-4.0, 3.0 + step, 2.0, 3.0],
        [1.0, 3.0 - step, 2.0, 3.0],
    ] {
        part(left, top + y, wide, tall, None);
    }
    for (left, top, ink) in [(8.0, -7.0, EYE), (10.0, -7.0, EYE), (9.0, -5.0, NOSE)] {
        part(left, top + y, 1.0, 1.0, Some(ink));
    }
}

/// След — лента из шести цветов, красный сверху, куда бы кот ни летел. `dots` — точки по порядку и
/// сколько секунд каждой.
pub fn trail(canvas: &mut Canvas, dots: impl Iterator<Item = (Vec2, f64)> + Clone) {
    let band = TRAIL / RAINBOW.len() as f64;
    for ((from, age), (to, _)) in dots.clone().zip(dots.skip(1)) {
        let way = to - from;
        if way.x * way.x + way.y * way.y < 0.25 {
            continue;
        }
        let way = way.normalized();
        let mut up = Vec2 {
            x: -way.y,
            y: way.x,
        };
        if up.y > 0.0 || up.y.abs() < 0.00001 && up.x > 0.0 {
            up = Vec2 { x: -up.x, y: -up.y };
        }
        let alpha = (1.0 - age / CAT_TRAIL_LIFE).clamp(0.0, 1.0);
        for (number, color) in (0..).zip(RAINBOW) {
            let shift = up * (TRAIL * 0.5 - band * (f64::from(number) + 0.5));
            canvas.stroke(from + shift, to + shift, band, BEAM[color].alpha(alpha));
        }
    }
}

/// Столб от ядра до верха мира.
pub fn column(canvas: &mut Canvas, core: Cell) {
    let ends = [0, core.y].map(|y| center((core.x, y)));
    canvas.stroke(ends[0], ends[1], COLUMN, Rgba::WHITE.alpha(0.85));
}
