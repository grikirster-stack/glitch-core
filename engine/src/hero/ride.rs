//! Гондола канатки: котик стоит на её полу, E выпускает его на остановке, а пробел — на ходу
//! (`_ride_board`, `_ride_exit`, `_ride_catch` и `_integrate_ride` из scripts/entities/player.gd).

use super::{Ground, Hero, Keys, JUMP};
use crate::{
    body::{Space, Walker},
    catalog::balance::CABIN_SPEED,
    math::Vec2,
};

/// Во сколько раз быстрее гондолы может считать себя седок. Когда он садится, его переносит к ней.
const RUSH: f64 = 1.5;
/// Пробел выбрасывает из гондолы вбок и вверх.
const LEAP_ASIDE: f64 = 90.;
const LEAP_UP: f64 = JUMP * 0.7;
/// Стоящая гондола ловит того, кто падает в неё быстрее, но не сразу после выхода.
const CATCH_FALL: f64 = 60.;
const CATCH_AFTER: f64 = 0.8;
/// Докуда котик шагнёт вбок, если под гондолой пусто.
const ASIDE: f64 = 10.;
const FAR_ASIDE: f64 = 16.;

impl Hero {
    /// Встать на пол гондолы. `seat` — где там середина тела.
    pub(crate) fn board(&mut self, cabin: i64, seat: Vec2) {
        self.set_flying(false);
        self.glide = None;
        self.ride = Some(cabin);
        self.position = seat;
        self.velocity = Vec2::default();
        (self.on_ground, self.climbing) = (true, false);
        self.fall_from = None;
    }

    /// Выйти на пол под гондолой, а если там пусто, как наверху шахты, — вбок на твёрдое.
    /// `floor` — середина пола гондолы.
    pub(crate) fn alight(&mut self, space: &Space, floor: Vec2) {
        self.leave();
        self.velocity = Vec2::default();
        let size = self.size();
        let (aside, half) = (f64::from(self.facing) * ASIDE, size * 0.5);
        let spots = [0., aside, -aside, FAR_ASIDE, -FAR_ASIDE];
        let spots = spots.map(|dx| floor.offset(dx, -half.y() - 0.5));
        let sole = Vec2 { x: size.x, y: 3. };
        let stands = |spot: &Vec2| {
            let under = spot.offset(-half.x(), half.y());
            !space.blocked_from(Walker::Hero, *spot - half, size)
                && space.blocked_from(Walker::Hero, under, sole)
        };
        self.position = spots.into_iter().find(stands).unwrap_or(self.position);
    }

    fn leave(&mut self) {
        // С крыши почты слетают мягко: внизу сугроб.
        self.soft |= self.is_perched();
        self.ride = None;
        self.catch_pause = CATCH_AFTER;
    }

    /// Сидит ли он на крыше почты Снега, среди друзей. Номера меньше нуля — эти места, а остальные — гондолы.
    pub fn is_perched(&self) -> bool {
        self.ride.is_some_and(|ride| ride < 0)
    }

    /// Шаг в гондоле. Её сняли — котик падает.
    pub(super) fn sit(&mut self, seat: Option<Vec2>, keys: Keys, dt: f64) {
        let Some(seat) = seat else {
            self.leave();
            self.on_ground = false;
            return;
        };
        let way = (seat - self.position) / dt;
        self.velocity = way.limit_length(CABIN_SPEED * RUSH);
        self.position = seat;
        self.on_ground = true;
        self.coyote = 0.;
        if keys.left || keys.right {
            self.facing = if keys.left { -1 } else { 1 };
        }
        if !core::mem::replace(&mut self.space_held, keys.jump) && keys.jump {
            self.leave();
            self.velocity = Vec2::new(f64::from(self.facing) * LEAP_ASIDE, -LEAP_UP);
            self.on_ground = false;
        }
    }

    /// Шагнул в шахту, где стоит гондола, — оказался в ней, а не пролетел насквозь.
    pub(super) fn drop_in(&mut self, ground: &impl Ground, dt: f64) {
        self.catch_pause = (self.catch_pause - dt).max(0.);
        let flies = self.flying || self.glide.is_some();
        if self.on_ground || flies || self.catch_pause > 0. || self.velocity.y() < CATCH_FALL {
            return;
        }
        let cabin = ground.cabin_in_shaft(self.position);
        if let Some((cabin, seat)) = cabin.and_then(|id| Some((id, ground.seat(id)?))) {
            self.board(cabin, seat);
        }
    }
}
