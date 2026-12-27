//! Белка (лесное зелье): рыжая шубка в тон окраса котика, кисточки на ушах и пушистый хвост. Сидит
//! столбиком, на стволе ели — головой вверх, а в прыжке вытягивается.

use super::{head, Beast, Dots, Pen, Stance, BELL, DARK, FEET};
use crate::catalog::Rgba;

const FUR: Rgba = Rgba::opaque(0xC8682E);
const BELLY: Rgba = Rgba::opaque(0xF2D8B0);

/// Шубка белки у котика такого окраса.
pub(super) fn fur(coat: Rgba) -> Rgba {
    FUR.lerp(coat, 0.3)
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let fur = beast.tinted(fur(pen.look.fur()));
    let (dark, light) = (fur.darkened(0.3), fur.lightened(0.22));
    let mut own = |top: f32, parts: &[Dots]| pen.dots((0., top), parts);
    let (top, at) = match beast.stance {
        Stance::Climbs => {
            // Ствол — посередине, белка чуть позади него, лапками к коре; хвост свисает.
            own(
                FEET,
                &[
                    (-10., -13., 6., 12., DARK),
                    (-12., -5., 3., 4., DARK),
                    (-9., -12., 4., 10., dark),
                    (-11., -4., 2., 2., dark),
                    (-9., -12., 2., 6., light),
                    (-6., -19., 7., 14., DARK),
                    (-5., -18., 5., 12., fur),
                    (-2., -17., 2., 9., BELLY),
                    (-6., -9., 4., 4., DARK),
                    (-5., -8., 3., 2., dark),
                    (-1., -7., 3., 2., dark),
                    (0., -16., 2., 2., dark),
                ],
            );
            (FEET, (-3., FEET - 22.))
        }
        Stance::Leaps => {
            // Вытянулась от хвоста к носу, лапки врозь.
            let top = FEET - 12.;
            own(
                top,
                &[
                    (-13., -5., 8., 7., DARK),
                    (-12., -4., 6., 5., dark),
                    (-12., -4., 3., 2., light),
                    (-6., 0., 12., 6., DARK),
                    (-5., 1., 10., 4., fur),
                    (-3., 4., 7., 1., BELLY),
                ],
            );
            (top, (7., top - 1.))
        }
        _ => {
            let step = beast.step();
            // Стоит — изредка вздрагивает хвостом.
            let flicks = beast.walk.is_none() && beast.breath % 3. < 0.25;
            let flick = if flicks { 1. } else { 0. };
            let top = FEET - 21. - step;
            own(
                top,
                &[
                    // Хвост у спины узкий, кверху шире, верх загнут вперёд над головой.
                    (-8., 14. - flick, 4., 6., DARK),
                    (-11., 4. - flick, 7., 11., DARK),
                    (-9., 1. - flick, 6., 4., DARK),
                    (-7., 14. - flick, 2., 5., dark),
                    (-10., 5. - flick, 5., 9., dark),
                    (-10., 5. - flick, 2., 6., light),
                    (-8., 2. - flick, 4., 3., fur),
                    (-8., 2. - flick, 2., 1., light),
                    (-5., 9., 9., 12., DARK),
                    (-4., 10., 7., 10., fur),
                    (0., 12., 3., 7., BELLY),
                    // Бедро и длинная ступня.
                    (-5., 15., 6., 5., DARK),
                    (-4., 16., 4., 3., dark),
                ],
            );
            own(FEET, &[(-3. + step, -1., 6., 1., dark)]);
            (top, (3., top + 6.))
        }
    };
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, at);
    } else {
        draw_head(pen, beast.stance, top, (fur, light));
    }
    let rest: &[Dots] = match beast.stance {
        Stance::Climbs => &[(-1., -19., 2., 2., BELL)],
        Stance::Leaps => &[
            (9., 5., 3., 1., dark),
            (-7., 5., 3., 2., dark),
            (3., 3., 2., 2., BELL),
        ],
        _ => &[(3., 12., 2., 2., dark), (1., 10., 2., 2., BELL)],
    };
    pen.dots((0., top), rest);
}

/// Мордочка, глазок, нос и ушки с кисточками.
fn draw_head(pen: &mut Pen, stance: Stance, top: f32, (fur, light): (Rgba, Rgba)) {
    let head: &[Dots] = match stance {
        Stance::Climbs => &[
            (-6., -25., 7., 7., DARK),
            (-5., -24., 5., 5., fur),
            (-1., -26., 2., 2., DARK),
            (-1., -25., 1., 1., light),
            (1., -26., 1., 1., DARK),
            (-2., -22., 1., 1., DARK),
            (-6., -27., 1., 3., DARK),
            (-4., -28., 1., 4., DARK),
            (-5., -26., 1., 1., fur),
        ],
        Stance::Leaps => &[
            (4., -3., 7., 7., DARK),
            (5., -2., 5., 5., fur),
            (10., 0., 1., 1., DARK),
            (7., -1., 1., 1., DARK),
            (5., -5., 1., 2., DARK),
            (8., -5., 1., 2., DARK),
        ],
        _ => &[
            (-1., 3., 8., 7., DARK),
            (0., 4., 6., 5., fur),
            (5., 6., 2., 2., light),
            (7., 6., 1., 1., DARK),
            (3., 5., 1., 1., DARK),
            (2., 8., 3., 1., BELLY),
            (0., 0., 2., 3., DARK),
            (0., -1., 1., 1., DARK),
            (1., 1., 1., 2., fur),
            (3., 0., 2., 3., DARK),
            (4., -1., 1., 1., DARK),
            (3., 1., 1., 2., fur),
        ],
    };
    pen.dots((0., top), head);
}
