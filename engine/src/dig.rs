//! Лапа копает: контур клетки и полоса раскопанного, луч от лапки, трещины и кирка-коготь
//! (`_draw_mining_fx`, `_mine_beam_marks` и `pick_marks` из scripts/entities/player.gd). Рисунок зависит
//! только от раскопанной доли и двух точек, поэтому и товарищ по сети увидит тот же.

use crate::{
    art::pal,
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{sin, Vec2},
};
use core::f64::consts::PI;

/// Удар света приходится на каждую такую долю, вместе со звуком и крошкой.
const BEAT: f64 = 0.35;
/// Столько раскопают, пока видна его вспышка.
const STRIKE: f64 = 0.04;
/// С этой доли трещин две, а луч толще всего.
const DEEP: f64 = 0.7;
/// Насколько кирка поднята посередине между ударами, радианы.
const SWING: f64 = 1.0;
const TILE: f64 = 16.;

const LIGHT: Rgba = Rgba::rgb(1.0, 0.93, 0.62);
const FLASH: Rgba = Rgba::rgb(1.0, 0.98, 0.82);
const FRAME: Rgba = Rgba::rgb(1.0, 0.85, 0.35);
const BAR: Rgba = Rgba::rgb(1.0, 0.78, 0.28);
const SHADE: Rgba = Rgba::rgb(0., 0., 0.);

/// Что копают и чем. Обе точки — от середины тела.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Dig {
    /// Откуда растёт луч.
    pub paw: Vec2,
    /// Середина клетки.
    pub cell: Vec2,
    /// Раскопанная доля.
    pub done: f64,
    /// Цвет когтя, если кирка есть.
    pub pick: Option<Rgba>,
}

impl Dig {
    pub fn draw(&self, canvas: &mut Canvas) {
        let done = self.done.clamp(0., 1.);
        let cell = Rect::new(self.cell.x - 8., self.cell.y - 8., 16., 16.);
        canvas.frame(cell, 1.5, FRAME.alpha(0.9));
        let wide = TILE * 0.9;
        let left = f64::from(cell.x) + (TILE - wide) * 0.5;
        let bar = |wide: f64| Rect::new(left as f32, cell.bottom() - 3., wide as f32, 2.5);
        canvas.rect(bar(wide), SHADE.alpha(0.65));
        canvas.rect(bar(wide * done), BAR);
        self.draw_beam(canvas, done);
        if let Some(color) = self.pick {
            self.draw_pick(canvas, done, color);
        }
    }

    /// Квадраты от лапки до середины клетки, трещины и вспышка удара.
    fn draw_beam(&self, canvas: &mut Canvas, done: f64) {
        let strikes = done % BEAT < STRIKE;
        let way = self.cell - self.paw;
        let far = way.length();
        let way = if far > 0.001 {
            way / far
        } else {
            Vec2::new(1., 0.)
        };
        let thick = if done >= DEEP {
            4.
        } else if done >= BEAT {
            3.
        } else {
            2.
        };
        let count = if done >= 0.5 { 3 } else { 2 };
        let mut square = |at: Vec2, side: f64, color| {
            let corner = at - Vec2::new(side, side) * 0.5;
            let side = side as f32;
            canvas.rect(Rect::new(corner.x, corner.y, side, side), color);
        };
        for i in 1..=count {
            let share = f64::from(i) / f64::from(count);
            // Последний квадрат стоит в середине клетки, а остальные на ударе прыгают к ней.
            let (side, kick) = match i {
                _ if i == count => (thick + 1., 0.),
                _ if strikes => (thick, 2.),
                _ => (thick, 0.),
            };
            let at = self.paw + way * (far * share + kick);
            square(at, side, LIGHT.alpha(0.55 + 0.4 * share));
        }
        let mut dots = |x: f32, y: f32, w: f32, h: f32, color| {
            let dots = Rect::new(x, y, w, h).moved(self.cell);
            canvas.rect(dots, color);
        };
        if done >= BEAT {
            dots(-5., -4., 6., 2., LIGHT.alpha(0.9));
        }
        if done >= DEEP {
            dots(1., -1., 2., 5., LIGHT.alpha(0.9));
        }
        if strikes {
            dots(-2., -2., 4., 4., FLASH.alpha(0.95));
        }
    }

    /// Кирка в лапке поверх луча. На ударе коготь смотрит в клетку и всегда загнут вниз.
    fn draw_pick(&self, canvas: &mut Canvas, done: f64, color: Rgba) {
        let (light, dark) = (color.lightened(0.35), color.darkened(0.3));
        // Вдоль рукояти от лапки и поперёк неё, ширина и высота.
        let parts = [
            ([-2., -0.5, 9., 1.], pal::WOOD),
            ([-2., 0.5, 9., 1.], pal::WOOD_D),
            ([6., -3., 2., 7.], color),
            ([7., -3., 1., 6.], light),
            ([5., -4., 2., 1.], light),
            ([5., 4., 2., 1.], color),
            ([4., 5., 2., 1.], dark),
        ];
        let way = self.cell - self.paw;
        let side = if way.x < 0. { -1. } else { 1. };
        let phase = done % BEAT / BEAT;
        let turn = way.angle() - side * sin(phase * PI) * SWING;
        for ([x, y, w, h], color) in parts {
            // Слева от котика ось «поперёк» смотрит вверх.
            let y = if side > 0. { y } else { -y - h };
            let corners = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
                .map(|(x, y)| Vec2 { x, y }.rotated(turn) + self.paw);
            canvas.fan(&corners, color);
        }
    }
}
