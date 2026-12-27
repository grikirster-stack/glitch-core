//! Рисунок склянки в полёте (`WaterFlask._draw`). Как она летит — в `world/flask.rs`.

use crate::{
    canvas::{Canvas, Rect},
    catalog::{Catalog, Form, Rgba},
    math::{sin, Vec2},
    tilt::Tilt,
};

const WATER: Rgba = Rgba::opaque(0x4FA3D9);
const RIM: Rgba = Rgba::opaque(0x3F6E7E);
const CORK: Rgba = Rgba::opaque(0xB07A4A);

/// Цвет того, что в ней: зелья или воды.
pub fn liquid(catalog: &Catalog, potion: Option<Form>) -> Rgba {
    potion.map_or(WATER, |form| catalog.item(form.potion()).color)
}

/// Рисует её вокруг точки `at`: круглое донце, горлышко с пробкой. `spin` — часы вращения.
pub fn draw(canvas: &mut Canvas, at: Vec2, spin: f64, liquid: Rgba) {
    let first = canvas.list.len();
    canvas.move_to(Vec2::default());
    for (x, y, w, h, color) in [
        (-3., -1., 6., 5., RIM),
        (-2., 0., 4., 3., liquid),
        (-2., 0., 1., 1., Rgba::WHITE),
        (-1., -4., 2., 3., RIM),
        (-1., -5., 2., 1., CORK),
    ] {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
    canvas.move_to(at);
    Tilt::by(sin(spin) * 0.6).apply(canvas, first);
}
