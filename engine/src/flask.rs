//! Рисунок склянки в полёте (`WaterFlask._draw`). Как она летит — в `world/flask.rs`.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::sin,
    tilt::Tilt,
};

/// Вода в склянке.
pub const WATER: Rgba = Rgba::opaque(0x4FA3D9);
const RIM: Rgba = Rgba::opaque(0x3F6E7E);
const CORK: Rgba = Rgba::opaque(0xB07A4A);

/// Рисует её вокруг начала координат: круглое донце, горлышко с пробкой. `spin` — часы вращения.
pub fn draw(canvas: &mut Canvas, spin: f64, liquid: Rgba) {
    let first = canvas.list.len();
    for (x, y, w, h, color) in [
        (-3., -1., 6., 5., RIM),
        (-2., 0., 4., 3., liquid),
        (-2., 0., 1., 1., Rgba::WHITE),
        (-1., -4., 2., 3., RIM),
        (-1., -5., 2., 1., CORK),
    ] {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
    Tilt::by(sin(spin) * 0.6).apply(canvas, first);
}
