//! Картинки из точек и пиксельный холст (scripts/core/pixel_canvas.gd). Одна точка
//! картинки — одна точка мира, без сглаживания, как у тайлов. На нём в игре запечены
//! пальмы и домики, а мелочь, что меняется каждый кадр, рисуется сразу на холсте.

use crate::{
    canvas::{Canvas, Draw, Rect},
    catalog::Rgba,
    math::{ceil, floor, round, sin, sqrt, Vec2},
};
use alloc::{vec, vec::Vec};
use core::f64::consts::FRAC_PI_2;

/// Картинка RGBA, точки по строкам (`Image.FORMAT_RGBA8`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Image {
    pub width: i32,
    pub height: i32,
    pub pixels: Vec<[u8; 4]>,
}

impl Image {
    pub fn new(width: i32, height: i32) -> Self {
        Self {
            width,
            height,
            pixels: vec![[0; 4]; (width * height) as usize],
        }
    }

    fn index(&self, x: i32, y: i32) -> Option<usize> {
        let inside = (0..self.width).contains(&x) && (0..self.height).contains(&y);
        inside.then(|| (y * self.width + x) as usize)
    }

    /// Точка за краем картинки пропускается.
    pub fn set(&mut self, x: i32, y: i32, color: Rgba) {
        if let Some(i) = self.index(x, y) {
            self.pixels[i] = color.bytes();
        }
    }

    /// Та же картинка, повёрнутая на четверть по часовой стрелке.
    pub fn turned(&self) -> Self {
        let mut turned = Self::new(self.height, self.width);
        for y in 0..self.height {
            for x in 0..self.width {
                let to = x * self.height + self.height - 1 - y;
                turned.pixels[to as usize] = self.pixels[(y * self.width + x) as usize];
            }
        }
        turned
    }

    /// Та же картинка, какой её видно в зеркале.
    pub fn mirrored(&self) -> Self {
        let rows = self.pixels.chunks(self.width as usize);
        Self {
            pixels: rows.flat_map(|row| row.iter().rev().copied()).collect(),
            ..*self
        }
    }

    pub fn get(&self, x: i32, y: i32) -> Rgba {
        self.index(x, y)
            .map_or(Rgba::rgb(0., 0., 0.).alpha(0.), |i| {
                Rgba::from_bytes(self.pixels[i])
            })
    }
}

impl Image {
    /// Рисует команды, как видеокарта на прозрачном листе. Начало координат — в точке `origin`.
    pub fn play(&mut self, list: &[Draw], origin: i32) {
        let middle = |place: i32| (place - origin) as f32 + 0.5;
        for draw in list {
            for y in 0..self.height {
                for x in 0..self.width {
                    let Some(ink) = draw.ink(middle(x), middle(y)) else {
                        continue;
                    };
                    // Ровно половину видеокарта округляет вниз, смешивает уже округлённое.
                    let near = |part: f64| (part + 0.4999) as u32;
                    let [r, g, b, a] =
                        [ink.r, ink.g, ink.b, ink.a].map(|part| near(f64::from(part) * 255.));
                    let under = &mut self.pixels[(y * self.width + x) as usize];
                    for (under, part) in under.iter_mut().zip([r, g, b, 255]) {
                        let sum = part * a + u32::from(*under) * (255 - a);
                        *under = near(f64::from(sum) / 255.) as u8;
                    }
                }
            }
        }
    }
}

/// Обводка пиксельных рисунков: на тон темнее заливки, не чёрная.
pub fn edge(color: Rgba) -> Rgba {
    color.darkened(0.42)
}

/// Фигуры на сетке точек мира.
pub trait Grid {
    /// Закрашивает точки от угла до угла, оба включены.
    fn block(&mut self, from: (i32, i32), to: (i32, i32), color: Rgba);

    fn span(&mut self, y: i32, from: i32, to: i32, color: Rgba) {
        if from <= to && color.a > 0. {
            self.block((from, y), (to, y), color);
        }
    }

    /// Любой прямоугольник занимает хотя бы одну точку.
    fn rect(&mut self, rect: Rect, color: Rgba) {
        let side = |from: f32, to: f32| {
            let start = round(from.into());
            (start, start.max(round(to.into()) - 1))
        };
        let (left, right) = side(rect.x, rect.right());
        let (top, bottom) = side(rect.y, rect.bottom());
        self.block((left, top), (right, bottom), color);
    }

    /// Тот же прямоугольник из чисел GDScript.
    fn bar(&mut self, x: f64, y: f64, w: f64, h: f64, color: Rgba) {
        let [x, y, w, h] = [x, y, w, h].map(|side| side as f32);
        Grid::rect(self, Rect::new(x, y, w, h), color);
    }

    /// Прямоугольники целыми точками вокруг одного места: сдвиг, ширина, высота и цвет.
    fn bars(&mut self, (x, y): (i32, i32), bars: &[(i32, i32, i32, i32, Rgba)]) {
        for &(dx, dy, w, h, color) in bars {
            let (left, top) = (x + dx, y + dy);
            self.block((left, top), (left + w - 1, top + h - 1), color);
        }
    }

    /// Точка закрашена, если внутри её середина.
    fn polygon(&mut self, points: &[Vec2], color: Rgba) {
        let rows = points.iter().map(|p| p.y());
        let low = rows.clone().fold(f64::INFINITY, f64::min);
        let high = rows.fold(f64::NEG_INFINITY, f64::max);
        for y in floor(low)..ceil(high) {
            let middle = f64::from(y) + 0.5;
            let next = points.iter().cycle().skip(1);
            let mut cuts: Vec<f64> = points
                .iter()
                .zip(next)
                .filter(|(a, b)| (a.y() <= middle) != (b.y() <= middle))
                .map(|(a, b)| a.x() + (middle - a.y()) / (b.y() - a.y()) * (b.x() - a.x()))
                .collect();
            cuts.sort_by(f64::total_cmp);
            for &[from, to] in cuts.as_chunks().0 {
                self.span(y, ceil(from - 0.5), floor(to - 0.5), color);
            }
        }
    }

    /// Линия Брезенхема квадратной кистью.
    fn line(&mut self, from: Vec2, to: Vec2, color: Rgba, width: i32) {
        let half = width / 2;
        let cell = |p: Vec2| (floor(p.x()), floor(p.y()));
        let mut brush = |a: (i32, i32), b: (i32, i32)| {
            let corner = |x: i32, y: i32| (x - half, y - half);
            let (left, top) = corner(a.0.min(b.0), a.1.min(b.1));
            let (right, bottom) = corner(a.0.max(b.0), a.1.max(b.1));
            self.block((left, top), (right + width - 1, bottom + width - 1), color);
        };
        let ((mut x, mut y), end) = (cell(from), cell(to));
        if x == end.0 || y == end.1 {
            brush((x, y), end);
            return;
        }
        let (dx, dy) = ((end.0 - x).abs(), -(end.1 - y).abs());
        let (step_x, step_y) = ((end.0 - x).signum(), (end.1 - y).signum());
        let mut error = dx + dy;
        loop {
            brush((x, y), (x, y));
            if (x, y) == end {
                return;
            }
            let twice = 2 * error;
            if twice >= dy {
                error += dy;
                x += step_x;
            }
            if twice <= dx {
                error += dx;
                y += step_y;
            }
        }
    }

    /// Ломаная в одну точку толщиной.
    fn polyline(&mut self, points: &[Vec2], color: Rgba) {
        for pair in points.windows(2) {
            self.line(pair[0], pair[1], color, 1);
        }
    }

    /// Дуга от угла до угла из `count` отрезков.
    fn arc(
        &mut self,
        center: Vec2,
        radius: f64,
        (from, to): (f64, f64),
        count: i32,
        color: Rgba,
        width: i32,
    ) {
        let point = |i: i32| {
            let turn = from + (to - from) * (f64::from(i) / f64::from(count));
            center + Vec2::new(sin(turn + FRAC_PI_2), sin(turn)) * radius
        };
        for i in 0..count {
            self.line(point(i), point(i + 1), color, width);
        }
    }

    fn circle(&mut self, center: Vec2, radius: f64, color: Rgba) {
        for y in floor(center.y() - radius)..ceil(center.y() + radius) {
            let dy = f64::from(y) + 0.5 - center.y();
            let square = radius * radius - dy * dy;
            if square >= 0. {
                let half = sqrt(square);
                let (from, to) = (center.x() - half, center.x() + half);
                self.span(y, ceil(from - 0.5), floor(to - 0.5), color);
            }
        }
    }
}

impl Grid for Canvas {
    fn block(&mut self, from: (i32, i32), to: (i32, i32), color: Rgba) {
        if from.0 <= to.0 && from.1 <= to.1 {
            let (w, h) = (to.0 - from.0 + 1, to.1 - from.1 + 1);
            let [x, y, w, h] = [from.0, from.1, w, h].map(|n| n as f32);
            Canvas::rect(self, Rect::new(x, y, w, h), color);
        }
    }
}

/// Картинка, на которой рисуют в местных координатах.
pub struct Sheet {
    pub image: Image,
    /// Место левой верхней точки картинки.
    pub corner: (i32, i32),
    /// Фактура заливки. Без неё цвет сплошной.
    pub fabric: Option<Image>,
}

impl Sheet {
    pub fn new(area: Rect) -> Self {
        let corner = (floor(area.x.into()), floor(area.y.into()));
        let size = |end: f32, start: i32| (ceil(end.into()) - start).max(1);
        Self {
            image: Image::new(size(area.right(), corner.0), size(area.bottom(), corner.1)),
            corner,
            fabric: None,
        }
    }
}

impl Grid for Sheet {
    fn block(&mut self, from: (i32, i32), to: (i32, i32), color: Rgba) {
        let (left, top) = self.corner;
        for y in from.1.max(top)..=to.1.min(top + self.image.height - 1) {
            for x in from.0.max(left)..=to.0.min(left + self.image.width - 1) {
                let ink = self.fabric.as_ref().map_or(color, |fabric| {
                    let (u, v) = (x.rem_euclid(fabric.width), y.rem_euclid(fabric.height));
                    Rgba {
                        a: color.a,
                        ..fabric.get(u, v)
                    }
                });
                let (u, v) = (x - left, y - top);
                let ink = if color.a >= 0.999 {
                    ink
                } else {
                    ink.over(self.image.get(u, v))
                };
                self.image.set(u, v, ink);
            }
        }
    }
}

/// Перекрашивает фактуру тайла в цвет `tint`, светотень остаётся (`PixelCanvas.material`).
pub fn material(tile: &Image, tint: Rgba) -> Image {
    let light = |color: Rgba| f64::from(color.luminance());
    let colors = tile.pixels.iter().map(|&bytes| Rgba::from_bytes(bytes));
    let solid = || colors.clone().filter(|color| color.a > 0.5);
    let mean = solid().map(light).sum::<f64>() / solid().count().max(1) as f64;
    let mean = mean.max(0.05);
    let pixels = colors.clone().map(|color| {
        let share = (light(color) / mean).clamp(0.55, 1.5);
        let tinted = if color.a <= 0.5 {
            tint
        } else if share > 1. {
            tint.lightened((share - 1.) * 0.9)
        } else {
            tint.darkened((1. - share) * 0.9)
        };
        let solid = if color.a <= 0.5 { tint.a } else { 1. };
        Rgba { a: solid, ..tinted }.bytes()
    });
    Image {
        pixels: pixels.collect(),
        ..*tile
    }
}
