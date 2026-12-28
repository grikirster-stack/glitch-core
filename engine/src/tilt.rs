//! Повёрнутый рисунок: котик на боку, на склоне горки и в сальто. Прямоугольник после поворота
//! становится парой треугольников.

use crate::{
    canvas::{Canvas, Draw, Rect},
    math::{cos, sin, sqrt, Vec2},
};

/// Поворот вокруг начала координат, по часовой стрелке, и сдвиг после него.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Tilt {
    sin: f64,
    cos: f64,
    shift: Vec2,
}

impl Tilt {
    pub const NONE: Self = Self::exact(0., 1.);
    /// Вверх ногами.
    pub const OVER: Self = Self::exact(0., -1.);

    const fn exact(sin: f64, cos: f64) -> Self {
        Self {
            sin,
            cos,
            shift: Vec2 { x: 0., y: 0. },
        }
    }

    pub fn by(angle: f64) -> Self {
        Self::exact(sin(angle), cos(angle))
    }

    /// На четверть оборота: 1 — по часовой стрелке, −1 — против. Косинус здесь ровно ноль, и
    /// прямоугольники остаются прямоугольниками.
    pub fn quarter(way: f64) -> Self {
        Self::exact(way, 0.)
    }

    /// Вдоль склона, который опускается на столько за точку хода вправо.
    pub fn along(slope: f64) -> Self {
        let long = sqrt(1. + slope * slope);
        Self::exact(slope / long, 1. / long)
    }

    /// На половину этого угла.
    pub fn half(self) -> Self {
        let cos = sqrt((1. + self.cos) * 0.5);
        Self::exact(self.sin / (2. * cos), cos)
    }

    /// Начало координат после поворота встаёт в эту точку.
    pub fn at(self, x: f64, y: f64) -> Self {
        Self {
            shift: Vec2::new(x, y),
            ..self
        }
    }

    /// Тот же поворот, но вокруг этой точки.
    pub fn around(self, point: Vec2) -> Self {
        Self {
            shift: point - self.turn(point),
            ..self
        }
    }

    pub fn lowered(self, by: f64) -> Self {
        Self {
            shift: self.shift.offset(0., by),
            ..self
        }
    }

    fn turn(self, point: Vec2) -> Vec2 {
        let (x, y) = (point.x(), point.y());
        Vec2::new(x * self.cos - y * self.sin, x * self.sin + y * self.cos)
    }

    fn place(self, x: f32, y: f32) -> Vec2 {
        self.turn(Vec2 { x, y }) + self.shift
    }

    /// Повернуть всё, что нарисовано начиная с этой команды.
    pub fn apply(self, canvas: &mut Canvas, first: usize) {
        self.apply_with(canvas, first, |_, _| {});
    }

    /// Один наклонённый прямоугольник даёт два треугольника. Слой меняется
    /// перед исходной командой, когда обе фигуры предыдущей уже на холсте.
    pub(crate) fn apply_with(
        self,
        canvas: &mut Canvas,
        first: usize,
        mut before: impl FnMut(&Canvas, usize),
    ) {
        for (i, draw) in (first..).zip(canvas.list.split_off(first)) {
            before(canvas, i);
            match draw {
                Draw::Rect(rect, color) if self.sin == 0. => {
                    let turned = if self.cos < 0. {
                        Rect::new(-rect.right(), -rect.bottom(), rect.w, rect.h)
                    } else {
                        rect
                    };
                    canvas.rect(turned.moved(self.shift), color);
                }
                Draw::Rect(Rect { x, y, w, h }, color) if self.cos == 0. => {
                    let (x, y) = if self.sin > 0. {
                        (-(y + h), x)
                    } else {
                        (y, -(x + w))
                    };
                    canvas.rect(Rect::new(x, y, h, w).moved(self.shift), color);
                }
                Draw::Rect(rect, color) => {
                    let (right, bottom) = (rect.right(), rect.bottom());
                    let corner = self.place(rect.x, rect.y);
                    let far = self.place(right, bottom);
                    canvas.triangle([corner, self.place(right, rect.y), far], color);
                    canvas.triangle([corner, far, self.place(rect.x, bottom)], color);
                }
                Draw::Triangle(corners, color) => {
                    canvas.triangle(corners.map(|Vec2 { x, y }| self.place(x, y)), color);
                }
                Draw::Cone(corners, color) => {
                    canvas.cone(corners.map(|Vec2 { x, y }| self.place(x, y)), color);
                }
                Draw::Line {
                    from,
                    to,
                    width,
                    color,
                } => {
                    let [from, to] = [from, to].map(|Vec2 { x, y }| self.place(x, y));
                    canvas.stroke(from, to, width.into(), color);
                }
                // Из других фигур котика не складывают.
                draw => canvas.list.push(draw),
            }
        }
    }
}
