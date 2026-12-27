//! «Плюх» птички (`_draw` из scripts/entities/bird_splash.gd, ADR-025): капля в полёте, клякса с
//! крапинками и брызги вокруг неё.

use crate::{
    canvas::{Canvas, Rect},
    catalog::{balance::BIRD_SPLASH_GROUND_TIME, Rgba},
    math::{sin, Vec2},
    tilt::Tilt,
};
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const CREAM: Rgba = c(0xFFF4CF);
const EDGE: Rgba = c(0x807362);
const SHADE: Rgba = c(0xD1BF9D);
const SPECKS: [Rgba; 4] = [c(0x92735B), c(0xAC8B6A), c(0xDED797), c(0xBEA68A)];
/// Край кляксы, по кругу вокруг её середины.
const SHAPE: [(f64, f64); 19] = [
    (-7., 0.),
    (-6., -2.),
    (-4., -2.),
    (-3., -4.),
    (-1., -3.),
    (0., -5.),
    (2., -4.),
    (3., -2.),
    (6., -3.),
    (5., -1.),
    (8., 0.),
    (6., 2.),
    (4., 2.),
    (3., 4.),
    (1., 3.),
    (-1., 4.),
    (-3., 2.),
    (-6., 3.),
    (-5., 1.),
];
/// Столько секунд летят брызги.
pub(crate) const BURST: f64 = 0.30;
/// Столько секунд под конец клякса на земле бледнеет.
const FADE: f64 = 3.;

/// Клякса, как её видно.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Blot {
    pub at: Vec2,
    /// Наклон поверхности под ней, радианы.
    pub angle: f64,
    pub size: f64,
    /// Которая по счёту в этом мире: у каждой свои крапинки.
    pub number: u32,
    pub age: f64,
    /// На земле она площе, чем на котике, а через минуту высыхает.
    pub on_ground: bool,
    /// Куда упала капля: отсюда летят брызги.
    pub hit: Vec2,
}

/// Капля летит вниз, за ней тянется хвостик.
pub fn draw_blob(canvas: &mut Canvas, at: Vec2) {
    let Vec2 { x, y } = at.rounded();
    canvas.rect(Rect::new(x - 1., y - 6., 2., 4.), CREAM.alpha(0.35));
    canvas.rect(Rect::new(x - 2., y - 2., 4., 5.), EDGE);
    canvas.rect(Rect::new(x - 1., y - 2., 2., 4.), CREAM);
    canvas.rect(Rect::new(x, y, 1., 1.), SPECKS[0]);
}

impl Blot {
    pub fn draw(&self, canvas: &mut Canvas) {
        let at = self.at.rounded();
        let alpha = if self.on_ground {
            ((BIRD_SPLASH_GROUND_TIME - self.age) / FADE).clamp(0., 1.)
        } else {
            1.
        };
        // Только что шлёпнулась — ещё сплющена.
        let squeeze = 0.7 + 0.3 * (self.age / 0.09).clamp(0., 1.);
        let ratio = if self.on_ground { 0.56 } else { 0.9 };
        let under = Vec2::new(self.size, self.size * ratio * squeeze);
        self.lay(canvas, at, |canvas| {
            star(canvas, under, EDGE.alpha(alpha * 0.92))
        });
        let over = Vec2::new(0.82, 0.79 * ratio * squeeze) * self.size;
        self.lay(canvas, at.offset(0., -0.5), |canvas| {
            star(canvas, over, CREAM.alpha(alpha));
            let mut dab = |x: f32, y: f32, w: f32, h: f32, ink: Rgba| {
                let Vec2 { x: wide, y: tall } = over;
                canvas.rect(Rect::new(x * wide, y * tall, w * wide, h * tall), ink);
            };
            dab(-3., 1., 6., 1.2, SHADE.alpha(alpha * 0.7));
            dab(-2., -2., 3., 1., Rgba::WHITE.alpha(alpha));
            for i in 0..5 {
                let x = (i * 7 + self.number * 3) % 11;
                let y = (i * 3 + self.number) % 5;
                let ink = SPECKS[(i + self.number) as usize % SPECKS.len()];
                dab(x as f32 - 5., y as f32 - 2., 1., 1., ink.alpha(alpha));
            }
        });
        for i in 0..3 {
            let side = if i % 2 == 0 { -1. } else { 1. };
            let i = f64::from(i);
            let spot = Vec2::new(side * (7.2 + i * 1.4), -2. + i * 2.);
            let Vec2 { x, y } = (at + spot.rotated(self.angle) * self.size).rounded();
            canvas.rect(Rect::new(x, y, 2., 1.), CREAM.alpha(alpha * 0.95));
        }
        self.splatter(canvas);
    }

    /// Нарисовать вокруг середины и повернуть вместе с поверхностью.
    fn lay(&self, canvas: &mut Canvas, at: Vec2, draw: impl FnOnce(&mut Canvas)) {
        let first = canvas.list.len();
        draw(canvas);
        let tilt = Tilt::by(f64::from(self.angle as f32));
        tilt.at(at.x(), at.y()).apply(canvas, first);
    }

    fn splatter(&self, canvas: &mut Canvas) {
        if self.age >= BURST {
            return;
        }
        let time = self.age / BURST;
        for i in 0..6 {
            let high = 5. + f64::from(i % 3) * 3.;
            let away = (f64::from(i) - 2.5) * (4. + 6. * time);
            let spray = Vec2::new(away, -sin(time * PI) * high);
            let Vec2 { x, y } = (self.hit + spray.rotated(self.angle)).rounded();
            let ink = if i % 3 == 0 { SPECKS[2] } else { CREAM };
            let ink = ink.alpha((1. - time) * 0.9);
            canvas.rect(Rect::new(x, y, 1.5, 1.5), ink);
        }
    }
}

/// Клякса треугольниками от середины, растянутая во столько раз.
fn star(canvas: &mut Canvas, scale: Vec2, ink: Rgba) {
    let corner = |i: usize| {
        let (x, y) = SHAPE[i % SHAPE.len()];
        Vec2::new(x * scale.x(), y * scale.y())
    };
    for i in 0..SHAPE.len() {
        canvas.triangle([Vec2::default(), corner(i), corner(i + 1)], ink);
    }
}
