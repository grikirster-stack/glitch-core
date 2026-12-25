//! Холст: рисунок как список вызовов `CanvasItem` из Godot. Пиксели по списку считает
//! клиент, а сам список сверяется с игрой без экрана.

use crate::{catalog::Rgba, math::Vec2};
use alloc::vec::Vec;

/// Rect2 из Godot.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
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

    /// Шире на `by` с каждой стороны.
    pub fn grow(self, by: f32) -> Self {
        Self::new(self.x - by, self.y - by, self.w + by * 2., self.h + by * 2.)
    }
}

/// Команда рисования. Новые добавляем, когда их просит перенесённый рисунок.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Draw {
    /// `draw_rect(rect, color)`.
    Rect(Rect, Rgba),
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

    pub fn rect(&mut self, rect: Rect, color: Rgba) {
        let place = Rect {
            x: self.origin.x + rect.x,
            y: self.origin.y + rect.y,
            ..rect
        };
        self.list.push(Draw::Rect(place, color));
    }
}
