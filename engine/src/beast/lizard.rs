//! Ящерица-песчанка (песчаное зелье): низкая, во всю длину. А в смеси вместо неё — тело тирекса: две
//! толстые лапы, хвост бревном и крошечные ручки. В песке оба чуть прозрачные.

use super::{head, Beast, Pen, Stance, DARK, FEET, SUNK};
use crate::catalog::Rgba;

const SKIN: Rgba = Rgba::opaque(0xE2B866);
const SHADE: Rgba = Rgba::opaque(0xB98A3E);
const BELLY: Rgba = Rgba::opaque(0xF6E3B0);
/// Бубенчик, который бывает и прозрачным.
const BELL: Rgba = Rgba::rgb(0.95, 0.76, 0.19);

pub(super) const TREX_SKIN: Rgba = Rgba::opaque(0x6FBF4A);
pub(super) const TREX_SHADE: Rgba = Rgba::opaque(0x4A9134);
const TREX_BELLY: Rgba = Rgba::opaque(0xE4EFA8);
pub(super) const TREX_DARK: Rgba = Rgba::opaque(0x1E2A1C);

fn seen(beast: &Beast) -> f64 {
    if beast.stance == Stance::Sinks {
        SUNK
    } else {
        1.
    }
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let seen = seen(beast);
    let (step, wag) = (beast.step(), beast.sway(4., 1.));
    let [skin, shade, belly, dark, spot, white, bell] = [
        beast.tinted(SKIN),
        SHADE,
        BELLY,
        DARK,
        pen.look.fur(),
        Rgba::WHITE,
        BELL,
    ]
    .map(|color| color.alpha(seen));
    let top = FEET - 9.;
    pen.dots(
        (0., top),
        &[
            // Длинный хвост, кончик качается.
            (-15., 3., 9., 4., dark),
            (-14., 4., 8., 2., skin),
            (-14., 5., 8., 1., shade),
            (-19., 4. + wag, 5., 3., dark),
            (-18., 5. + wag, 3., 1., shade),
            // Лапки: ближние с пальцами, дальние — в тени.
            (-5. - step, 6., 3., 3., dark),
            (-4. - step, 7., 1., 1., skin),
            (4. + step, 6., 3., 3., dark),
            (5. + step, 7., 1., 1., skin),
            (-3. + step, 6., 2., 3., dark),
            (6. - step, 6., 2., 3., dark),
            (-7., 1., 15., 7., dark),
            (-6., 2., 13., 4., skin),
            (-6., 6., 13., 1., belly),
            (-6., 2., 13., 1., shade),
            (-4., 3., 1., 1., spot),
            (-1., 4., 1., 1., spot),
            (2., 3., 1., 1., spot),
            (5., 4., 1., 1., spot),
            // Голова клинышком, большой глаз, улыбка.
            (7., 0., 7., 7., dark),
            (13., 2., 3., 4., dark),
            (8., 1., 5., 5., skin),
            (13., 3., 2., 2., skin),
            (10., 1., 2., 2., white),
            (11., 1., 1., 2., dark),
            (11., 4., 4., 1., dark),
            (8., 5., 5., 1., belly),
            (7., 6., 2., 2., bell),
        ],
    );
    if beast.stance == Stance::Sinks {
        pen.grains(f64::from(top) + 3., (13., 7.), beast.breath);
    }
}

pub(super) fn draw_trex(pen: &mut Pen, beast: &Beast) {
    let seen = seen(beast);
    let (step, wag) = (beast.step(), beast.sway(3., 1.));
    let [skin, shade, belly, dark, spike, bell] = [
        TREX_SKIN,
        TREX_SHADE,
        TREX_BELLY,
        TREX_DARK,
        pen.look.fur(),
        BELL,
    ]
    .map(|color| color.alpha(seen));
    let skin = beast.tinted(skin);
    // Топает: на каждом шаге тело подпрыгивает.
    let top = FEET - 20. - step;
    pen.dots(
        (0., top),
        &[
            // Хвост бревном, к кончику тоньше.
            (-12., 8., 8., 7., dark),
            (-11., 9., 7., 5., skin),
            (-17., 7. + wag, 6., 5., dark),
            (-16., 8. + wag, 6., 3., shade),
            (-19., 6. + wag * 2., 3., 3., dark),
        ],
    );
    pen.dots(
        (0., FEET),
        &[
            (-5. - step, -7., 5., 7., dark),
            (1. + step, -7., 6., 7., dark),
            (-4. - step, -7., 3., 6., shade),
            (2. + step, -7., 3., 6., skin),
            (5. + step, -2., 1., 1., belly),
        ],
    );
    pen.dots(
        (0., top),
        &[
            (-7., 5., 13., 11., dark),
            (-3., 1., 8., 6., dark),
            (-6., 6., 11., 9., skin),
            (-2., 2., 6., 5., skin),
            (2., 6., 3., 8., belly),
            // Гребень на спине — в окрасе котика.
            (-10., 7., 2., 2., spike),
            (-7., 4., 2., 2., spike),
            (-4., 2., 2., 2., spike),
            // Крошечные ручки.
            (5., 8., 4., 2., dark),
            (5., 8., 3., 1., skin),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (3., top - 1.));
    }
    pen.dots((0., top), &[(2., 4., 2., 2., bell)]);
    if beast.stance == Stance::Sinks {
        pen.grains(f64::from(top) + 9., (14., 10.), beast.breath);
    }
}
