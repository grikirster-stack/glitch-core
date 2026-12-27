//! Мячик (городское зелье): круглый котик в своём окрасе — ушки, глазки, пятнышки и носик. Отскочил —
//! сплющился, летит быстро — вытянут, а катится по земле — мордочка обегает круг.

use super::{head, Beast, Pen, Stance, BELL, DARK, FEET};
use crate::{
    canvas::Rect,
    cat::PINK as NOSE,
    catalog::{balance::BALL_CAT_BOUNCE_MAX, Rgba},
    hero::{
        ball::{RADIUS, SQUASH},
        Hero,
    },
    math::{ceil, round, sqrt, Vec2},
};

const BELL_SHADE: Rgba = Rgba::opaque(0xB8861A);

/// Как он сейчас сплющен, вытянут и повёрнут.
pub(super) fn rolls(hero: &Hero) -> Stance {
    let bounce = hero.bounce();
    let rise = hero.velocity.y().abs() / BALL_CAT_BOUNCE_MAX;
    Stance::Rolls {
        squash: (bounce.squash / SQUASH).clamp(0., 1.),
        stretch: if hero.on_ground { 0. } else { rise.min(1.) },
        turn: bounce.roll,
    }
}

/// Овал мячика: низ его стоит на ступнях.
pub(super) struct Oval {
    pub middle: Vec2,
    /// Полуоси.
    pub wide: f64,
    tall: f64,
    turn: f64,
}

impl Oval {
    pub fn of(stance: Stance) -> Self {
        let Stance::Rolls {
            squash,
            stretch,
            turn,
        } = stance
        else {
            return Self::of(Stance::Rolls {
                squash: 0.,
                stretch: 0.,
                turn: 0.,
            });
        };
        let wide = RADIUS * (1. + 0.3 * squash - 0.12 * stretch);
        let tall = RADIUS * (1. - 0.3 * squash + 0.15 * stretch);
        Self {
            middle: Vec2::new(0., round(f64::from(FEET) - tall - 1.).into()),
            wide,
            tall,
            turn,
        }
    }

    /// Точка мордочки `(x, y)`, лицом вправо и без сплющивания, на своём месте в рисунке.
    fn point(&self, left: bool, (x, y): (f64, f64)) -> Vec2 {
        let turned = Vec2::new(x, y).rotated(self.turn);
        let side = if left { -1. } else { 1. };
        let across = turned.x() * self.wide / RADIUS * side;
        self.middle + Vec2::new(across, turned.y() * self.tall / RADIUS)
    }
}

/// Квадратик стороной `side` с серединой в этой точке. Стоит на целых точках.
fn square(pen: &mut Pen, at: Vec2, side: f32, color: Rgba) {
    let half = f64::from(side) * 0.5;
    let corner = (at - Vec2::new(half, half)).rounded();
    let square = Rect::new(corner.x, corner.y, side, side);
    pen.canvas.rect(square, color);
}

/// Овал строками точек.
pub(super) fn rows(pen: &mut Pen, middle: Vec2, half: (f64, f64), color: Rgba) {
    let (left, top) = (round(middle.x()) as f32, round(middle.y()) as f32);
    let rows = ceil(half.1);
    for row in -rows..rows {
        let y = f64::from(row) + 0.5;
        let share = 1. - y * y / (half.1 * half.1);
        let wide = if share > 0. {
            round(half.0 * sqrt(share)) as f32
        } else {
            0.
        };
        if wide > 0. {
            let row = Rect::new(left - wide, top + row as f32, wide * 2., 1.);
            pen.canvas.rect(row, color);
        }
    }
}

pub(super) fn draw(pen: &mut Pen, beast: &Beast) {
    let [coat, spot, iris] = pen.look.colors();
    let oval = Oval::of(beast.stance);
    let (wide, tall) = (oval.wide, oval.tall);
    let left = pen.left;
    let place = |x: f64, y: f64| oval.point(left, (x, y));
    if beast.head.is_none() {
        // Ушки торчат над кругом.
        for x in [-4., 3.5] {
            let ear = place(x, -8.5);
            square(pen, ear, 4., DARK);
            square(pen, ear.offset(0., 0.5), 2., NOSE);
        }
    }
    rows(pen, oval.middle, (wide + 1., tall + 1.), DARK);
    rows(pen, oval.middle, (wide, tall), beast.tinted(coat));
    square(pen, place(-4., -3.), 3., spot);
    square(pen, place(-1., 4.), 2., spot);
    if let Some(form) = beast.head {
        // Чужая голова торчит над мячиком и не катится вместе с ним.
        let over = (oval.middle.y() - tall - 2.) as f32;
        head::draw(pen, beast, form, (2., over));
    } else {
        for x in [0.5, 4.5] {
            let eye = place(x, -2.);
            square(pen, eye, 2., DARK);
            square(pen, eye.offset(0., -0.5), 1., iris);
        }
        square(pen, place(6., 0.5), 1., NOSE);
    }
    let bell = place(2.5, 4.5);
    square(pen, bell, 2., BELL);
    square(pen, bell.offset(0., 1.), 1., BELL_SHADE);
}
