//! Голоса над берегом (scripts/world/star_echo_choir.gd): у каждого имени своя поющая голова. Показали на неё —
//! она станет вторым голосом, а слева от ладони меняют место, которое вырастет.

use super::{
    art::{block, Art, LIGHT},
    song::Shape,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
};
use core::f64::consts::TAU;

/// Рисунок места слева от ладони.
const ICON: Vec2 = Vec2 { x: -51.0, y: -42.0 };

/// На что показали над берегом.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Pick {
    /// Голос этого цвета.
    Voice(u8),
    /// Сменить место, которое вырастет.
    Shape,
}

/// Где голова номер `i` из стольких. Середины стоят по сетке мира, чтобы щелчок по клетке выбирал одну.
pub(super) fn place(i: usize, count: usize) -> Vec2 {
    let x = (2 * i as i32 - count as i32 + 1) * 16;
    let down = if x.abs() > 60 { 6 } else { 0 };
    Vec2::new(x.into(), f64::from(down - 85))
}

fn holds(middle: Vec2, half: f32, at: Vec2) -> bool {
    let spot = at - middle;
    Rect::new(-half, -half, half * 2.0, half * 2.0).contains(spot.x, spot.y)
}

/// На какую из голов показали точкой, отмеренной от воды под ладонью. `is_trial` — имя примеряют, и место можно
/// сменить. Одинокая роща поёт сама, выбирать ещё не из чего.
pub fn pick(at: Vec2, voices: &[u8], is_trial: bool) -> Option<Pick> {
    if voices.len() < 2 {
        return None;
    }
    if is_trial && holds(ICON, 18.0, at) {
        return Some(Pick::Shape);
    }
    let mut heads = voices.iter().enumerate();
    let head = heads.find(|(i, _)| holds(place(*i, voices.len()), 16.0, at));
    head.map(|(_, &voice)| Pick::Voice(voice))
}

/// Что примеряют: место, лепесток, второй голос и есть ли ещё другие места.
#[derive(Clone, Copy, Debug)]
pub struct Choice {
    pub shape: Shape,
    pub color: u8,
    pub second: u8,
    pub has_more: bool,
}

impl Art {
    /// `voice` — чей слог звучит, `pulse` — насколько громко.
    pub fn draw_choir(
        &self,
        canvas: &mut Canvas,
        voices: &[u8],
        choice: Option<Choice>,
        time: f64,
        (voice, pulse): (u8, f64),
    ) {
        if voices.len() < 2 {
            return;
        }
        if let Some(choice) = choice.filter(|choice| choice.shape != Shape::Grove) {
            canvas.disk(ICON, 19.0, Rgba::hex(0x2524_45d9));
            let icon = self.icon(choice.shape, choice.color);
            canvas.picture(icon, ICON.offset(-16.0, -14.0), Rgba::WHITE);
            if choice.has_more {
                for i in 0..4 {
                    let i = i as f32;
                    block(canvas, ICON, [i - 3.0, i + 16.0, 7.0 - 2.0 * i, 1.0], LIGHT);
                }
            }
        }
        for (i, &color) in voices.iter().enumerate() {
            let at = place(i, voices.len());
            let sound = if color == voice { pulse } else { 0.0 };
            if choice.is_some_and(|choice| choice.second == color) {
                canvas.arc(at, 14.0, (0.0, TAU), 24, 2.0, LIGHT);
            }
            self.draw_singer(canvas, at, color, time + 0.4 * i as f64, sound);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_tap_finds_the_head_and_the_picture_beside_the_paw() {
        let voices = [1, 2, 4];
        let heads = [-32.0, 0.0, 32.0];
        for (x, voice) in heads.into_iter().zip(voices) {
            let at = Vec2::new(x, -85.0);
            assert_eq!(pick(at, &voices, false), Some(Pick::Voice(voice)));
        }
        assert_eq!(pick(Vec2::new(0.0, -20.0), &voices, true), None);
        assert_eq!(pick(ICON, &voices, true), Some(Pick::Shape));
        assert_eq!(pick(ICON, &voices, false), None);
        assert_eq!(pick(Vec2::new(0.0, -85.0), &[1], false), None);
        // Крайние головы длинного хора стоят чуть ниже: над ними ушки соседей.
        let all = [1, 2, 3, 4, 5, 6, 7];
        assert_eq!(
            pick(Vec2::new(-96.0, -79.0), &all, false),
            Some(Pick::Voice(1))
        );
        assert_eq!(
            pick(Vec2::new(96.0, -64.0), &all, false),
            Some(Pick::Voice(7))
        );
    }
}
