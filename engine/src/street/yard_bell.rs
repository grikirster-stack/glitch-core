//! Колокольчик двора (YardBell). Начало координат — настил под столбиком.

use super::{bars, c, OUT, POST, POST_LIGHT};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    machines::{LEAF, PALE, STEM, STEM_D},
    math::{round, sin, Vec2},
};

const SWING_TIME: f64 = 1.4;
const SWING_ANGLE: f64 = 0.45;
const PIVOT: Vec2 = Vec2 { x: 5., y: -16. };

/// Качание после звона. Новый звон начинает его сначала.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Swing {
    swing_t: f64,
}

impl Swing {
    pub fn sway(&mut self) {
        self.swing_t = SWING_TIME;
    }

    /// Время идёт и при скрытом дворе.
    pub fn step(&mut self, dt: f64) {
        if self.swing_t > 0. {
            self.swing_t = (self.swing_t - dt).max(0.);
        }
    }

    pub fn remaining(&self) -> f64 {
        self.swing_t
    }

    pub fn angle(&self) -> f64 {
        if self.swing_t == 0. {
            return 0.;
        }
        let k = self.swing_t / SWING_TIME;
        sin((SWING_TIME - self.swing_t) * 14.) * SWING_ANGLE * k
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        let post = [
            (-2., -17., 4., 17., OUT),
            (-1., -16., 2., 16., POST),
            (-1., -16., 1., 16., POST_LIGHT),
            (-2., -19., 10., 3., OUT),
            (-1., -18., 8., 1., POST_LIGHT),
        ];
        bars(canvas, &post);
        let angle = self.angle();
        canvas.aside(PIVOT, |canvas| {
            if angle == 0. {
                hanging(|r, color| canvas.rect(r, color));
                return;
            }
            // Одна матрица на весь рисунок. Соседние полоски делят границы.
            let Vec2 { x: cos, y: sin } = Vec2::from_angle(angle);
            let point = |x: f32, y: f32| Vec2 {
                x: x * cos - y * sin,
                y: x * sin + y * cos,
            };
            hanging(|r, color| {
                let corners = [
                    point(r.x, r.y),
                    point(r.right(), r.y),
                    point(r.right(), r.bottom()),
                    point(r.x, r.bottom()),
                ];
                canvas.fan(&corners, color);
            });
        });
    }
}

/// Неподвижный колокольчик для рисунков улицы без сцены.
pub fn bell(canvas: &mut Canvas) {
    Swing::default().draw(canvas);
}

/// Подарок снизу под колокольчиком — росток света (`YardBell._draw_gift`): ореол дышит, почка чуть парит,
/// вверх летят искорки.
pub fn gift(canvas: &mut Canvas, time: f64) {
    let breath = 0.5 + 0.5 * sin(time * 2.2);
    canvas.aside(Vec2 { x: 6., y: 0. }, |canvas| {
        for radius in [26. + 3. * breath, 12.] {
            let r = radius as f32;
            let halo = Rect::new(-r, -7. - r, r * 2., r * 2.);
            canvas.glow(halo, PALE.alpha(0.7 + 0.2 * breath));
        }
        let top = (-7 - round(breath)) as f32;
        let sprout = [
            (-1., -5., 2., 5., STEM),
            (0., -5., 1., 5., STEM_D),
            (-4., -3., 3., 2., LEAF),
            (1., -3., 3., 2., LEAF.darkened(0.12)),
            (-2., top, 4., 3., PALE),
            (-1., top - 1., 2., 1., PALE),
            (-1., top, 1., 1., Rgba::WHITE),
        ];
        bars(canvas, &sprout);
        for spark in (0..4).map(f64::from) {
            let age = (time * 0.4 + spark * 0.25) % 1.;
            let drift = round(sin(time * 1.1 + spark * 2.4) * 5.);
            let rise = -9 - round(age * 20.);
            let ink = Rgba::rgb(1., 0.95, 0.75).alpha(1. - age);
            canvas.rect(Rect::new(drift as f32, rise as f32, 1., 1.), ink);
        }
    });
}

/// Всё, что висит на перекладине, относительно точки подвеса.
fn hanging(mut bar: impl FnMut(Rect, Rgba)) {
    const DOME: [(f32, f32); 5] = [(-1., 3.), (-2., 5.), (-3., 7.), (-3., 7.), (-4., 9.)];
    let (brass, shine, hem) = (c(0xE8B84A), c(0xFFE08A), c(0xB0822E));
    bar(Rect::new(0., 0., 1., 2.), OUT);
    for (i, (x, w)) in DOME.into_iter().enumerate() {
        bar(Rect::new(x - 1., 2. + i as f32, w + 2., 1.), OUT);
    }
    bar(Rect::new(-5., 7., 11., 1.), OUT);
    for (i, (x, w)) in DOME.into_iter().enumerate() {
        let color = if i + 1 == DOME.len() { hem } else { brass };
        bar(Rect::new(x, 2. + i as f32, w, 1.), color);
    }
    bar(Rect::new(-1., 3., 1., 2.), shine);
    bar(Rect::new(-2., 5., 1., 1.), shine);
    bar(Rect::new(0., 8., 1., 2.), OUT);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Draw;

    #[test]
    fn only_the_bell_moves_and_ringing_again_resets_it() {
        let at = Vec2::new(51., 77.);
        let mut still = Canvas::default();
        still.move_to(at);
        bell(&mut still);
        let mut swing = Swing::default();
        swing.sway();
        swing.step(0.1);
        let mut frame = Canvas::default();
        frame.move_to(at);
        swing.draw(&mut frame);
        assert_eq!(&frame.list[..5], &still.list[..5]);
        let Draw::Triangle(rope, _) = &frame.list[5] else {
            panic!("шнурок не качнулся");
        };
        assert_eq!(rope[0], at + PIVOT);
        assert!(rope[1].y > rope[0].y);

        swing.sway();
        assert_eq!(swing.remaining(), SWING_TIME);
        assert_eq!(swing.angle(), 0.);
        swing.step(2.);
        frame.list.clear();
        swing.draw(&mut frame);
        assert_eq!(frame, still);
    }
}
