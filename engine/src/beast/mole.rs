//! Крот (горное зелье): стоит на задних лапах, бархатная шубка — в тон окраса котика, нос и большие
//! лапы-лопатки розовые.

use super::{head, Beast, Pen, BELL, FEET};
use crate::catalog::Rgba;

const FUR: Rgba = Rgba::opaque(0x3A3036);
const PAWS: Rgba = Rgba::opaque(0xF4A3B4);
pub(super) const DARK: Rgba = Rgba::opaque(0x1E181C);

/// Шубка крота у котика такого окраса.
pub(super) fn fur(coat: Rgba) -> Rgba {
    FUR.lerp(coat, 0.18)
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let fur = fur(pen.look.fur());
    let (light, fur) = (fur.lightened(0.18), beast.tinted(fur));
    let step = beast.step();
    let top = FEET - 19.;
    pen.dots(
        (0., FEET),
        &[
            (-4. - step, -2., 3., 2., PAWS),
            (1. + step, -2., 3., 2., PAWS),
        ],
    );
    pen.dots(
        (0., top),
        &[
            (-5., 4., 10., 14., DARK),
            (-4., 5., 8., 12., fur),
            (-1., 8., 4., 8., light),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (0., top + 2.));
    } else {
        pen.dots(
            (0., top),
            &[
                (-4., 0., 8., 6., DARK),
                (-3., 1., 6., 4., fur),
                // Нос-хоботок и глазок-бусинка.
                (4., 2., 3., 2., DARK),
                (4., 2., 3., 1., PAWS),
                (7., 2., 1., 2., PAWS),
                (2., 2., 1., 1., DARK),
            ],
        );
    }
    pen.dots(
        (0., top),
        &[
            // Лапы-лопатки с коготками.
            (3., 8., 5., 3., DARK),
            (4., 8., 4., 2., PAWS),
            (7., 8., 1., 1., Rgba::WHITE),
            (0., 5., 2., 2., BELL),
        ],
    );
}
