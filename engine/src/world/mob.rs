//! Общее котиков-мобов (scripts/entities/cat_mob.gd): ниндзя, Большой Мур и котёнок с крыши. Они ходят по
//! клеткам, на ступеньку запрыгивают, от резины скачут.

use super::{clock::STEP, GameWorld};
use crate::{
    body::Walker,
    catalog::balance::{RUBBER_THING_K, RUBBER_THING_MIN},
    hero::{
        ledges::{self, Climber, Stance},
        Footing, Ground,
    },
    math::{move_toward, Vec2},
    state::State,
    terrain::WIDTH,
};

const ACCEL: f64 = 900.0;
const GRAVITY: f64 = 900.0;
const MAX_FALL: f64 = 600.0;

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Body {
    pub position: Vec2,
    pub velocity: Vec2,
    pub on_ground: bool,
    /// Фаза шага.
    pub stride: f64,
}

/// Лапы того, кто знает уступы домов.
#[derive(Clone, Copy, Debug, State)]
pub(super) struct Grip {
    /// Уступ, на котором он стоит.
    pub ledge: Option<Footing>,
    /// Лезет вверх, и ловит его любой уступ.
    pub up: bool,
    pub climber: Climber,
}

impl Grip {
    /// Лапы котика, который ещё нигде не стоял.
    pub const fn new() -> Self {
        Self {
            ledge: None,
            up: false,
            climber: Climber::new(),
        }
    }
}

impl Body {
    pub fn at(position: Vec2) -> Self {
        Self {
            position,
            ..Self::default()
        }
    }

    /// Шаг со скоростью `way`. Упёрся в ступеньку — прыгает с силой `jump` (`CatMob._walk`).
    pub(super) fn walk(
        &mut self,
        world: &GameWorld,
        size: Vec2,
        way: f64,
        jump: f64,
        grip: Option<&mut Grip>,
    ) {
        self.velocity.x = move_toward(self.velocity.x(), way, ACCEL * STEP) as f32;
        self.velocity.y = (self.velocity.y() + GRAVITY * STEP).min(MAX_FALL) as f32;
        let motion = self.velocity * STEP;
        let space = world.space();
        let mut moved = space.move_body(Walker::Thing, self.position, motion, size);
        if let Some(grip) = grip {
            grip.climber.wait(STEP);
            let stance = Stance {
                at: self.position,
                size,
                on_ground: self.on_ground,
                on_slope: grip.ledge.is_some_and(|ledge| ledge.slope.is_some()),
            };
            let catch = grip.climber.catch(grip.up);
            grip.ledge = ledges::land(stance, &space, world.ledges(), motion, &mut moved, catch);
            if moved.hit_y && self.velocity.y >= 0.0 {
                let feet = moved.position.y() + size.y() * 0.5;
                grip.climber.stand(feet, grip.ledge);
            }
        }
        self.position = moved.position;
        let fall = self.velocity.y();
        if moved.hit_y {
            if fall >= RUBBER_THING_MIN && space.rubber_beside(self.position, size, (0, 1)) {
                self.velocity.y = (-fall * RUBBER_THING_K) as f32;
                self.on_ground = false;
            } else {
                self.on_ground |= fall > 0.0;
                self.velocity.y = 0.0;
            }
        } else if fall.abs() > 1.0 {
            self.on_ground = false;
        }
        if moved.hit_x {
            if self.on_ground && way.abs() > 1.0 {
                self.velocity.y = -jump as f32;
                self.on_ground = false;
            } else {
                self.velocity.x = 0.0;
            }
        }
        let edge = (WIDTH * 16) as f64 - 8.0;
        self.position.x = self.position.x().clamp(8.0, edge) as f32;
        self.stride += self.velocity.x().abs() * STEP * 0.08;
    }
}

/// signf: у нуля знака нет.
pub(super) fn sign(x: f64) -> f64 {
    if x == 0.0 {
        0.0
    } else {
        x.signum()
    }
}
