//! Чем занимаются разные тени: рой грызёт горелки, тень гасит топки, копатель роет породу.

use super::{middle, sign, Mood, Phantom, BODY, STEP};
use crate::{
    body::{cell_of, TILE},
    catalog::{
        balance::{
            BURROWER_DIG_MAX_HARD, BURROWER_DIG_PERIOD, MACHINE_HIT_PERIOD, SHADE_DRAIN_PERIOD,
            SHADE_SEEK_PX, SWARM_SEEK_PX,
        },
        Tile,
    },
    math::Vec2,
    night::Shadow,
    rng::Rng,
    state::State,
    world::{GameWorld, Omen},
    worldgen::Cell,
};

/// Постройку-добычу ищут раз в полсекунды.
const SEEK_PERIOD: f64 = 0.5;
/// С такого расстояния тень достаёт постройку.
const REACH: f64 = 20.0;
/// Рой жужжит через случайное время от и до.
const BUZZ: (f32, f32) = (1.2, 2.4);

/// Через сколько секунд тень снова сделает своё дело.
#[derive(Clone, Copy, Debug, State)]
pub(super) struct Work {
    seek: f64,
    hit: f64,
    pub drain: f64,
    dig: f64,
    buzz: f64,
}

impl Work {
    pub fn new(dice: &mut Rng) -> Self {
        Self {
            seek: 0.0,
            hit: 0.0,
            drain: SHADE_DRAIN_PERIOD,
            dig: 0.0,
            buzz: dice.between(0.0, BUZZ.1),
        }
    }
}

impl Phantom {
    /// Нашлась ли постройка, ради которой рой и тень забывают о герое. Пурпурный маяк зовёт их
    /// раньше горелок.
    pub(super) fn finds_prey(&mut self, world: &GameWorld) -> bool {
        let radius = match self.kind {
            Shadow::Swarm => SWARM_SEEK_PX,
            Shadow::Shade => SHADE_SEEK_PX,
            _ => return false,
        };
        if let Some(lure) = world.lure_at(self.position) {
            self.prey = Some(lure);
            return true;
        }
        self.work.seek -= STEP;
        if self.work.seek <= 0.0 {
            self.work.seek = SEEK_PERIOD;
            let robs = self.kind == Shadow::Shade && self.has_grip();
            self.prey = world.prey_near(self.position, radius, robs);
        }
        self.prey.is_some()
    }

    /// Дело после хода.
    pub(super) fn toil(&mut self, world: &mut GameWorld) {
        match self.kind {
            Shadow::Swarm => {
                self.work.buzz -= STEP;
                if self.work.buzz <= 0.0 && self.mood == Mood::Chase {
                    let dice = &mut world.threat.dice;
                    self.work.buzz = dice.between(BUZZ.0, BUZZ.1);
                    world.omens.push(Omen::Buzz {
                        at: self.position,
                        pitch: dice.between(0.92, 1.08),
                    });
                }
                self.strike_prey(world);
            }
            // Что делать у копилки лазутчику, решает книга заданий.
            Shadow::Shade if self.is_spy() => {}
            Shadow::Shade => self.drain(world),
            Shadow::Burrower if self.mood == Mood::Chase => self.dig(world),
            _ => {}
        }
    }

    /// Тень гасит горелку и съедает из неё по одной единице топлива. Маяк не осушить, его она бьёт.
    fn drain(&mut self, world: &mut GameWorld) {
        let Some(prey) = self.prey else { return };
        if self.position.distance_to(middle(prey)) > REACH + 8.0 {
            self.work.drain = SHADE_DRAIN_PERIOD;
            return;
        }
        let pail = world.building_at(prey);
        if let Some(pail) = pail.filter(|&i| world.pail(i).is_some()) {
            return self.rob(world, pail);
        } else if !world.is_burning(prey) {
            self.strike_prey(world);
            return;
        }
        self.work.drain -= STEP;
        if self.work.drain <= 0.0 {
            self.work.drain = SHADE_DRAIN_PERIOD;
            world.snuff(prey);
        }
    }

    fn strike_prey(&mut self, world: &mut GameWorld) {
        let Some(prey) = self.prey else { return };
        if self.position.distance_to(middle(prey)) > REACH {
            return;
        }
        self.work.hit -= STEP;
        if self.work.hit <= 0.0 {
            self.work.hit = MACHINE_HIT_PERIOD;
            world.maul(prey, self.kind.spec().dmg);
        }
    }

    /// Копатель роет, когда идти некуда: клетку перед собой, над собой или под собой.
    fn dig(&mut self, world: &mut GameWorld) {
        self.work.dig -= STEP;
        if self.work.dig > 0.0 {
            return;
        }
        let ahead = self.goal - self.position;
        let walks = !self.route.lost && !self.blocked && !self.route.is_slow();
        if ahead.length() < 18.0 || walks && !self.route.is_done() {
            return;
        }
        let half = BODY.y() * 0.5 - 2.0;
        let (x, _) = cell_of(self.position);
        let (_, foot) = cell_of(self.position.offset(0.0, half));
        let (_, head) = cell_of(self.position - Vec2::new(0.0, half));
        let aside = ahead.x().abs() >= ahead.y().abs() * 0.7;
        let front = x + sign(ahead.x());
        let depth = if ahead.y() > TILE * 0.5 {
            Some(foot + 1)
        } else if ahead.y() < -TILE * 0.5 {
            Some(head - 1)
        } else {
            None
        };
        let front = [foot, head].map(|y| aside.then_some((front, y)));
        let around = front.into_iter().chain([depth.map(|y| (x, y))]);
        let space = world.space();
        let soft = around.flatten().find(|&(x, y)| {
            let def = space.def(x, y);
            def.solid && def.dig && def.hard <= BURROWER_DIG_MAX_HARD
        });
        let Some((x, y)) = soft else {
            self.work.dig = BURROWER_DIG_PERIOD * 0.5;
            return;
        };
        let tile = space.tile(x, y);
        world.set_tile(x, y, Tile::AIR.0);
        world.omens.push(Omen::Dug {
            cell: Cell { x, y },
            tile,
        });
        self.work.dig = BURROWER_DIG_PERIOD;
        self.route.lost = false;
        self.route.wait = 0.0;
    }
}
