//! Котик в комнате: он ходит и прыгает по её карте, а удары с улицы сюда не долетают
//! (`_integrate_house` из scripts/entities/player.gd).

use super::{Hero, Keys, ACCEL, FRICTION, GRAVITY, JUMP, MAX_FALL, SIZE, SPEED, SPRINT_SPEED};
use crate::{
    math::{move_toward, Vec2},
    room::Room,
};

/// В гостях котик неуязвим и ещё столько секунд после.
const SAFE: f64 = 0.3;

impl Hero {
    /// Перешагнуть порог. `indoors` — теперь он внутри.
    pub(crate) fn cross(&mut self, to: Vec2, indoors: bool) {
        self.teleport(to);
        self.set_flying(false);
        self.climbing = false;
        self.indoors = indoors;
    }

    /// Жив и на улице: к тому, кто в гостях, вещи не летят, и тени его не чуют.
    pub(crate) fn is_outside(&self) -> bool {
        !self.is_dead() && !self.indoors
    }

    pub(super) fn stroll(&mut self, room: &Room, keys: Keys, sprint: bool, dt: f64) {
        let held = keys.jump || keys.up;
        let leaps = held && !self.jump_held;
        self.jump_held = held;
        self.invuln = self.invuln.max(SAFE);
        let way = i32::from(keys.right) - i32::from(keys.left);
        let (target, step) = if way == 0 {
            (0., FRICTION)
        } else {
            self.facing = way;
            let speed = if sprint { SPRINT_SPEED } else { SPEED };
            (f64::from(way) * speed, ACCEL)
        };
        self.velocity.x = move_toward(self.velocity.x(), target, step * dt) as f32;
        if leaps && self.on_ground && !keys.down {
            self.velocity.y = -JUMP as f32;
        }
        self.velocity.y = (self.velocity.y() + GRAVITY * dt).min(MAX_FALL) as f32;
        let moved = room.move_body(self.position, self.velocity * dt, SIZE);
        self.position = moved.position;
        self.on_ground = moved.on_ground;
        if moved.hit_y {
            self.velocity.y = 0.;
        }
        if moved.hit_x {
            self.velocity.x = 0.;
        }
        self.climbing = false;
        self.coyote = 0.;
    }
}
