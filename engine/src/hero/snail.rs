//! Котик-улитка (ADR-029 § 17): медленно ползёт по полу, стенам и потолку
//! (`_snail_crawl` и `touching_ceiling` из scripts/entities/player.gd).

use super::{Hero, Keys, SPEED};
use crate::{
    body::Space,
    catalog::{
        balance::{MIX_BALL_K, SNAIL_SPEED_K},
        Form,
    },
    state::State,
};

/// С такой скоростью она прижимается к стене и к потолку.
const PRESS: f64 = 30.;

/// За что держится улитка.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Grip {
    /// −1 — стена слева, 1 — справа, 0 — никакая.
    pub(super) wall: i32,
    pub(super) ceiling: bool,
}

/// К чему улитка прижата.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Side {
    Floor,
    Ceiling,
    /// 1 — стена справа, −1 — слева.
    Wall(i32),
}

impl Hero {
    /// Где улитка сидит: так её и рисуют.
    pub fn clings(&self, space: &Space) -> Side {
        if self.on_ground {
            Side::Floor
        } else if self.touches_ceiling(space) {
            Side::Ceiling
        } else {
            let wall = [1, -1]
                .into_iter()
                .find(|&side| self.touches_wall(space, side));
            wall.map_or(Side::Floor, Side::Wall)
        }
    }

    fn touches_ceiling(&self, space: &Space) -> bool {
        let size = self.size();
        let (edge, up) = (size.x() * 0.45, size.y() * 0.5 + 1.);
        [-edge, edge]
            .iter()
            .any(|&dx| space.def_at(self.position.offset(dx, -up)).solid)
    }

    /// Шаг улитки. В стену или с «вверх» она ползёт вверх, «вниз» отцепляет её от потолка.
    pub(super) fn crawl(&mut self, space: &Space, keys: Keys, way: i32, held: bool) {
        // Прыгать улитка не умеет, поэтому голова мячика её торопит.
        let hurry = if self.shape.head == Some(Form::Ball) {
            MIX_BALL_K
        } else {
            1.
        };
        let speed = SPEED * SNAIL_SPEED_K * hurry;
        let grip = self.shape.grip;
        let holds = |side: i32| {
            let keeps = grip.wall == side && way == 0;
            (way == side || keeps) && self.touches_wall(space, side)
        };
        let wall = [1, -1].into_iter().find(|&side| holds(side)).unwrap_or(0);
        let starts = grip.ceiling || held || wall != 0;
        let ceiling = self.touches_ceiling(space) && !keys.down && starts;
        self.shape.grip = Grip { wall, ceiling };
        self.velocity.x = (f64::from(way) * speed) as f32;
        self.climbing = false;
        if wall != 0 {
            self.velocity.y = if held || way == wall {
                -speed
            } else if keys.down {
                speed
            } else {
                0.
            } as f32;
            if way == 0 {
                self.velocity.x = (f64::from(wall) * PRESS) as f32;
            }
            self.climbing = !self.on_ground;
        } else if ceiling {
            self.velocity.y = -PRESS as f32;
            self.climbing = true;
        }
    }
}
