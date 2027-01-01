//! Кисть рисунков кампании и домиков у лагеря: точки парами чисел, как в играх на Godot, и общие цвета.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
};
use alloc::vec::Vec;

pub(super) const INK: Rgba = Rgba::opaque(0x3A3640);
pub(super) const WOOD: Rgba = Rgba::opaque(0xB18062);
pub(super) const WOOD_DARK: Rgba = Rgba::opaque(0x7A5644);
pub(super) const PAPER: Rgba = Rgba::opaque(0xEFDAB0);
pub(super) const AMBER: Rgba = Rgba::opaque(0xFFD77E);
pub(super) const STONE: Rgba = Rgba::opaque(0x8999A7);
pub(super) const STONE_DARK: Rgba = Rgba::opaque(0x5F6B78);
pub(super) const GLASS: Rgba = Rgba::opaque(0x7FC7E8);
pub(super) const ROOF: Rgba = Rgba::opaque(0x9E5A52);

type Point = (f64, f64);

fn at((x, y): Point) -> Vec2 {
    Vec2::new(x, y)
}

fn area((x, y, wide, tall): (f64, f64, f64, f64)) -> Rect {
    Rect::new(x as f32, y as f32, wide as f32, tall as f32)
}

pub(crate) struct Pen<'a>(pub &'a mut Canvas);

impl Pen<'_> {
    /// Левый верхний угол, ширина и высота.
    pub fn rect(&mut self, place: (f64, f64, f64, f64), ink: Rgba) {
        self.0.rect(area(place), ink);
    }

    pub fn frame(&mut self, place: (f64, f64, f64, f64), width: f64, ink: Rgba) {
        self.0.frame(area(place), width as f32, ink);
    }

    pub fn line(&mut self, from: Point, to: Point, width: f64, ink: Rgba) {
        self.0.stroke(at(from), at(to), width, ink);
    }

    /// Ломаная.
    pub fn path(&mut self, points: &[Point], width: f64, ink: Rgba) {
        for pair in points.windows(2) {
            self.line(pair[0], pair[1], width, ink);
        }
    }

    pub fn arc(
        &mut self,
        middle: Point,
        radius: f64,
        sweep: (f64, f64),
        points: usize,
        width: f64,
        ink: Rgba,
    ) {
        self.0.arc(at(middle), radius, sweep, points, width, ink);
    }

    pub fn disk(&mut self, middle: Point, radius: f64, ink: Rgba) {
        self.0.disk(at(middle), radius, ink);
    }

    /// Выпуклая фигура.
    pub fn shape(&mut self, points: &[Point], ink: Rgba) {
        let corners: Vec<Vec2> = points.iter().copied().map(at).collect();
        self.0.fan(&corners, ink);
    }
}
