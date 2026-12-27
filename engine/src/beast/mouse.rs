//! Мышка (мышиное зелье): маленькая, с большими круглыми ушками.

use super::{head, Beast, Pen, BELL, DARK, PINK};

/// Мышка ниже котика, и ступни у неё ближе к середине.
const FEET: f32 = 5.;

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let step = beast.step();
    let coat = beast.tinted(pen.look.fur());
    // Бежит — подпрыгивает на точку, стоит — дышит: ушки чуть ходят.
    let top = FEET - 11. - step;
    let ear = if beast.walk.is_some() {
        0.
    } else {
        beast.sway(2., 0.6)
    };
    pen.dots(
        (0., top),
        &[
            // Тонкий хвост дугой.
            (-7., 8., 1., 1., PINK),
            (-8., 7., 1., 1., PINK),
            (-9., 6., 1., 1., PINK),
            (-9., 5., 1., 1., PINK),
            (-8., 4., 1., 1., PINK),
            (-6., 5., 10., 5., DARK),
            (-5., 4., 8., 1., DARK),
            (-5., 5., 8., 4., coat),
            (-4., 9., 6., 1., coat.lightened(0.35)),
            (-5., 5., 3., 1., coat.lightened(0.18)),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (4., top + 5.));
    } else {
        pen.dots(
            (0., top),
            &[
                (1., 3., 6., 7., DARK),
                (7., 6., 2., 3., DARK),
                (2., 4., 4., 5., coat),
                (6., 6., 1., 2., coat),
                (7., 7., 1., 1., PINK),
                (4., 5., 1., 2., DARK),
                (0., ear, 4., 4., DARK),
                (1., 1. + ear, 2., 2., PINK),
                (4., 1. + ear, 3., 3., DARK),
                (5., 2. + ear, 1., 1., PINK),
            ],
        );
    }
    pen.dots((0., top), &[(1., 8., 1., 1., BELL)]);
    pen.dots(
        (0., FEET - 1.),
        &[
            (-4. - step, 0., 2., 1., PINK),
            (1. + step, 0., 2., 1., PINK),
        ],
    );
}
