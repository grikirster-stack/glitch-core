//! Мячик, ворота и кольцо на экране: что о них говорит плашка, как катится мячик и какой счёт висит над
//! воротами (`_draw` из scripts/machines/toy_goal.gd и toy_hoop.gd). Правила — engine/src/world/ball.rs,
//! рисунок мячика — engine/src/ball.rs.
use super::{words::balls as words, Scene};
use crate::text;
use mur_glitch_core::{
    ball,
    canvas::{Canvas, Rect},
    catalog::{Item, Place, Rgba, Throw},
    math::Vec2,
    world::{Deed, Work},
};

/// Верх ворот и щита кольца от середины их клетки: над ним и висит счёт.
const GOAL_TOP: i32 = -40;
const HOOP_TOP: i32 = -56;
const PLATE: Rgba = Rgba::rgb(0.11, 0.14, 0.19).alpha(0.85);
const SCORE: Rgba = Rgba::opaque(0xFFD86E);
const GOAL: Rgba = Rgba::opaque(0xFF7A6E);
const HIT: Rgba = Rgba::opaque(0xFF9A4E);

impl Scene {
    /// Мячик в лапе: как его бросить.
    pub(super) fn throw_ball_words(&self) -> Option<&'static str> {
        let held = self.world.bag.selected_stack().item;
        let is_ball = self.world.catalog.item(held).place == Place::Throw(Throw::Ball);
        is_ball.then(|| words::throw(held == Item::BASKETBALL, self.by_touch()))
    }

    /// Мячик под лапами: его заберёт клавиша E.
    pub(super) fn take_ball_words(&self) -> Option<String> {
        let ball = &self.world.balls.list[self.near_ball()?];
        Some(words::take(ball.item() == Item::BASKETBALL).into())
    }

    /// Мячик, на который смотрит клавиша E.
    pub(super) fn near_ball(&self) -> Option<usize> {
        let is_aimed = self.target()?.deed == Deed::Ball;
        self.world.ball_beside().filter(|_| is_aimed)
    }

    pub(super) fn draw_balls(&self, sketch: &mut Canvas, frame: Rect) {
        let near = frame.grow(ball::RADIUS as f32 + 1.);
        for ball in &self.world.balls.list {
            if near.contains(ball.position.x, ball.position.y) {
                ball::draw(sketch, ball.position, ball.spin, ball.skin);
            }
        }
        sketch.move_to(Vec2::default());
    }
}

/// Счёт над воротами и кольцом. После попадания вместо него мигает возглас.
pub(super) fn draw_score(sketch: &mut Canvas, work: &Work) {
    let (score, top, shout, color) = match work {
        Work::Goal(score) => (score, GOAL_TOP, "ГОЛ!", GOAL),
        Work::Hoop(score) => (score, HOOP_TOP, "ПОПАЛ!", HIT),
        _ => return,
    };
    let (label, ink) = if score.flash <= 0. {
        (score.count.to_string(), SCORE)
    } else if (score.flash * 8.) as i64 % 2 == 0 {
        (shout.into(), color)
    } else {
        (shout.into(), SCORE)
    };
    let wide = text::width(&label, 1) - 1;
    let (left, low) = (-wide / 2, top - 2);
    let plate = Rect::new((left - 3) as f32, (low - 12) as f32, (wide + 6) as f32, 12.);
    sketch.rect(plate, PLATE);
    text::write(sketch, (left, low - 9), &label, ink);
}
