//! Пост сторожа (scripts/machines/work_guard.gd): фонарь на столбе с колокольчиком. Днём сторож спит,
//! а ночью ходит вдоль поста с фонарём и звонит: тени рядом разбегаются, воровка бросает рыбок. Между
//! звонами они успевают подойти, поэтому стен и маяка пост не заменяет. Пока сторож на дежурстве,
//! фонарь на столбе горит.

use super::{Duty, GameWorld, Job, Workplace, STEP};
use crate::{
    body::{center, TILE},
    catalog::balance::{GUARD_EVERY, GUARD_FLEE, GUARD_LIGHT, GUARD_RADIUS, GUARD_WALK},
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    sound::Sound,
    state::State,
    world::{Cell, Work},
};

/// Столько секунд круг звона расходится до края поста.
pub const RING: f64 = 0.7;

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Guard {
    /// Последний обход — влево. Следующий — в другую сторону.
    goes_left: bool,
    /// Сколько секунд ещё виден круг звона.
    pub ring: f64,
    has_rung: bool,
    /// Свет фонаря на столбе.
    pub(in crate::world) light: Option<LightId>,
}

impl Guard {
    pub(super) fn numbers(&self) -> [i64; 4] {
        [
            self.goes_left.into(),
            self.ring.to_bits() as i64,
            self.has_rung.into(),
            self.light.is_some().into(),
        ]
    }
}

impl Workplace {
    /// Сторож на дежурстве: ночь, и рыбка за смену уплачена.
    pub fn is_on_duty(&self) -> bool {
        let works = self.duty == Duty::Works || self.duty == Duty::Idle && self.why.is_none();
        self.worker.is_some() && works
    }
}

impl GameWorld {
    pub(super) fn go_patrolling(&mut self, i: usize) {
        let Job::Guard(guard) = &mut self.place_mut(i).job else {
            return;
        };
        guard.goes_left = !guard.goes_left;
        let ahead = if guard.goes_left { -1 } else { 1 };
        self.set_out(i, (ahead * GUARD_WALK, 0));
        self.leave(i, GUARD_EVERY);
    }

    /// Середина обхода: звон. Слышно его, только если было кого гнать.
    pub(super) fn ring_bell(&mut self, i: usize) {
        let Cell { x, y } = self.buildings[i].cell;
        let radius = f64::from(GUARD_RADIUS) * TILE;
        let count = self.scare(center((x, y)), radius, GUARD_FLEE);
        if count > 0 {
            self.count_moved(i, count);
            self.hear_place(i, Sound::Coin, -10., 1.7);
        }
    }

    /// Фонарь на столбе и круг звона.
    pub(super) fn tend_lantern(&mut self, i: usize) {
        let building = &mut self.buildings[i];
        let Work::Place(place) = &mut building.work else {
            return;
        };
        let is_lit = place.is_on_duty();
        let rings = place.duty == Duty::Works && building.progress >= 0.5;
        let Job::Guard(guard) = &mut place.job else {
            return;
        };
        if is_lit && guard.light.is_none() {
            let Cell { x, y } = building.cell;
            let radius = RADIUS + RADIUS_PER_POWER * GUARD_LIGHT;
            let lantern = Light::in_cell(x, y, radius, GUARD_LIGHT);
            guard.light = Some(self.lights.add(lantern));
        } else if !is_lit {
            if let Some(light) = guard.light.take() {
                self.lights.remove(light);
            }
        }
        guard.ring = (guard.ring - STEP).max(0.);
        if rings && !guard.has_rung {
            guard.ring = RING;
        }
        guard.has_rung = rings;
    }
}
