//! Котик-белка (ADR-029 § 21): лезет по стволу ели и стоит на её лапах, как на уступах дома
//! (`_squirrel_trunk`, `_squirrel_climb` и `_squirrel_branch` из scripts/entities/player.gd).

use super::{liana::PULL, Ground, Hero, Keys, Traits, JUMP, NOISE_JUMP, SPEED};
use crate::{
    body::{Moved, Space, Walker},
    catalog::{
        balance::{SQUIRREL_CLIMB, SQUIRREL_GRIP, SQUIRREL_JUMP_K},
        Form, Tile,
    },
    flora::Fir,
    math::Vec2,
    state::State,
};
use alloc::vec::Vec;

/// Дальше этого от ствола лапы белку не ловят: шире самого широкого яруса.
const REACH: f64 = 40.;
/// Край яруса, на котором лапам не за что держаться.
const RIM: f64 = 2.;
/// Ступни ниже лапы не больше чем на столько — белка ещё на ней.
const SAG: f64 = 0.5;
/// «Вниз» на лапе: столько секунд не ловят ни она, ни те, что выше.
const DROP_TIME: f64 = 0.25;

/// За что держится белка. Ели — по номерам растений.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Perch {
    /// Ель, за ствол которой она держится.
    pub(super) trunk: Option<usize>,
    /// Ель, на лапе которой стоит.
    pub(super) bough: Option<usize>,
    /// Лапы на этой высоте и выше ещё столько секунд не ловят.
    pub(super) drop: (f64, f64),
}

impl Perch {
    pub(super) fn wait(&mut self, dt: f64) {
        self.drop.1 = (self.drop.1 - dt).max(0.);
    }
}

impl Hero {
    /// Держится за ствол ели.
    pub fn is_on_trunk(&self) -> bool {
        self.shape.perch.trunk.is_some()
    }

    /// Лапа ели прямо под ступнями.
    pub(super) fn bough_under(&self, ground: &impl Ground) -> Option<usize> {
        let (x, feet) = (self.position.x(), self.feet_y());
        let holds = |fir: &Fir| {
            let aside = (fir.root.x() - x).abs();
            let mut boughs = fir.boughs();
            boughs.any(|(y, half)| (y - feet).abs() <= 1. && aside <= half - RIM)
        };
        let firs = ground.firs(x, REACH);
        firs.iter().find(|fir| holds(fir)).map(|fir| fir.number)
    }

    /// Ствол, до которого белка дотянется: ступни между корнями и макушкой. Из нескольких — ближний.
    fn trunk_near(&self, firs: Vec<Fir>) -> Option<Fir> {
        let (x, feet) = (self.position.x(), self.feet_y());
        let mut best = (SQUIRREL_GRIP, None);
        for fir in firs {
            let aside = (fir.root.x() - x).abs();
            let fits = feet <= fir.root.y() + 1. && feet >= fir.top() - 2.;
            if fits && aside <= best.0 {
                best = (aside, Some(fir));
            }
        }
        best.1
    }

    /// Держится ли белка за ствол после этих клавиш, и за какой. `leap` — прыжок только что нажали:
    /// со ствола она прыгает туда, куда зажато.
    pub(super) fn grab_trunk(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        keys: Keys,
        leap: bool,
    ) -> Option<Fir> {
        if !self.is(Form::Squirrel) {
            return None;
        }
        let was = self.shape.perch.trunk.take();
        if self.stun > 0. || self.in_tile(space, Tile::WATER) {
            return None;
        }
        let mut firs = ground.firs(self.position.x(), SQUIRREL_GRIP);
        let held = firs.iter().position(|fir| Some(fir.number) == was);
        let (is_held, fir) = match held {
            Some(i) => (true, firs.swap_remove(i)),
            None => (false, self.trunk_near(firs)?),
        };
        let Keys { up, down, .. } = keys;
        let aside = keys.left != keys.right;
        if is_held && leap {
            let side = i32::from(keys.right) - i32::from(keys.left);
            let up = JUMP * traits.world_jump * SQUIRREL_JUMP_K;
            self.velocity = Vec2::new(f64::from(side) * SPEED, -up);
            if side != 0 {
                self.facing = side;
            }
            (self.coyote, self.jump_buffer) = (0., 0.);
            self.make_noise(NOISE_JUMP);
            return None;
        }
        // На бегу «вверх» у земли — прыжок мимо ствола.
        let is_passing = up && !down && !is_held && aside && self.is_near_ground(space);
        // «Вниз» на лапе у самого ствола — спрыгнуть ниже, а не схватиться.
        let falls = down && (self.on_ground || self.shape.perch.drop.1 > 0.);
        let grabs = is_held || (up || down) && !is_passing && !falls;
        let leaves = self.on_ground && down || !up && !down && aside;
        if grabs && !leaves {
            self.shape.perch.trunk = Some(fir.number);
            return Some(fir);
        }
        None
    }

    /// Скорость на стволе: белку тянет к его середине, а выше макушки не пускает.
    pub(super) fn climb_trunk(&mut self, fir: &Fir, keys: Keys, dt: f64) {
        self.velocity.y = match (keys.up, keys.down) {
            (true, _) => -SQUIRREL_CLIMB,
            (_, true) => SQUIRREL_CLIMB,
            _ => 0.,
        } as f32;
        let (feet, top) = (self.feet_y(), fir.top());
        let rise = self.velocity.y();
        if rise < 0. && feet + rise * dt < top {
            self.velocity.y = ((top - feet) / dt).min(0.) as f32;
        }
        let off = fir.root.x() - self.position.x();
        self.velocity.x = if off.abs() > 0.05 {
            (off / dt).clamp(-PULL, PULL) as f32
        } else {
            0.
        };
    }

    /// «Вниз» на лапе ели — спрыгнуть на ту, что ниже.
    pub(super) fn drop_from_bough(&mut self, fresh: bool, jumped: bool) {
        let stands = self.shape.perch.bough.is_some() && self.on_ground;
        if stands && fresh && !jumped && self.stun <= 0. {
            self.shape.perch.drop = (self.feet_y(), DROP_TIME);
            self.shape.perch.bough = None;
            self.on_ground = false;
        }
    }

    /// Ход сделан, а ступни прошли через лапу — белка встаёт на неё. Снизу сквозь лапы проходят.
    pub(super) fn land_on_bough(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        motion: Vec2,
        moved: &mut Moved,
    ) {
        self.shape.perch.bough = None;
        let is_climbing = self.shape.perch.trunk.is_some();
        if !self.is(Form::Squirrel) || is_climbing || motion.y < 0. {
            return;
        }
        let half = self.size() * 0.5;
        let (x, from) = (moved.position.x(), self.position.y() + half.y());
        let to = moved.position.y() + half.y();
        if to < from - 0.001 {
            // Клетки подняли её на горку — лапы ни при чём.
            return;
        }
        let (dropped, wait) = self.shape.perch.drop;
        let mut best: Option<(f64, usize)> = None;
        for fir in ground.firs(x, REACH) {
            let aside = (x - fir.root.x()).abs();
            for (y, wide) in fir.boughs() {
                let is_lower = best.is_some_and(|(top, _)| y >= top);
                let is_missed = y > to + 0.01 || from > y + SAG || aside > wide - RIM;
                let is_left = wait > 0. && y <= dropped + 0.5;
                if !is_lower && !is_missed && !is_left {
                    best = Some((y, fir.number));
                }
            }
        }
        let Some((y, number)) = best else { return };
        let stand = Vec2::new(x, y - half.y() - 0.01);
        let is_far = (stand.y() - moved.position.y()).abs() > 0.001;
        if is_far && space.blocked_from(Walker::Hero, stand - half, self.size()) {
            return;
        }
        moved.position = stand;
        (moved.hit_y, moved.on_ground) = (true, true);
        self.shape.perch.bough = Some(number);
    }
}
