//! Чужая голова на теле смеси (`_draw_mix_head`). Черты крупнее, чем у целых зверей: с одного
//! взгляда ясно, чья она.

use super::{
    ball, lizard, mole, penguin, salamander, snail, squirrel, Beast, Dots, Pen, DARK, PINK,
};
use crate::{
    cat::PINK as NOSE,
    catalog::{Form, Rgba},
    math::{round, sin, Vec2},
};
use lizard::{TREX_DARK, TREX_SHADE, TREX_SKIN};

const MOUTH: Rgba = Rgba::opaque(0xB8323C);
/// От рыка голова дрожит, радиан в секунду.
const SHAKES: f64 = 45.;

/// Рисует голову вокруг точки `(x, y)`.
pub(super) fn draw(pen: &mut Pen, beast: &Beast, form: Form, (x, y): (f32, f32)) {
    let roars = beast.roar > 0.;
    let x = x + if roars && !beast.calm {
        round(sin(beast.roar * SHAKES)) as f32
    } else {
        0.
    };
    let coat = pen.look.fur();
    let mut own = |parts: &[Dots]| pen.dots((x, y), parts);
    match form {
        Form::Lizard => {
            draw_trex(pen, (x, y), roars);
            return;
        }
        // Огромные круглые уши и острая мордочка.
        Form::Mouse => own(&[
            (-7., -8., 6., 6., DARK),
            (-6., -7., 4., 4., PINK),
            (1., -8., 5., 6., DARK),
            (2., -7., 3., 4., PINK),
            (-4., -4., 8., 8., DARK),
            (4., -1., 4., 4., DARK),
            (-3., -3., 6., 6., coat),
            (3., 0., 4., 2., coat.lightened(0.2)),
            (7., 0., 1., 2., PINK),
            (1., -2., 2., 2., DARK),
        ]),
        Form::Salamander => {
            use salamander::{BELLY, FLAME, SHADE, SKIN};
            let flick = beast.sway(6., 1.);
            own(&[
                (-3., -7., 2., 3., BELLY),
                (-1., -9. + flick, 2., 5., FLAME),
                (1., -7., 2., 3., BELLY),
                (-5., -4., 10., 8., DARK),
                (5., -1., 2., 4., DARK),
                (-4., -3., 8., 6., SKIN),
                (4., 0., 2., 2., SKIN),
                (-4., -3., 2., 2., SHADE),
                (1., -2., 2., 2., Rgba::WHITE),
                (2., -2., 1., 2., DARK),
                (2., 1., 3., 1., DARK),
            ]);
        }
        // Белая щека и большой оранжевый клюв.
        Form::Penguin => {
            use penguin::{back, BEAK, BELLY, DARK};
            own(&[
                (-5., -4., 9., 8., DARK),
                (-4., -5., 7., 1., DARK),
                (-4., -4., 7., 7., back(coat)),
                (0., -2., 3., 5., BELLY),
                (1., -2., 1., 2., DARK),
                (4., -1., 5., 2., BEAK),
                (4., 1., 3., 1., Rgba::opaque(0xE07F1C)),
            ]);
        }
        // Длинный розовый нос-хоботок.
        Form::Mole => {
            use mole::{fur, DARK};
            let fur = fur(coat);
            own(&[
                (-5., -4., 9., 8., DARK),
                (-4., -3., 7., 6., fur),
                (-3., -3., 4., 1., fur.lightened(0.18)),
                (4., -1., 4., 3., DARK),
                (3., -1., 4., 2., PINK),
                (7., -2., 2., 3., Rgba::opaque(0xF27A98)),
                (1., -1., 1., 1., Rgba::WHITE),
            ]);
        }
        // Рожки с глазками.
        Form::Snail => {
            for horn in [-3., 2.] {
                own(&[
                    (horn, -8., 1., 5., snail::HORN),
                    (horn - 1., -10., 3., 3., DARK),
                    (horn, -10., 2., 2., Rgba::WHITE),
                    (horn + 1., -10., 1., 2., DARK),
                ]);
            }
            own(&[
                (-5., -4., 10., 8., DARK),
                (-4., -3., 8., 6., snail::SKIN),
                (1., 1., 3., 1., DARK),
                (-1., 0., 1., 1., PINK),
            ]);
        }
        // Круглая, как мяч, мордочка котика.
        Form::Ball => {
            for ear in [-5., 2.] {
                own(&[
                    (ear, -8., 3., 4., DARK),
                    (ear + 1., -7., 1., 2., NOSE),
                ]);
            }
            let middle = Vec2 {
                x: if pen.left { -x } else { x },
                y: y - 1.,
            };
            ball::rows(pen, middle, (7., 6.), DARK);
            ball::rows(pen, middle, (6., 5.), coat);
            pen.dots(
                (x, y),
                &[
                    (-1., -3., 2., 2., DARK),
                    (3., -3., 2., 2., DARK),
                    (1., 0., 2., 1., NOSE),
                    (0., 1., 4., 1., DARK),
                ],
            );
        }
        // Высокие ушки с кисточками и зубки.
        Form::Squirrel => {
            let fur = squirrel::fur(coat);
            for ear in [-4., 1.] {
                own(&[
                    (ear, -7., 4., 4., DARK),
                    (ear + 1., -8., 1., 1., DARK),
                    (ear + 1., -6., 2., 3., fur),
                ]);
            }
            own(&[
                (-5., -4., 10., 8., DARK),
                (-4., -3., 8., 6., fur),
                (2., -1., 4., 3., fur.lightened(0.22)),
                (5., -1., 1., 1., DARK),
                (1., -2., 1., 2., DARK),
                (3., 2., 2., 2., Rgba::WHITE),
            ]);
        }
        Form::Bird => {}
    }
    if roars {
        // Рычит тело, а рот чужой: маленький, но старается.
        pen.dots(
            (x, y),
            &[
                (0., 1., 6., 5., DARK),
                (1., 2., 4., 3., MOUTH),
                (1., 4., 3., 1., PINK),
            ],
        );
    }
}

/// Пасть с зубами — больше самого зверька. От рыка она нараспашку.
fn draw_trex(pen: &mut Pen, at: (f32, f32), roars: bool) {
    let teeth = |y: f32| [3., 5., 7., 9.].map(|x| (x, y, 1., 2., Rgba::WHITE));
    if !roars {
        pen.dots(
            at,
            &[
                (-6., -8., 10., 11., TREX_DARK),
                (3., -6., 8., 6., TREX_DARK),
                (1., 0., 9., 4., TREX_DARK),
                (-5., -7., 8., 9., TREX_SKIN),
                (3., -5., 7., 4., TREX_SKIN),
                (1., 1., 8., 2., TREX_SHADE),
                (-5., -7., 3., 2., TREX_SHADE),
                (9., -5., 1., 1., TREX_DARK),
            ],
        );
        pen.dots(at, &teeth(-1.));
        pen.dots(
            at,
            &[
                (0., -6., 3., 3., Rgba::WHITE),
                (1., -6., 2., 2., TREX_DARK),
                (-1., -8., 4., 1., TREX_DARK),
            ],
        );
        return;
    }
    pen.dots(
        at,
        &[
            (-6., -9., 10., 13., TREX_DARK),
            (3., -9., 8., 6., TREX_DARK),
            (0., 3., 10., 4., TREX_DARK),
            (2., -3., 5., 6., MOUTH),
            (3., 1., 5., 2., PINK),
            (-5., -8., 8., 11., TREX_SKIN),
            (3., -8., 7., 4., TREX_SKIN),
            (0., 4., 9., 2., TREX_SHADE),
            (-5., -8., 3., 2., TREX_SHADE),
            (9., -8., 1., 1., TREX_DARK),
        ],
    );
    let (upper, lower) = (teeth(-4.), teeth(2.));
    for (up, down) in upper.into_iter().zip(lower) {
        pen.dots(at, &[up, down]);
    }
    pen.dots(
        at,
        &[
            (0., -7., 3., 3., Rgba::WHITE),
            (1., -7., 2., 2., TREX_DARK),
            (-1., -9., 4., 1., TREX_DARK),
        ],
    );
}
