//! Улитка (грибное зелье): рожки с глазками и домик-спиралька в тон окраса котика. Рисунок повёрнут
//! брюшком к тому, за что она держится, а вперёд — туда, куда ползёт.

use super::{head, Beast, Pen, Stance, BELL, DARK, FEET};
use crate::{
    catalog::Rgba,
    hero::{Side, SIZE},
    tilt::Tilt,
};

pub(super) const SKIN: Rgba = Rgba::opaque(0xDCD27E);
pub(super) const HORN: Rgba = Rgba::opaque(0xA89A50);
const SHELL: Rgba = Rgba::opaque(0xA8683A);

/// Смотрит ли рисунок влево до поворота, и сам поворот.
pub(super) fn turned(beast: &Beast) -> (bool, Tilt) {
    match beast.stance {
        Stance::Clings(Side::Wall(side), rises) => {
            let ahead = if rises { side } else { -side };
            (ahead < 0, Tilt::quarter((-side).into()))
        }
        Stance::Clings(Side::Ceiling, _) => (beast.facing >= 0, Tilt::OVER),
        _ => (beast.facing < 0, Tilt::NONE),
    }
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let foot = match beast.stance {
        Stance::Clings(Side::Wall(_), _) => SIZE.x * 0.5,
        _ => FEET,
    };
    let shell = SHELL.lerp(pen.look.fur(), 0.45);
    let dark_shell = shell.darkened(0.35);
    let skin = beast.tinted(SKIN);
    pen.dots(
        (0., foot),
        &[
            (-9., -4., 19., 4., DARK),
            (-8., -3., 17., 2., skin),
        ],
    );
    if let Some(form) = beast.head {
        head::draw(pen, beast, form, (9., foot - 8.));
    } else {
        pen.dots(
            (0., foot),
            &[
                (6., -8., 5., 5., DARK),
                (7., -7., 3., 4., skin),
                (7., -12., 1., 5., HORN),
                (9., -11., 1., 4., HORN),
                (7., -13., 1., 1., DARK),
                (9., -12., 1., 1., DARK),
            ],
        );
    }
    pen.dots(
        (0., foot),
        &[
            (-6., -14., 9., 11., DARK),
            (-7., -13., 11., 9., DARK),
            (-5., -13., 7., 9., shell),
            (-6., -12., 9., 7., shell),
            (-4., -11., 5., 5., dark_shell),
            (-3., -10., 3., 3., shell),
            (-2., -9., 1., 1., dark_shell),
            (5., -5., 2., 2., BELL),
        ],
    );
}
