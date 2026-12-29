//! Элитры и ракета за спиной (`_open_wings`, `_glide`, `_firework_boost` из scripts/entities/player.gd).
//! Прыжок в воздухе раскрывает крылья: в пике котик разгоняется, а запас скорости тратит на высоту.
//! Ракета тащит его вверх сама.

use super::{Hero, Keys, COYOTE_TIME, CRASHES, JUMP, NOISE_WALK};
use crate::{
    body::{Space, TILE},
    catalog::balance::{
        FIREWORK_CEILING, FIREWORK_MAX_SPEED, FIREWORK_PITCH, FIREWORK_PITCH_CLIMB,
        FIREWORK_THRUST, FIREWORK_TIME, GLIDE_DRAG, GLIDE_GRAVITY, GLIDE_MAX_SPEED, GLIDE_PITCH,
        GLIDE_PITCH_CLIMB, GLIDE_PITCH_DIVE, GLIDE_PITCH_RATE, GLIDE_STALL, GLIDE_TURN_KEEP,
    },
    math::{atan2, cos, move_toward, sin, Vec2},
    state::State,
};

/// Раскрывает крылья хотя бы с такой скоростью, а ракета даёт не меньше второй.
const OPENS: f64 = GLIDE_STALL + 30.;
const LAUNCHES: f64 = GLIDE_STALL * 2.;
/// Быстрее этого нос снова слушается.
const RECOVERS: f64 = GLIDE_STALL * 1.8;
/// Потерял скорость — нос клонится вниз хотя бы на столько.
const SINKS: f64 = GLIDE_PITCH_DIVE * 0.8;
/// После удара о потолок нос смотрит вниз хотя бы на столько, а от скорости остаётся такая доля.
const BUMPED: f64 = 0.35;
const BUMP_KEEP: f64 = 0.7;

/// Раскрытые крылья.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Glide {
    /// Наклон носа в радианах, вниз — плюс.
    pub pitch: f64,
    /// Скорость вдоль носа.
    pub speed: f64,
    /// Летел слишком медленно, и нос сам идёт вниз.
    is_stalled: bool,
    /// Сколько секунд ещё тянет ракета.
    pub boost: f64,
}

impl Hero {
    /// Летит на ракете: за спиной у него пламя.
    pub fn is_boosting(&self) -> bool {
        self.glide.is_some_and(|glide| glide.boost > 0.)
    }

    /// Крылья держатся, пока котика не ударили и он не в воде, не в лаве и не в гондоле. Мышке, улитке и
    /// мячику их не раскрыть.
    pub(crate) fn can_glide(&self, space: &Space) -> bool {
        let is_free = self.stun <= 0. && !self.is_dead() && self.ride.is_none();
        is_free && !self.has_no_paws() && !space.tile_at(self.position).is_liquid()
    }

    /// Скорость и наклон крылья берут из движения.
    pub(super) fn open_wings(&mut self) {
        let (vx, vy) = (self.velocity.x(), self.velocity.y());
        if vx.abs() > 1. {
            self.facing = if vx > 0. { 1 } else { -1 };
        }
        self.climbing = false;
        self.jump_buffer = 0.;
        self.glide = Some(Glide {
            pitch: atan2(vy, vx.abs().max(1.)).clamp(-GLIDE_PITCH_CLIMB, GLIDE_PITCH_DIVE),
            speed: self.velocity.length().max(OPENS),
            is_stalled: false,
            boost: 0.,
        });
    }

    /// Сложил крылья над крышей — встанет на неё: котика с неба ловит любой уступ. `false` — они и
    /// так сложены.
    pub(crate) fn fold_wings(&mut self) -> bool {
        let folds = self.glide.take().is_some();
        if folds {
            self.climber.forget();
        }
        folds
    }

    /// Ракета: с земли котик подскакивает, а сложенные крылья раскрываются носом вверх. `true` —
    /// раскрылись сейчас.
    pub(crate) fn boost(&mut self) -> bool {
        let opens = self.glide.is_none();
        if opens {
            if self.on_ground || self.coyote > 0. {
                self.velocity.y = self.velocity.y().min(-JUMP * 0.8) as f32;
                (self.on_ground, self.coyote) = (false, 0.);
            }
            self.open_wings();
        }
        let is_rising = self.velocity.y < 0.;
        if let Some(glide) = &mut self.glide {
            if opens {
                // С земли — круто вверх, иначе крыло сразу упрётся в холм.
                let steep = if is_rising {
                    FIREWORK_PITCH_CLIMB
                } else {
                    FIREWORK_PITCH
                };
                glide.pitch = glide.pitch.min(-steep);
                glide.speed = glide.speed.max(LAUNCHES);
            }
            glide.boost = FIREWORK_TIME;
        }
        opens
    }

    /// Шаг полёта. «Вверх» и «вниз» ведут нос, разворот съедает часть скорости.
    pub(super) fn glide_on(&mut self, space: &Space, keys: Keys, way: i32, dt: f64) {
        let Some(mut glide) = self.glide else {
            return;
        };
        self.ledge = None;
        if way != 0 && way != self.facing {
            self.facing = way;
            glide.speed *= GLIDE_TURN_KEEP;
        }
        let boosts = glide.boost > 0.;
        glide.boost = (glide.boost - dt).max(0.);
        // Над миром тяга гаснет: в космос котик не улетит.
        let pulls = boosts && self.position.y() > -FIREWORK_CEILING * TILE;
        glide.lean(keys, boosts, dt);
        glide.hurry(pulls, dt);
        let ahead = Vec2::new(f64::from(self.facing) * cos(glide.pitch), sin(glide.pitch));
        self.velocity = ahead * glide.speed;
        let moved = space.move_hero(self.position, self.velocity * dt, self.size(), false);
        self.position = moved.position;
        self.on_ground = moved.hit_y && self.velocity.y > 0.;
        if moved.hit_y {
            self.velocity.y = 0.;
            if !self.on_ground {
                glide.pitch = glide.pitch.max(BUMPED);
                glide.speed *= BUMP_KEEP;
            }
        }
        let rush = self.velocity.x().abs();
        if moved.hit_x {
            self.velocity.x = 0.;
        }
        // У стены ракета тащит дальше вверх, а без неё крылья складываются.
        let crashes = moved.hit_x && !(boosts && self.velocity.y < 0.);
        self.feats.crashed |= crashes && rush > CRASHES;
        self.glide = Some(glide);
        if self.on_ground || crashes {
            self.feats.folded |= self.fold_wings();
        }
        self.coyote = if self.on_ground { COYOTE_TIME } else { 0. };
        self.make_noise(NOISE_WALK);
    }
}

impl Glide {
    /// Куда идёт нос.
    fn lean(&mut self, keys: Keys, boosts: bool, dt: f64) {
        if boosts {
            self.is_stalled = false;
        } else if self.speed < GLIDE_STALL {
            self.is_stalled = true;
        } else if self.speed > RECOVERS {
            self.is_stalled = false;
        }
        let mut to = match (keys.down, keys.up, boosts) {
            (true, ..) => GLIDE_PITCH_DIVE,
            (_, true, true) => -FIREWORK_PITCH_CLIMB,
            (_, true, false) => -GLIDE_PITCH_CLIMB,
            (.., true) => -FIREWORK_PITCH,
            _ => GLIDE_PITCH,
        };
        if self.is_stalled {
            to = to.max(SINKS);
        }
        self.pitch = move_toward(self.pitch, to, GLIDE_PITCH_RATE * dt);
    }

    /// Вниз разгоняет, вверх тормозит, ракета толкает вдоль носа. То, что набрала она, потом съедает
    /// только воздух.
    fn hurry(&mut self, pulls: bool, dt: f64) {
        let mut push = GLIDE_GRAVITY * sin(self.pitch) - GLIDE_DRAG * self.speed;
        let mut top = GLIDE_MAX_SPEED;
        if pulls {
            push += FIREWORK_THRUST;
            top = FIREWORK_MAX_SPEED;
        }
        let top = top.max(self.speed.min(FIREWORK_MAX_SPEED));
        self.speed = (self.speed + push * dt).clamp(0., top);
    }
}
