//! Рисунок живности озёр (`WaterLife._draw`): рыбка машет хвостом, рачок перебирает лапками.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, sin},
    pixels::edge,
    world::Critter,
};

const FISH: [Rgba; 4] = [
    Rgba::opaque(0xF0A040),
    Rgba::opaque(0x6FB8E8),
    Rgba::opaque(0xFF8AC0),
    Rgba::opaque(0xFFE070),
];
const CRAB: Rgba = Rgba::opaque(0xE0604A);
const EYE: Rgba = Rgba::opaque(0x1A1418);

/// Рисует её там, где она плывёт. `time` — общие часы живности.
pub fn draw(canvas: &mut Canvas, critter: &Critter, time: f64) {
    let middle = critter.at.rounded();
    let mut part = |x: i32, y: i32, w: u8, h: u8, color| {
        let place = Rect::new(middle.x + x as f32, middle.y + y as f32, w.into(), h.into());
        canvas.rect(place, color);
    };
    if critter.is_crab {
        let step = round(time * 6. % 2.);
        let paw = CRAB.darkened(0.3);
        part(-3, -4, 7, 3, edge(CRAB));
        part(-2, -3, 5, 2, CRAB);
        part(-5, -5, 2, 2, CRAB);
        part(4, -5, 2, 2, CRAB);
        part(-3 + step, -1, 1, 1, paw);
        part(2 - step, -1, 1, 1, paw);
        part(-1, -5, 1, 1, EYE);
        part(1, -5, 1, 1, EYE);
        return;
    }
    let color = FISH[usize::from(critter.color) % FISH.len()];
    let wag = round(sin(time * 10. + critter.phase));
    let is_right = critter.facing > 0;
    part(-4, -2, 8, 4, edge(color));
    part(-3, -1, 6, 2, color);
    part(-3, -2, 5, 1, color.lightened(0.25));
    part(
        if is_right { -7 } else { 6 },
        -2 + wag,
        2,
        4,
        color.darkened(0.15),
    );
    part(if is_right { 2 } else { -3 }, -1, 1, 1, EYE);
}
