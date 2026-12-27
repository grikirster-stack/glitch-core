//! Полёт котика в мастерской и птичкой (`Player._fly_input`, `set_flying`, `_fly`).
use super::{Climber, Hero, Keys, Rider};
use crate::{
    body::{Space, TILE},
    catalog::balance::{
        FEATHER_ACCEL, FEATHER_SPEED, FLY_ACCEL, FLY_DOUBLE_TAP, FLY_FAST_K, FLY_SPEED, FLY_TOP,
    },
    math::Vec2,
};

impl Hero {
    /// Считаем только отдельные нажатия прыжка. W и стрелка вверх ведут котика,
    /// но два нажатия подряд его не поднимут.
    pub(super) fn fly_input(&mut self, workshop: bool, leap: bool, dt: f64) -> bool {
        if self.is_bird() {
            return true;
        }
        if !workshop {
            self.set_flying(false);
            return false;
        }
        self.fly_tap = (self.fly_tap - dt).max(0.);
        if leap && self.stun <= 0. {
            if self.fly_tap > 0. {
                self.fly_tap = 0.;
                self.set_flying(!self.flying);
            } else {
                self.fly_tap = FLY_DOUBLE_TAP;
            }
        }
        self.flying
    }

    /// Птичку так не посадить: её держит перо.
    pub(crate) fn set_flying(&mut self, on: bool) -> bool {
        if self.flying == on || self.is_bird() {
            return false;
        }
        self.flying = on;
        self.fall_from = None;
        self.climber = Climber::new();
        if on {
            self.feats.folded |= self.fold_wings();
            self.climbing = false;
            self.on_liana = false;
            self.ledge = None;
            self.gear = None;
            self.rider = Rider::default();
            // Падение останавливается сразу, прыжок вверх продолжается плавно.
            self.velocity.y = self.velocity.y.min(0.);
        }
        true
    }

    pub(super) fn fly(&mut self, space: &Space, keys: Keys, way: i32, sprint: bool, dt: f64) {
        let up = keys.up || keys.jump;
        let vertical = if self.stun > 0. {
            0
        } else {
            i32::from(keys.down) - i32::from(up)
        };
        let dir = Vec2::new(f64::from(way), f64::from(vertical)).limit_length(1.);
        let (speed, accel) = if self.is_bird() {
            // Бег птичку не ускоряет, и её слегка заносит.
            (FEATHER_SPEED, FEATHER_ACCEL)
        } else if sprint {
            (FLY_SPEED * FLY_FAST_K, FLY_ACCEL)
        } else {
            (FLY_SPEED, FLY_ACCEL)
        };
        self.velocity = self.velocity.move_toward(dir * speed, accel * dt);
        if way != 0 {
            self.facing = way;
        }
        let moved = space.move_hero(self.position, self.velocity * dt, self.size(), false);
        self.position = moved.position;
        // Верх камеры не уходит за край мира. Оставляем две клетки над ушами.
        let ceiling = FLY_TOP * TILE + self.size().y() * 0.5;
        if self.position.y() < ceiling {
            self.position.y = ceiling as f32;
            self.velocity.y = self.velocity.y.max(0.);
        }
        let landed = moved.hit_y && self.velocity.y > 0. && keys.down && !self.is_bird();
        if moved.hit_x {
            self.velocity.x = 0.;
        }
        if moved.hit_y {
            self.velocity.y = 0.;
        }
        self.on_ground = landed;
        self.coyote = 0.;
        self.jump_buffer = 0.;
        if landed {
            self.set_flying(false);
        }
    }
}
