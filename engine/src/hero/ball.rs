//! Котик-мячик (ADR-029 § 18): на земле сам подпрыгивает, а от стен, потолка и крыш отскакивает
//! (`_ball_up`, `_ball_bounce`, `_ball_wall` и `_ball_tick` из scripts/entities/player.gd).

use super::{Hero, NOISE_JUMP};
use crate::{
    catalog::{
        balance::{
            BALL_CAT_BOUNCE_K, BALL_CAT_BOUNCE_MAX, BALL_CAT_HELD_K, BALL_CAT_HOP, BALL_CAT_PUMP_K,
            BALL_CAT_WALL_K, BALL_CAT_WALL_MIN, RUBBER_WALL_FLY,
        },
        Form,
    },
    math::{lerp_angle, turn},
    state::State,
};

/// Радиус, с которым мячик катится и рисуется.
pub const RADIUS: f64 = 8.;
/// Столько секунд он сплющен после отскока.
pub const SQUASH: f64 = 0.12;
/// В воздухе мордочка возвращается вперёд, долей в секунду.
const RIGHTS: f64 = 6.;

/// Что мячик помнит о своих прыжках.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Bounce {
    /// Сколько секунд он ещё сплющен.
    pub squash: f64,
    /// На сколько мордочка обежала круг, радианы.
    pub roll: f64,
    /// «Вниз» нажали в прыжке: уступ, на который он сядет, его не удержит.
    pub(super) drops: bool,
}

impl Hero {
    /// Как мячик сплющен и повёрнут.
    pub fn bounce(&self) -> Bounce {
        self.shape.bounce
    }

    /// Мордочка катится вместе с мячиком, а в прыжке смотрит вперёд.
    pub(super) fn roll_on(&mut self, dt: f64) {
        let bounce = &mut self.shape.bounce;
        bounce.squash = (bounce.squash - dt).max(0.);
        bounce.roll = if self.on_ground {
            let rolled = self.velocity.x() * f64::from(self.facing) * dt / RADIUS;
            turn(bounce.roll + rolled)
        } else {
            lerp_angle(bounce.roll, 0., (dt * RIGHTS).min(1.))
        };
    }

    /// Отрывается от земли с такой скоростью вверх. Чем выше, тем ниже тон.
    fn leap_up(&mut self, up: f64) {
        self.velocity.y = -up as f32;
        self.on_ground = false;
        (self.coyote, self.jump_buffer) = (0., 0.);
        self.fall_from = None;
        self.make_noise(NOISE_JUMP);
        self.shape.bounce.squash = SQUASH;
        self.feats.hopped = Some((up / BALL_CAT_BOUNCE_MAX).clamp(0., 1.));
    }

    /// Подпрыгивает с места, а с зажатым прыжком — выше.
    pub(super) fn hop_off(&mut self, held: bool) {
        let more = if held { BALL_CAT_HELD_K } else { 1. };
        self.leap_up(BALL_CAT_HOP * more);
    }

    /// Сел на твёрдое. «Вниз» — катится, прыжок зажат — раскачивается.
    pub(super) fn bounce_off_floor(&mut self, impact: f64, held: bool, down: bool) {
        if down || self.stun > 0. {
            return;
        }
        let up = if held {
            (impact * BALL_CAT_PUMP_K).max(BALL_CAT_HOP * BALL_CAT_HELD_K)
        } else {
            (impact * BALL_CAT_BOUNCE_K).max(BALL_CAT_HOP)
        };
        self.leap_up(up.min(BALL_CAT_BOUNCE_MAX));
    }

    /// Ударился головой о потолок. `false` — слишком слабо, чтобы отскочить.
    pub(super) fn bounce_off_roof(&mut self, impact: f64) -> bool {
        let bounces = self.is(Form::Ball) && impact <= -BALL_CAT_WALL_MIN;
        if bounces {
            self.velocity.y = (-impact * BALL_CAT_WALL_K) as f32;
            self.bump();
        }
        bounces
    }

    /// Влетел боком в стену: летит назад сам, руль его к ней не возвращает.
    pub(super) fn bounce_off_side(&mut self, side: i32) -> bool {
        let speed = self.velocity.x().abs();
        let bounces = self.is(Form::Ball) && speed >= BALL_CAT_WALL_MIN;
        if bounces {
            self.velocity.x = (-f64::from(side) * speed * BALL_CAT_WALL_K) as f32;
            self.facing = -side;
            (self.wall_fly, self.wall_side) = (RUBBER_WALL_FLY, side);
            self.bump();
        }
        bounces
    }

    fn bump(&mut self) {
        self.shape.bounce.squash = SQUASH;
        self.feats.bumped = true;
    }

    /// На уступе мячик не стоит: «вниз», нажатое в прыжке, роняет его сквозь следующий. `true` — он
    /// как раз на таком.
    pub(super) fn falls_through(&mut self, fresh: bool, down: bool) -> bool {
        if !self.is(Form::Ball) {
            return false;
        }
        let bounce = &mut self.shape.bounce;
        if fresh && !self.on_ground {
            bounce.drops = true;
        } else if !down {
            bounce.drops = false;
        }
        bounce.drops
    }

    pub(super) fn stop_falling_through(&mut self) {
        self.shape.bounce.drops = false;
    }
}
