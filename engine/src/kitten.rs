//! Рисунок котёнка с крыши (`_draw` из scripts/entities/kitten.gd). Знак «!» и «мяу!» над ним пишет клиент.

use crate::{
    canvas::{Canvas, Rect},
    cat::{Look, OUTLINE},
    catalog::Rgba,
    math::Vec2,
    ninja,
};

/// Мяукает раз в столько секунд и столько держит рот открытым.
pub(crate) const MEOWS: f64 = 3.2;
const OPEN: f64 = 1.1;
/// Дышит: голова выше и ниже за столько секунд.
const BREATH: f64 = 1.6;
const MOUTH: Rgba = Rgba::opaque(0xFF8FA8);

/// Что видно у котёнка в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Figure {
    pub at: Vec2,
    pub look: Look,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub breath: f64,
    /// Ждёт помощи и зовёт.
    pub calls: bool,
    /// Едет на спине: котик рисуется поверх него.
    pub rides: bool,
    /// Он дома и столько секунд бежит к двери.
    pub home: Option<f64>,
}

impl Figure {
    /// Сейчас мяукает.
    pub fn meows(&self) -> bool {
        self.calls && self.breath % MEOWS < OPEN
    }
}

/// Рисует малыша вокруг начала координат.
pub fn draw(canvas: &mut Canvas, kitten: &Figure) {
    let coat = kitten.look.coat();
    let is_right = kitten.facing > 0;
    let (side, right) = (kitten.facing as f32, f32::from(u8::from(is_right)));
    let is_up = kitten.meows() || kitten.breath % BREATH < BREATH * 0.5;
    let bob = if is_up { -1.0 } else { 0.0 };
    let mut paint = |x: f32, y: f32, w: f32, h: f32, color| {
        canvas.rect(Rect::new(x, y, w, h), color);
    };
    // Хвост торчит за спиной.
    paint(-side * 4.0 - right, -3.0, 2.0, 6.0, OUTLINE);
    paint(-side * 4.0 - 0.5, -2.0, 1.0, 4.0, coat.dark);
    // Тельце.
    paint(-4.0, -1.0, 8.0, 5.5, OUTLINE);
    paint(-3.0, 0.0, 6.0, 3.5, coat.base);
    if !coat.is_plain() {
        paint(-side * 2.0 - (1.0 - right), 0.0, 2.0, 2.0, coat.dark);
    }
    paint(if is_right { 1.0 } else { -3.0 }, 2.5, 2.0, 1.0, coat.light);
    // Голова чуть впереди.
    paint(side - 4.0, -7.0 + bob, 8.0, 7.0, OUTLINE);
    for ear in [-4.0, 1.0] {
        paint(side + ear, -9.0 + bob, 3.0, 3.0, OUTLINE);
    }
    paint(side - 3.0, -6.0 + bob, 6.0, 5.0, coat.base);
    for ear in [-3.0, 2.0] {
        paint(side + ear, -8.0 + bob, 1.0, 2.0, coat.dark);
    }
    for eye in [-2.0, 0.0] {
        paint(side + eye + right, -4.0 + bob, 1.0, 2.0, coat.iris);
    }
    if kitten.meows() {
        paint(side - (1.0 - right), -2.0 + bob, 1.0, 1.0, MOUTH);
    }
    if let Some(time) = kitten.home {
        let Vec2 { x, y } = Vec2::new(-3.0, -18.0 - time * 6.0).rounded();
        ninja::heart(canvas, (x, y));
    }
}
