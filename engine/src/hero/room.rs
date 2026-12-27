//! Котик в комнате: он ходит и прыгает по её карте, а удары с улицы сюда не долетают
//! (`_integrate_house` из scripts/entities/player.gd).

use super::{
    Hero, Keys, ACCEL, CLIMB_SPEED, FRICTION, GRAVITY, JUMP, MAX_FALL, SPEED, SPRINT_SPEED,
};
use crate::{
    math::{move_toward, Vec2},
    room::Room,
};

/// В гостях котик неуязвим и ещё столько секунд после.
const SAFE: f64 = 0.3;
/// Ближе стольких пикселей от середины лесенки котик за неё хватается и выравнивается с такой
/// скоростью. Вбок по ней он ползёт медленно.
const GRIP: f64 = 10.0;
const CENTERS: f64 = 60.0;
const DRAGS: f64 = 0.4;

impl Hero {
    /// Перешагнуть порог. `indoors` — теперь он внутри.
    pub(crate) fn cross(&mut self, to: Vec2, indoors: bool) {
        self.teleport(to);
        self.set_flying(false);
        self.glide = None;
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
        if !self.climb_ladder(room, keys, dt) {
            if leaps && self.on_ground && !keys.down {
                self.velocity.y = -JUMP as f32;
                self.on_ground = false;
            }
            self.velocity.y = (self.velocity.y() + GRAVITY * dt).min(MAX_FALL) as f32;
        }
        let through = self.climbing || keys.down;
        let moved = room.move_body(self.position, self.velocity * dt, self.size(), through);
        self.position = moved.position;
        if moved.hit_y {
            self.on_ground |= self.velocity.y > 0.;
            self.velocity.y = 0.;
        } else {
            self.on_ground = false;
        }
        if moved.hit_x {
            self.velocity.x = 0.;
        }
        self.coyote = 0.;
    }

    /// Лесенка сквозь этажи: «вверх» и «вниз» — лезть, без них котик на ней висит. `false` — он не на
    /// лесенке.
    fn climb_ladder(&mut self, room: &Room, keys: Keys, dt: f64) -> bool {
        let tall = self.size().y();
        let ladder = room.ladder_at(self.position, tall);
        let ladder = ladder.filter(|x| (self.position.x() - x).abs() < GRIP);
        let (mut up, down) = (keys.up, keys.down);
        let holds = up || down || self.climbing && !self.on_ground;
        // Отпустил клавиши над самым полом — встаёт на него, а в верхней половине люка долезает сам.
        let idle = !up && !down;
        let stands = idle && room.over_floor(self.position, tall);
        self.climbing = holds && !stands && ladder.is_some();
        let Some(ladder) = ladder.filter(|_| self.climbing) else {
            return false;
        };
        up |= idle && room.in_hatch(self.position, tall);
        self.velocity.x = (self.velocity.x() * DRAGS) as f32;
        self.position.x = move_toward(self.position.x(), ladder, CENTERS * dt) as f32;
        self.velocity.y = match (up, down) {
            (true, _) => -CLIMB_SPEED,
            (_, true) => CLIMB_SPEED,
            _ => 0.,
        } as f32;
        true
    }
}
