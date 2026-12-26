//! Канатка (scripts/world/cableway.gd): тросы между опорами и гондола на них.

use super::{bars, c, STEEL, STEEL_DARK, STEEL_LIGHT};
use crate::{
    canvas::Canvas,
    catalog::{balance::CABIN_CARGO, Rgba},
    math::Vec2,
    world::station,
    worldgen::Cell,
};

/// Трос выше пола станции.
const ATTACH: f64 = 44.;

const RED: Rgba = c(0xD64541);
const RED_DARK: Rgba = c(0x9E2E2B);
const RED_LIGHT: Rgba = c(0xF07A6E);

/// Чем гондола отличается от пустой и стоящей.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct CabinLook {
    /// Линия под лучом, и гондола ходит сама.
    pub is_automatic: bool,
    pub is_moving: bool,
    /// Сколько вещей везёт.
    pub load: u32,
}

/// Трос между опорами, в координатах мира.
pub fn rope(canvas: &mut Canvas, from: Cell, to: Cell) {
    let [from, to] = [from, to].map(|pylon| station(pylon).offset(0., -ATTACH));
    canvas.stroke(from, to, 1.5, STEEL_DARK);
    let light = |end: Vec2| end.offset(0., -0.5);
    canvas.stroke(light(from), light(to), 0.5, STEEL_LIGHT);
}

/// Гондола. Начало координат — середина её пола. Огонёк на крыше зелёный, когда она ходит
/// сама, и жёлтый, когда едет с седоком. Груз видно в окне.
pub fn cabin(canvas: &mut Canvas, look: CabinLook) {
    let glass = c(0xBFE6F5);
    let lamp = match look {
        CabinLook {
            is_automatic: true, ..
        } => c(0x7FE6D2),
        CabinLook {
            is_moving: true, ..
        } => c(0xFFD86E),
        _ => STEEL,
    };
    let picture = [
        (-0.5, -44., 1., 8., STEEL),
        (-2., -46., 4., 3., STEEL.lightened(0.3)),
        (-7., -36., 14., 36., RED),
        (-7., -36., 14., 4., RED_DARK),
        (-6., -35., 12., 1., RED_LIGHT),
        (-5., -30., 10., 18., glass.darkened(0.08)),
        (-5., -30., 2., 18., glass.lightened(0.4)),
    ];
    bars(canvas, &picture);
    // Полная гондола — три ящика друг на друге.
    let crates = (look.load * 3).div_ceil(CABIN_CARGO as u32).min(3);
    for number in 1..=crates {
        let top = -12. - 5. * number as f32;
        let picture = [
            (-4., top, 8., 5., c(0x7A4A2C)),
            (-3., top + 1., 6., 3., c(0xC89260)),
            (-1., top + 1., 2., 3., c(0xE8C48A)),
        ];
        bars(canvas, &picture);
    }
    let picture = [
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
