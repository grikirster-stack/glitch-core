//! Пингвин (ледяное зелье): спинка — окрас котика в тёмном, оранжевые клюв и лапки. По снегу и в воде
//! едет на пузе.

use super::{head, Beast, Pen, Stance, BELL, FEET};
use crate::catalog::Rgba;

const BACK: Rgba = Rgba::opaque(0x2A2F3C);
pub(super) const BELLY: Rgba = Rgba::opaque(0xF4F8FF);
pub(super) const BEAK: Rgba = Rgba::opaque(0xFFA23A);
pub(super) const DARK: Rgba = Rgba::opaque(0x1B1F2A);

/// Спинка пингвина у котика такого окраса.
pub(super) fn back(coat: Rgba) -> Rgba {
    BACK.lerp(coat, 0.35)
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let back = beast.tinted(back(pen.look.fur()));
    if beast.stance == Stance::Slides {
        draw_sliding(pen, beast, back);
        return;
    }
    // Ковыляет: тельце переваливается.
    let sway = beast.step();
    let top = FEET - 20.;
    pen.dots(
        (0., FEET),
        &[
            (-4., -2., 3., 2., BEAK),
            (1., -2. - sway, 3., 2., BEAK),
        ],
    );
    pen.dots(
        (sway, top),
        &[
            (-5., 4., 10., 15., DARK),
            (-4., 5., 8., 13., back),
            (-1., 8., 4., 10., BELLY),
            // Крылышко.
            (-5., 9., 2., 6., DARK),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (sway, top + 3.));
    } else {
        pen.dots(
            (sway, top),
            &[
                (-4., 0., 8., 7., DARK),
                (-3., 1., 6., 5., back),
                (1., 2., 2., 3., BELLY),
                (2., 2., 1., 1., DARK),
                (4., 3., 3., 2., BEAK),
            ],
        );
    }
    pen.dots((sway, top), &[(0., 6., 2., 2., BELL)]);
}

/// Голова вперёд, лапки сзади.
fn draw_sliding(pen: &mut Pen, beast: &Beast, back: Rgba) {
    let top = FEET - 9.;
    pen.dots(
        (0., top),
        &[
            (-12., 5., 3., 2., BEAK),
            (-10., 1., 18., 8., DARK),
            (-9., 2., 16., 6., back),
            (-8., 6., 14., 2., BELLY),
            (-3., 2., 5., 2., DARK),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (9., top + 2.));
    } else {
        pen.dots(
            (0., top),
            &[
                (6., 0., 6., 7., DARK),
                (7., 1., 4., 5., back),
                (9., 2., 2., 2., BELLY),
                (10., 2., 1., 1., DARK),
                (12., 3., 3., 2., BEAK),
            ],
        );
    }
    pen.dots((0., top), &[(5., 6., 2., 2., BELL)]);
}
