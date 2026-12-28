//! Тень-воровка (docs/workers.md § 8). Ночью копилка с рыбками манит её, как горелка: тень вытаскивает по
//! рыбке, сколько унесёт, и убегает от котика с добычей. Прогнали или рассеяли — бросает.

use super::{Mood, Phantom, STEP};
use crate::{
    catalog::balance::{SHADE_DRAIN_PERIOD, SHADE_FISH_CARRY, SHADE_LOOT_SHY},
    math::Vec2,
    state::State,
    world::GameWorld,
    worldgen::Cell,
};

/// Рыбки в лапах.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(in crate::world) struct Catch {
    pub fish: i32,
    /// Из какой копилки. `None` — её уже сняли.
    pub pail: Option<Cell>,
    /// Чьи они.
    pub owner: Option<i64>,
}

impl Phantom {
    /// Сколько рыбок несёт.
    pub fn stolen(&self) -> i32 {
        self.catch.fish
    }

    /// Лапы ещё не полны.
    pub(super) fn has_grip(&self) -> bool {
        self.catch.fish < SHADE_FISH_CARRY
    }

    /// Стоит у копилки и вытаскивает по рыбке. Набрала или брать больше нечего — отходит.
    pub(super) fn rob(&mut self, world: &mut GameWorld, pail: usize) {
        self.work.drain -= STEP;
        if self.work.drain <= 0.0 {
            self.work.drain = SHADE_DRAIN_PERIOD;
            if world.rob_pail(pail) {
                self.catch = Catch {
                    fish: self.catch.fish + 1,
                    pail: Some(world.buildings[pail].cell),
                    owner: world.pail(pail).and_then(|pail| pail.owner),
                };
            }
        }
        if !self.has_grip() || !world.can_rob(pail) {
            self.prey = None;
        }
    }

    /// С рыбками в лапах на героя не охотится: он близко — убегает, далеко — бродит.
    pub(super) fn sneak(&mut self, world: &GameWorld, gap: f64) -> Mood {
        if gap < SHADE_LOOT_SHY {
            self.fear.from = Some(world.hero.position);
            Mood::Flee
        } else {
            Mood::Roam
        }
    }

    /// Гуляет с добычей посуху: у пруда и у ямы без выхода поворачивает.
    pub(super) fn keep_dry(&mut self, world: &GameWorld, way: Vec2) -> Vec2 {
        let walks = self.mood == Mood::Roam && self.catch.fish > 0 && way.x().abs() > 0.01;
        if !walks || world.runway(self.foot(world), super::sign(way.x()), self.tall()) > 0 {
            return way;
        }
        self.wander = self.wander.min(0.3);
        Vec2::default()
    }

    /// Бросить рыбок: её прогнали или рассеяли. Лазутчика этим ловят.
    pub(in crate::world) fn drop_fish(&mut self, world: &mut GameWorld) {
        if self.is_spy() {
            let from = self.quarry(world).position;
            return world.catch_spy(self, from);
        }
        let catch = core::mem::take(&mut self.catch);
        if catch.fish > 0 {
            world.give_back(catch);
        }
    }
}
