//! Саламандра (огненное зелье): огненная ящерка на задних лапах, пятнышки на спине — в окрасе котика.

use super::{head, Beast, Pen, BELL, DARK, FEET};
use crate::catalog::Rgba;

pub(super) const SKIN: Rgba = Rgba::opaque(0xFF8A3D);
pub(super) const SHADE: Rgba = Rgba::opaque(0xD9531E);
pub(super) const BELLY: Rgba = Rgba::opaque(0xFFD27A);
pub(super) const FLAME: Rgba = Rgba::opaque(0xFFB347);

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let (step, flick) = (beast.step(), beast.sway(6., 1.));
    let (skin, spot) = (beast.tinted(SKIN), pen.look.fur());
    let top = FEET - 23.;
    // Хвост дугой за спиной, кончик — язычок пламени.
    let tail = [(-5., 15.), (-7., 17.), (-8., 19.)];
    pen.dots(
        (0., top),
        &tail.map(|(x, y)| (x - 1., y - 1., 4., 4., DARK)),
    );
    pen.dots((0., top), &tail.map(|(x, y)| (x, y, 2., 2., SHADE)));
    pen.dots(
        (0., top),
        &[
            (-10., 20. + flick, 2., 1., BELLY),
            (-4. - step, 16., 4., 7., DARK),
            (step, 16., 4., 7., DARK),
            (-3. - step, 17., 2., 5., SHADE),
            (1. + step, 17., 2., 5., skin),
            (-4. - step, 22., 3., 1., skin),
            (1. + step, 22., 3., 1., skin),
            (-4., 7., 8., 11., DARK),
            (-3., 8., 6., 9., skin),
            (-3., 8., 1., 9., SHADE),
            (0., 9., 2., 7., BELLY),
            (-2., 10., 1., 1., spot),
            (-3., 13., 1., 1., spot),
            (-2., 15., 1., 1., spot),
            // Передняя лапка с коготками.
            (2., 10., 5., 3., DARK),
            (3., 11., 3., 1., skin),
            (6., 11., 1., 1., BELLY),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (1., top + 4.));
    } else {
        pen.dots(
            (0., top),
            &[
                (-3., 0., 10., 8., DARK),
                (7., 3., 2., 4., DARK),
                (-2., 1., 8., 6., skin),
                (6., 4., 2., 2., skin),
                (-2., 1., 2., 2., SHADE),
                (3., 2., 2., 2., Rgba::WHITE),
                (4., 2., 1., 2., DARK),
                (4., 5., 3., 1., DARK),
                (-1., 4., 1., 1., spot),
                // Гребешок пламени дрожит.
                (-1., -1., 1., 1., BELLY),
                (1., -2. + flick, 1., 2., FLAME),
                (3., -1., 1., 1., BELLY),
            ],
        );
    }
    pen.dots((0., top), &[(1., 7., 2., 2., BELL)]);
}
