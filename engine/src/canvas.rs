//! Холст: рисунок как список вызовов `CanvasItem` из Godot. Пиксели по списку считает
//! клиент, а сам список сверяется с игрой без экрана.

use crate::{
    catalog::Rgba,
    glow,
    math::{sin, sqrt, Vec2},
    pixels::Image,
    state::State,
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::FRAC_PI_2;

/// Rect2 из Godot.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Rect {
    pub const fn new(x: f32, y: f32, w: f32, h: f32) -> Self {
        Self { x, y, w, h }
    }

    pub fn right(self) -> f32 {
        self.x + self.w
    }

    pub fn bottom(self) -> f32 {
        self.y + self.h
    }

    pub fn contains(self, x: f32, y: f32) -> bool {
        (self.x..self.right()).contains(&x) && (self.y..self.bottom()).contains(&y)
    }

    pub fn moved(self, by: Vec2) -> Self {
        Self {
            x: self.x + by.x,
            y: self.y + by.y,
            ..self
        }
    }

    /// Есть ли общая площадь. Касание краями не в счёт.
    pub fn intersects(self, other: Self) -> bool {
        self.x < other.right()
            && other.x < self.right()
            && self.y < other.bottom()
            && other.y < self.bottom()
    }

    /// Лежит ли другой прямоугольник внутри целиком.
    pub fn encloses(self, other: Self) -> bool {
        other.x >= self.x
            && other.y >= self.y
            && other.right() <= self.right()
            && other.bottom() <= self.bottom()
    }

    /// Шире на `by` с каждой стороны.
    pub fn grow(self, by: f32) -> Self {
        Self::new(self.x - by, self.y - by, self.w + by * 2., self.h + by * 2.)
    }
}

/// Команда рисования. Новые добавляем, когда их просит перенесённый рисунок.
#[derive(Clone, Debug, PartialEq)]
pub enum Draw {
    /// `draw_rect(rect, color)`.
    Rect(Rect, Rgba),
    /// `draw_texture_rect_region(image, to, from, tint)`, точки без сглаживания.
    Picture {
        image: Rc<Image>,
        to: Rect,
        from: Rect,
        tint: Rgba,
    },
    /// `draw_line(from, to, color, width)`.
    Line {
        from: Vec2,
        to: Vec2,
        width: f32,
        color: Rgba,
    },
    /// `draw_circle(center, radius, color)`.
    Circle {
        center: Vec2,
        radius: f32,
        color: Rgba,
    },
    /// `draw_colored_polygon` из трёх точек.
    Triangle([Vec2; 3], Rgba),
    /// Конус света, `draw_polygon`: у первого угла цвет полный, к двум другим он гаснет. Части
    /// цвета бывают больше единицы, чтобы ночь его не затемнила.
    Cone([Vec2; 3], Rgba),
    /// Многоугольник, край которого сам себя не пересекает.
    Blob(Vec<Vec2>, Rgba),
    /// Кусок картинки `from`, повёрнутый на место: углы по часовой стрелке от левого верхнего.
    Turned {
        image: Rc<Image>,
        corners: [Vec2; 4],
        from: Rect,
        tint: Rgba,
    },
    /// Ореол света: тёплая картинка [`fade`](crate::glow::fade), растянутая на рамку
    /// и умноженная на цвет.
    Glow(Rect, Rgba),
}

impl Draw {
    /// Квадрат, за который фигура не выходит.
    pub fn bounds(&self) -> Rect {
        let around = |points: &[Vec2], margin: f32| {
            let side = |axis: fn(&Vec2) -> f32| {
                let low = points.iter().map(axis).fold(f32::INFINITY, f32::min);
                let high = points.iter().map(axis).fold(f32::NEG_INFINITY, f32::max);
                (low, high - low)
            };
            let ((x, w), (y, h)) = (side(|p| p.x), side(|p| p.y));
            Rect::new(x, y, w, h).grow(margin)
        };
        match self {
            Self::Rect(rect, _) | Self::Glow(rect, _) => *rect,
            Self::Picture { to, .. } => *to,
            Self::Line {
                from, to, width, ..
            } => around(&[*from, *to], *width),
            Self::Circle { center, radius, .. } => around(&[*center], *radius),
            Self::Triangle(corners, _) | Self::Cone(corners, _) => around(corners, 0.),
            Self::Blob(points, _) => around(points, 0.),
            Self::Turned { corners, .. } => around(corners, 0.),
        }
    }

    /// Между какими `x` фигура может пройти в ряду с серединой `y`. Бывает шире настоящего, у́же — никогда: косую
    /// линию или луч так не нужно искать по всему квадрату [`bounds`](Self::bounds).
    pub fn reach(&self, y: f32) -> (f32, f32) {
        match self {
            Self::Line {
                from, to, width, ..
            } => {
                let (dx, dy) = (to.x - from.x, to.y - from.y);
                let half = width * 0.5 / sqrt((dx * dx + dy * dy).into()) as f32;
                let aside = |end: &Vec2, side: f32| Vec2 {
                    x: end.x - dy * side,
                    y: end.y + dx * side,
                };
                let corners = [
                    aside(from, half),
                    aside(to, half),
                    aside(to, -half),
                    aside(from, -half),
                ];
                strip(&corners, y)
            }
            Self::Triangle(corners, _) | Self::Cone(corners, _) => strip(corners, y),
            Self::Turned { corners, .. } => strip(corners, y),
            // Хорда этого ряда, с запасом в точку.
            Self::Circle { center, radius, .. } => {
                let up = y - center.y;
                let half = sqrt((radius * radius - up * up).max(0.).into()) as f32 + 1.;
                (center.x - half, center.x + half)
            }
            _ => {
                let area = self.bounds();
                (area.x, area.right())
            }
        }
    }

    /// Перенести фигуру: каждая её точка уходит туда, куда скажет `place`, а толщина растёт в `scale` раз.
    pub fn carry(&mut self, place: impl Fn(Vec2) -> Vec2, scale: f32) {
        match self {
            Self::Rect(rect, _) | Self::Glow(rect, _) | Self::Picture { to: rect, .. } => {
                let corner = |x, y| place(Vec2 { x, y });
                let (from, to) = (corner(rect.x, rect.y), corner(rect.right(), rect.bottom()));
                // В зеркале правый край становится левым.
                let (x, y) = (from.x.min(to.x), from.y.min(to.y));
                *rect = Rect::new(x, y, (to.x - from.x).abs(), (to.y - from.y).abs());
            }
            Self::Line {
                from, to, width, ..
            } => {
                (*from, *to) = (place(*from), place(*to));
                *width *= scale;
            }
            Self::Circle { center, radius, .. } => {
                *center = place(*center);
                *radius *= scale;
            }
            Self::Triangle(corners, _) | Self::Cone(corners, _) => {
                *corners = corners.map(place);
            }
            Self::Turned { corners, .. } => *corners = corners.map(place),
            Self::Blob(points, _) => points.iter_mut().for_each(|point| *point = place(*point)),
        }
    }

    /// Цвет фигуры, а у картинки — оттенок.
    fn color(&mut self) -> &mut Rgba {
        match self {
            Self::Rect(_, color)
            | Self::Glow(_, color)
            | Self::Picture { tint: color, .. }
            | Self::Line { color, .. }
            | Self::Circle { color, .. }
            | Self::Triangle(_, color)
            | Self::Cone(_, color)
            | Self::Turned { tint: color, .. }
            | Self::Blob(_, color) => color,
        }
    }

    /// Какой кусок картинки ложится точка в точку, без растяжения: его левый верхний угол и размер.
    pub fn piece(&self) -> Option<[i32; 4]> {
        let Self::Picture {
            image, to, from, ..
        } = self
        else {
            return None;
        };
        let piece = [from.x, from.y, from.w, from.h].map(|side| side as i32);
        let [x, y, w, h] = piece;
        let same = Rect::new(x as f32, y as f32, w as f32, h as f32);
        let is_even = *from == same && (to.w, to.h) == (same.w, same.h);
        let is_inside = x >= 0 && y >= 0 && x + w <= image.width && y + h <= image.height;
        (is_even && is_inside).then_some(piece)
    }

    /// Цвет, который команда кладёт в точку с серединой `(x, y)`. `None` — мимо фигуры.
    /// Точка на границе достаётся верхнему левому краю, как у видеокарты.
    pub fn ink(&self, x: f32, y: f32) -> Option<Rgba> {
        match self {
            Self::Rect(rect, color) => rect.contains(x, y).then_some(*color),
            Self::Glow(rect, color) => rect.contains(x, y).then(|| {
                let texel = |gap: f32, side: f32| (gap * (glow::SIDE as f32 / side)) as usize;
                let (column, row) = (texel(x - rect.x, rect.w), texel(y - rect.y, rect.h));
                Rgba {
                    a: color.a * f32::from(glow::fade(column, row)) / 255.,
                    ..glow::warm(*color)
                }
            }),
            Self::Picture {
                image,
                to,
                from,
                tint,
            } => to.contains(x, y).then(|| {
                let u = from.x + (x - to.x) * (from.w / to.w);
                let v = from.y + (y - to.y) * (from.h / to.h);
                tinted(image, (u, v), *tint)
            }),
            Self::Turned {
                image,
                corners: [corner, right, _, below],
                from,
                tint,
            } => {
                // Доля стороны, на которой лежит точка.
                let along = |side: &Vec2| {
                    let (dx, dy) = (side.x - corner.x, side.y - corner.y);
                    ((x - corner.x) * dx + (y - corner.y) * dy) / (dx * dx + dy * dy)
                };
                let (u, v) = (along(right), along(below));
                let inside = (0. ..1.).contains(&u) && (0. ..1.).contains(&v);
                let texel = (from.x + u * from.w, from.y + v * from.h);
                inside.then(|| tinted(image, texel, *tint))
            }
            Self::Blob(points, color) => {
                let next = points.iter().cycle().skip(1);
                let is_right = |(a, b): (&Vec2, &Vec2)| {
                    (a.y > y) != (b.y > y) && x < a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
                };
                let cuts = points.iter().zip(next).filter(|&edge| is_right(edge));
                (cuts.count() % 2 == 1).then_some(*color)
            }
            Self::Line {
                from,
                to,
                width,
                color,
            } => {
                let (dx, dy) = (to.x - from.x, to.y - from.y);
                let (px, py) = (x - from.x, y - from.y);
                let long = sqrt((dx * dx + dy * dy).into()) as f32;
                // Вдоль и поперёк линии, в точках. Верх и лево — внутри.
                let forward = if dx == 0. { dy } else { dx }.signum();
                let along = (px * dx + py * dy) / long * forward;
                let start = if forward > 0. { 0. } else { -long };
                let outward = if dy == 0. { dx } else { -dy }.signum();
                let across = (px * dy - py * dx) / long * outward;
                let inside = along >= start && along < start + long;
                (inside && across > -width * 0.5 && across <= width * 0.5).then_some(*color)
            }
            Self::Circle {
                center,
                radius,
                color,
            } => {
                let (dx, dy) = (x - center.x, y - center.y);
                (dx * dx + dy * dy <= radius * radius).then_some(*color)
            }
            Self::Triangle(corners, color) => covers(corners, x, y).then_some(*color),
            Self::Cone(corners, color) => covers(corners, x, y).then(|| {
                let [tip, a, b] = corners;
                let share = turn(a, b, x, y) / turn(a, b, tip.x, tip.y);
                Rgba {
                    a: color.a * share,
                    ..*color
                }
            }),
        }
    }
}

/// Между какими `x` выпуклый многоугольник проходит в ряду `y`. Запас в точку — на округление.
fn strip(corners: &[Vec2], y: f32) -> (f32, f32) {
    const SPARE: f32 = 1.;
    let (high, low) = (y - SPARE, y + SPARE);
    let mut reach = (f32::INFINITY, f32::NEG_INFINITY);
    let next = corners.iter().cycle().skip(1);
    for (a, b) in corners.iter().zip(next) {
        if a.y.max(b.y) < high || a.y.min(b.y) > low {
            continue;
        }
        // Какая часть стороны лежит рядом с этим рядом. Почти ровная — вся.
        let tall = b.y - a.y;
        let share = |y: f32| ((y - a.y) / tall).clamp(0., 1.);
        let ends = if tall.abs() < SPARE {
            [0., 1.]
        } else {
            [share(high), share(low)]
        };
        for share in ends {
            let x = a.x + (b.x - a.x) * share;
            reach = (reach.0.min(x), reach.1.max(x));
        }
    }
    if reach.0 > reach.1 {
        return (0., 0.);
    }
    (reach.0 - SPARE, reach.1 + SPARE)
}

/// С какой стороны от прямой через две точки лежит третья и как далеко.
fn turn(a: &Vec2, b: &Vec2, x: f32, y: f32) -> f32 {
    (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
}

/// Внутри ли треугольника точка.
fn covers([a, b, c]: &[Vec2; 3], x: f32, y: f32) -> bool {
    // Обходим по часовой стрелке: внутри всегда справа.
    let (b, c) = if turn(a, b, c.x, c.y) < 0. {
        (c, b)
    } else {
        (b, c)
    };
    [(a, b), (b, c), (c, a)].into_iter().all(|(a, b)| {
        let first = b.y < a.y || b.y == a.y && b.x > a.x;
        let side = turn(a, b, x, y);
        side > 0. || side == 0. && first
    })
}

fn tinted(image: &Image, (u, v): (f32, f32), tint: Rgba) -> Rgba {
    let texel = image.get(u as i32, v as i32);
    Rgba {
        r: texel.r * tint.r,
        g: texel.g * tint.g,
        b: texel.b * tint.b,
        a: texel.a * tint.a,
    }
}

/// Команды по порядку, последняя лежит сверху.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Canvas {
    pub list: Vec<Draw>,
    /// Начало координат следующих команд, как место узла в сцене Godot.
    origin: Vec2,
}

impl Canvas {
    pub fn clear(&mut self) {
        self.list.clear();
        self.origin = Vec2::default();
    }

    /// Дальше рисуем вокруг этой точки.
    pub fn move_to(&mut self, origin: Vec2) {
        self.origin = origin;
    }

    /// Нарисовать что-то вокруг точки `by` и вернуться к прежнему началу координат.
    pub fn aside(&mut self, by: Vec2, draw: impl FnOnce(&mut Self)) {
        let origin = self.origin;
        self.origin = self.point(by);
        draw(self);
        self.origin = origin;
    }

    /// Нарисовать что-то вокруг начала координат в `scale` раз крупнее.
    pub fn enlarged(&mut self, scale: f32, draw: impl FnOnce(&mut Self)) {
        let (origin, first) = (self.origin, self.list.len());
        draw(self);
        let place = |point: Vec2| Vec2 {
            x: origin.x + (point.x - origin.x) * scale,
            y: origin.y + (point.y - origin.y) * scale,
        };
        for draw in &mut self.list[first..] {
            draw.carry(place, scale);
        }
    }

    /// Нарисовать что-то вокруг начала координат зеркально: что было справа, окажется слева. Картинки останутся как есть,
    /// на другое место встанет только их рамка.
    pub fn mirrored(&mut self, draw: impl FnOnce(&mut Self)) {
        let (origin, first) = (self.origin, self.list.len());
        draw(self);
        let place = |point: Vec2| Vec2 {
            x: 2.0 * origin.x - point.x,
            ..point
        };
        for draw in &mut self.list[first..] {
            draw.carry(place, 1.0);
        }
    }

    /// Нарисовать что-то бледнее: единица — как есть, ноль — не видно совсем (`modulate.a`).
    pub fn faded(&mut self, share: f64, draw: impl FnOnce(&mut Self)) {
        let first = self.list.len();
        draw(self);
        if share >= 1.0 {
            return;
        }
        for draw in &mut self.list[first..] {
            draw.color().a *= share as f32;
        }
    }

    fn point(&self, point: Vec2) -> Vec2 {
        Vec2 {
            x: self.origin.x + point.x,
            y: self.origin.y + point.y,
        }
    }

    fn place(&self, rect: Rect) -> Rect {
        rect.moved(self.origin)
    }

    pub fn rect(&mut self, rect: Rect, color: Rgba) {
        self.list.push(Draw::Rect(self.place(rect), color));
    }

    /// Гладкая линия. По сетке точек её чертит [`Grid::line`](crate::pixels::Grid::line).
    pub fn stroke(&mut self, from: Vec2, to: Vec2, width: f64, color: Rgba) {
        self.list.push(Draw::Line {
            from: self.point(from),
            to: self.point(to),
            width: width as f32,
            color,
        });
    }

    /// Дуга, как `draw_arc` из `count` точек.
    pub fn arc(
        &mut self,
        middle: Vec2,
        radius: f64,
        (from, to): (f64, f64),
        count: usize,
        width: f64,
        color: Rgba,
    ) {
        let point = |i: usize| {
            let angle = i as f64 / (count - 1) as f64 * (to - from) + from;
            middle + Vec2::new(sin(angle + FRAC_PI_2), sin(angle)) * radius
        };
        for i in 1..count {
            self.stroke(point(i - 1), point(i), width, color);
        }
    }

    /// Гладкий круг.
    pub fn disk(&mut self, center: Vec2, radius: f64, color: Rgba) {
        self.list.push(Draw::Circle {
            center: self.point(center),
            radius: radius as f32,
            color,
        });
    }

    pub fn triangle(&mut self, corners: [Vec2; 3], color: Rgba) {
        let corners = corners.map(|corner| self.point(corner));
        self.list.push(Draw::Triangle(corners, color));
    }

    /// Свет от первого угла к двум другим.
    pub fn cone(&mut self, corners: [Vec2; 3], color: Rgba) {
        let corners = corners.map(|corner| self.point(corner));
        self.list.push(Draw::Cone(corners, color));
    }

    /// Рамка `draw_rect(rect, color, false, width)`: линия идёт по самому краю, углы не темнее.
    pub fn frame(&mut self, rect: Rect, width: f32, color: Rgba) {
        let (outer, inner) = (rect.grow(width * 0.5), rect.grow(-width * 0.5));
        let across = |y| Rect::new(outer.x, y, outer.w, width);
        let down = |x| Rect::new(x, inner.y, width, inner.h);
        let sides = [
            across(outer.y),
            across(inner.bottom()),
            down(outer.x),
            down(inner.right()),
        ];
        for side in sides {
            self.rect(side, color);
        }
    }

    /// Выпуклый многоугольник: треугольники веером от первого угла.
    pub fn fan(&mut self, corners: &[Vec2], color: Rgba) {
        for edge in corners[1..].windows(2) {
            self.triangle([corners[0], edge[0], edge[1]], color);
        }
    }

    /// Многоугольник любой формы, лишь бы край не пересекал сам себя.
    pub fn blob(&mut self, mut points: Vec<Vec2>, color: Rgba) {
        for point in &mut points {
            *point = self.point(*point);
        }
        self.list.push(Draw::Blob(points, color));
    }

    /// Кусок картинки `from`, повёрнутый на место: углы по часовой стрелке от левого верхнего.
    pub fn turned(&mut self, image: &Rc<Image>, corners: [Vec2; 4], from: Rect, tint: Rgba) {
        self.list.push(Draw::Turned {
            image: image.clone(),
            corners: corners.map(|corner| self.point(corner)),
            from,
            tint,
        });
    }

    /// Ореол света в рамке.
    pub fn glow(&mut self, rect: Rect, color: Rgba) {
        self.list.push(Draw::Glow(self.place(rect), color));
    }

    /// Картинка целиком, `at` — её левый верхний угол.
    pub fn picture(&mut self, image: &Rc<Image>, at: Vec2, tint: Rgba) {
        let from = Rect::new(0., 0., image.width as f32, image.height as f32);
        let to = Rect {
            x: at.x,
            y: at.y,
            ..from
        };
        self.region(image, to, from, tint);
    }

    /// Кусок картинки `from` на место `to`.
    pub fn region(&mut self, image: &Rc<Image>, to: Rect, from: Rect, tint: Rgba) {
        self.list.push(Draw::Picture {
            image: image.clone(),
            to: self.place(to),
            from,
            tint,
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// В зеркале фигуры меняются сторонами, а два зеркала возвращают всё на место.
    #[test]
    fn a_mirror_swaps_the_sides() {
        let draw = |canvas: &mut Canvas| {
            canvas.rect(Rect::new(2., -4., 6., 3.), Rgba::WHITE);
            canvas.stroke(Vec2::new(1., 1.), Vec2::new(9., 5.), 2., Rgba::WHITE);
            canvas.disk(Vec2::new(-3., 0.), 2., Rgba::WHITE);
        };
        let at = Vec2::new(100., 50.);
        let (mut plain, mut once, mut twice) = Default::default();
        let canvases: [&mut Canvas; 3] = [&mut plain, &mut once, &mut twice];
        for canvas in canvases {
            canvas.move_to(at);
        }
        draw(&mut plain);
        once.mirrored(draw);
        twice.mirrored(|canvas| canvas.mirrored(draw));
        assert_eq!(plain.list, twice.list);
        assert_eq!(once.list[0].bounds(), Rect::new(92., 46., 6., 3.));
        assert_eq!(once.list[2].bounds(), Rect::new(101., 48., 4., 4.));
    }

    /// Фигуры как попало: и крошечные, и во весь кадр, и вырожденные в точку. В ряду они сплошные: кто рисует, тот ищет только
    /// края, а между ними красит, не глядя.
    #[test]
    fn a_row_never_misses_a_dot_of_the_figure() {
        let mut state = 7u32;
        let mut random = |limit: u32| {
            state = state.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (state >> 16) % limit
        };
        let mut lit = 0;
        for i in 0..600 {
            let side = [3, 20, 90][i % 3];
            let mut point = || Vec2 {
                x: 5000. + random(side * 8) as f32 / 8.,
                y: 700. + random(side * 8) as f32 / 8.,
            };
            let color = Rgba::WHITE;
            let [a, b, c] = [point(), point(), point()];
            let width = (i % 7) as f32 * 0.75;
            let figure = match i % 5 {
                0 | 1 => Draw::Line {
                    from: a,
                    to: b,
                    width,
                    color,
                },
                2 => Draw::Triangle([a, b, c], color),
                3 => Draw::Circle {
                    center: a,
                    radius: (a.x - b.x).abs() * 0.5,
                    color,
                },
                _ => Draw::Cone([a, b, c], color),
            };
            let area = figure.bounds();
            for v in area.y as i32 - 1..=area.bottom() as i32 + 1 {
                let y = v as f32 + 0.5;
                let (from, to) = figure.reach(y);
                let mut dots = Vec::new();
                for u in area.x as i32 - 1..=area.right() as i32 + 1 {
                    let x = u as f32 + 0.5;
                    if figure.ink(x, y).is_some() {
                        assert!(from <= x && x < to, "{figure:?} в ({x}, {y}): {from}..{to}");
                        dots.push(u);
                        lit += 1;
                    }
                }
                let is_solid = dots.windows(2).all(|pair| pair[0] + 1 == pair[1]);
                assert!(is_solid, "{figure:?}: в ряду {y} дыра");
            }
        }
        assert!(lit > 50_000, "проверено точек: {lit}");
    }
}
