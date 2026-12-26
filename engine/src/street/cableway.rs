//! Канатка (scripts/world/cableway.gd): тросы между опорами и гондола на них.

use super::{bars, c, STEEL, STEEL_DARK, STEEL_LIGHT};
use crate::{canvas::Canvas, catalog::Rgba, math::Vec2, worldgen::Cell};

/// Трос выше пола станции.
const ATTACH: f64 = 44.;

const RED: Rgba = c(0xD64541);
const RED_DARK: Rgba = c(0x9E2E2B);
const RED_LIGHT: Rgba = c(0xF07A6E);

/// Пол станции у опоры: середина низа её клетки. Там стоит гондола.
pub fn station(pylon: Cell) -> Vec2 {
    let middle = f64::from(pylon.x * 16 + 8);
    Vec2::new(middle, f64::from((pylon.y + 1) * 16))
}

/// Трос между опорами, в координатах мира.
pub fn rope(canvas: &mut Canvas, from: Cell, to: Cell) {
    let [from, to] = [from, to].map(|pylon| station(pylon).offset(0., -ATTACH));
    canvas.stroke(from, to, 1.5, STEEL_DARK);
    let light = |end: Vec2| end.offset(0., -0.5);
    canvas.stroke(light(from), light(to), 0.5, STEEL_LIGHT);
}

/// Гондола. Начало координат — середина её пола. Огонёк на крыше горит, когда линия под
/// лучом и ходит сама.
pub fn cabin(canvas: &mut Canvas, is_powered: bool) {
    let glass = c(0xBFE6F5);
    let lamp = if is_powered { c(0x7FE6D2) } else { STEEL };
    let picture = [
        (-0.5, -44., 1., 8., STEEL),
        (-2., -46., 4., 3., STEEL.lightened(0.3)),
        (-7., -36., 14., 36., RED),
        (-7., -36., 14., 4., RED_DARK),
        (-6., -35., 12., 1., RED_LIGHT),
        (-5., -30., 10., 18., glass.darkened(0.08)),
        (-5., -30., 2., 18., glass.lightened(0.4)),
        (-7., -3., 14., 3., RED_DARK),
        (-7., -36., 1., 36., RED_LIGHT),
        (6., -36., 1., 36., RED_DARK),
        (3., -38., 2., 2., lamp),
    ];
    bars(canvas, &picture);
}

/// Передняя стенка гондолы: её рисуют поверх седока.
pub fn cabin_front(canvas: &mut Canvas) {
    let picture = [
        (-7., -11., 14., 11., RED),
        (-7., -11., 14., 1., RED_LIGHT),
        (-7., -3., 14., 3., RED_DARK),
        (-7., -36., 2., 36., RED),
        (5., -36., 2., 36., RED_DARK),
        (-7., -36., 14., 4., RED_DARK),
        (-6., -35., 12., 1., RED_LIGHT),
        (-3., -8., 6., 2., c(0xE3B341)),
    ];
    bars(canvas, &picture);
}
