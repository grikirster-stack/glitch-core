//! Котик-ящерица (ADR-029 § 22): плывёт сквозь песок и песчаник, а камень для неё — стена
//! (`_lizard_burrow` и `_sand_swim` из scripts/entities/player.gd).

use super::{Hero, Keys, ACCEL, JUMP, SPEED};
use crate::{
    body::{is_sand, Space, Walker},
    catalog::{balance::LIZARD_SAND_K, Form},
    math::Vec2,
};

/// Срок вышел в песке: сама она ползёт вверх с такой долей скорости.
const RISES: f64 = 0.6;

impl Hero {
    /// Тело задевает песок. Стоять на нём — не задевать.
    pub fn in_sand(&self, space: &Space) -> bool {
        space.in_sand(self.position, self.size())
    }

    /// Плывёт в песке: падения в нём нет.
    pub(super) fn swims_in_sand(&self, space: &Space) -> bool {
        self.is(Form::Lizard) && self.in_sand(space)
    }

    /// Ныряет или уже нырнула: «вниз» стоя на песке или шаг в песчаную стену.
    pub(super) fn burrows(&self, space: &Space, way: i32, down: bool) -> bool {
        if !self.is(Form::Lizard) {
            return false;
        }
        if self.in_sand(space) {
            return true;
        }
        if self.stun > 0. {
            return false;
        }
        let half = self.size() * 0.5;
        let (x, feet) = (self.position.x(), self.position.y() + half.y());
        let sandy = |x: f64, y: f64| is_sand(space.tile_at(Vec2::new(x, y)));
        if self.on_ground && down && sandy(x, feet + 2.) {
            return true;
        }
        way != 0 && sandy(x + f64::from(way) * (half.x() + 1.), feet - 4.)
    }

    /// Шаг в песке: во все стороны, а без клавиш она стоит.
    pub(super) fn swim_in_sand(
        &mut self,
        space: &Space,
        keys: Keys,
        way: i32,
        (held, fresh): (bool, bool),
        dt: f64,
    ) {
        self.feats.dived = !core::mem::replace(&mut self.shape.digs, true);
        let calm = self.stun > 0.;
        let (up, down) = (!calm && held, !calm && keys.down);
        let speed = SPEED * LIZARD_SAND_K;
        let rise = match (up, down) {
            (true, false) => -speed,
            (false, true) => speed,
            _ if self.shape.left <= 0. => -speed * RISES,
            _ => 0.,
        };
        let goal = Vec2::new(f64::from(way) * speed, rise);
        self.velocity = self.velocity.move_toward(goal, ACCEL * dt);
        let head = self.position.offset(0., -self.size().y() * 0.4);
        if fresh && !calm && !down && !is_sand(space.tile_at(head)) {
            // Голова уже над песком — выскочить наверх.
            self.velocity.y = (-JUMP * 0.85) as f32;
        }
        if way != 0 {
            self.facing = way;
        }
        let motion = self.velocity * dt;
        let moved = space.move_body(Walker::Lizard, self.position, motion, self.size());
        self.position = moved.position;
        if moved.hit_x {
            self.velocity.x = 0.;
        }
        if moved.hit_y {
            self.velocity.y = 0.;
        }
        (self.on_ground, self.climbing) = (false, false);
        (self.coyote, self.jump_buffer) = (0., 0.);
    }
}
