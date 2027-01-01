//! Передышка: постояв у героя или у базы, тень отходит и только потом возвращается. Иначе она
//! стояла бы там всю ночь. Уводят её и волна директора, и общий выдох.

use super::{middle, spot, Others, Phantom, STEP};
use crate::{
    catalog::Machine as Kind, math::Vec2, night::Shadow, state::State, world::GameWorld,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Ближе стольких пикселей к герою или к постройке базы — касание.
pub(crate) const RING: f64 = 112.0;
/// На столько тень старается отойти.
pub(super) const AWAY: f64 = 200.0;
/// Отходит заново, если постройка, от которой она бежит, уже другая.
const ANCHOR_SHIFT: f64 = 32.0;
/// Постройки базы тень собирает раз в полсекунды.
const BASE_PERIOD: f64 = 0.5;
/// Дороги нет дольше стольких секунд — застряла. После паузы она выйдет в другом месте.
const STUCK: f64 = 3.0;
const STUCK_PAUSE: f64 = 2.0;
/// Столько раз за ночь одна тень выходит заново.
const REBIRTHS: u32 = 3;
/// Столько секунд вышедшая заново идёт к герою сквозь свет.
const REBORN_SEEK: f64 = 30.0;

/// База, у которой стоят тени: её строит только игрок.
const BASE: [Kind; 7] = [
    Kind::Burner,
    Kind::Pharos,
    Kind::Accumulator,
    Kind::Mixer,
    Kind::Mirror,
    Kind::Prism,
    Kind::SporeBed,
];

/// Сколько тень стоит, сколько отходит — не меньше и не больше — и сколько потом ждёт.
struct Pace {
    hold: f64,
    rest: f64,
    most: f64,
    pause: f64,
}

/// Одиночка, пара и стая дышат по-разному.
fn pace(mates: usize) -> Pace {
    let [hold, rest, most, pause] = match mates {
        0 | 1 => [10.0, 8.0, 12.0, 0.0],
        2 => [14.0, 8.0, 8.0, 6.0],
        _ => [10.0, 12.0, 12.0, 2.0],
    };
    Pace {
        hold,
        rest,
        most,
        pause,
    }
}

#[derive(Clone, Debug, Default, State)]
pub(super) struct Breath {
    /// Сколько секунд подряд стоит в кольце.
    pub touch: f64,
    /// Отходит, и столько секунд ещё осталось из `most`. Раньше `rest` она не вернётся.
    out: bool,
    left: f64,
    rest: f64,
    most: f64,
    /// Уже отошла на `AWAY`.
    gone: bool,
    /// После отхода новая стоянка столько секунд не считается.
    pub pause: f64,
    /// Сколько теней было в кольце, когда эта вошла. 0 — ещё не вошла.
    mates: usize,
    base: Vec<Cell>,
    base_wait: f64,
    stuck: f64,
    stuck_pause: f64,
    rebirths: u32,
    reborn_at: Option<Cell>,
}

impl Breath {
    pub fn left(&self) -> f64 {
        self.left
    }
}

impl Phantom {
    /// Стоянка, отход и пауза. Заодно тень, вставшая без дороги, выходит заново.
    pub(super) fn breathe(&mut self, world: &mut GameWorld, others: &mut Others) {
        self.count_touch(world, others);
        if self.breath.stuck_pause <= 0.0 {
            self.notice_stuck(world);
            return;
        }
        self.breath.stuck_pause = (self.breath.stuck_pause - STEP).max(0.0);
        if self.breath.stuck_pause <= 0.0 {
            self.be_reborn(world);
        }
    }

    fn count_touch(&mut self, world: &GameWorld, others: &mut Others) {
        if self.breath.out {
            self.step_back(world);
            return;
        }
        if self.breath.pause > 0.0 {
            self.breath.pause = (self.breath.pause - STEP).max(0.0);
            self.breath.touch = 0.0;
            if self.breath.pause <= 0.0 {
                self.breath.mates = 0;
            }
            return;
        }
        // С рыбками она не давит, а убегает: отход увёл бы её к вентиляции, хоть сквозь пруд.
        if self.catch.fish > 0 || self.touch_gap(world) > RING {
            self.breath.touch = 0.0;
            self.breath.mates = 0;
            return;
        }
        if self.breath.touch <= 0.0 {
            self.breath.mates = self.count_mates(world, others);
        }
        self.breath.touch += STEP;
        let Pace {
            hold, rest, most, ..
        } = pace(self.breath.mates);
        if self.breath.touch >= hold {
            self.exhale(world, rest, most);
        }
    }

    fn step_back(&mut self, world: &GameWorld) {
        self.breath.touch = 0.0;
        self.breath.gone |= self.touch_gap(world) >= AWAY;
        let breath = &mut self.breath;
        breath.left = (breath.left - STEP).max(0.0);
        let rested = breath.most - breath.left >= breath.rest && breath.gone;
        if breath.left > 0.0 && !rested {
            let (left, anchor) = (breath.left, self.anchor(world));
            let fear = &self.fear;
            let moved = |from: Vec2| from.distance_to(anchor) > ANCHOR_SHIFT;
            if !fear.wave || fear.from.is_none_or(moved) || fear.left < left {
                self.retreat(left, anchor);
            }
            return;
        }
        breath.left = 0.0;
        breath.gone = false;
        breath.out = false;
        // Общий выдох свою паузу уже назначил.
        if breath.pause <= 0.0 {
            breath.pause = pace(breath.mates).pause;
        }
        if breath.pause <= 0.0 {
            breath.mates = 0;
        }
    }

    fn exhale(&mut self, world: &GameWorld, rest: f64, most: f64) {
        let breath = &mut self.breath;
        breath.touch = 0.0;
        breath.out = true;
        breath.gone = false;
        (breath.rest, breath.most, breath.left) = (rest, most, most);
        let anchor = self.anchor(world);
        self.retreat(most, anchor);
    }

    /// Общий выдох ночи: сколько отходить и сколько потом ждать, решает директор.
    pub(in crate::world) fn exhale_together(
        &mut self,
        world: &GameWorld,
        others: &mut Others,
        rest: f64,
        pause: f64,
    ) {
        if self.breath.out {
            return;
        }
        if self.breath.mates == 0 {
            self.breath.mates = self.count_mates(world, others);
        }
        self.breath.pause = pause;
        self.exhale(world, rest, rest);
    }

    /// Ждёт после общего выдоха.
    pub(in crate::world) fn is_resting(&self) -> bool {
        self.breath.pause > 0.0
    }

    /// Сколько тень ещё простоит в этой компании.
    pub(super) fn patience(&mut self, world: &GameWorld, others: &mut Others) -> f64 {
        let mates = match self.breath.mates {
            0 => self.count_mates(world, others),
            mates => mates,
        };
        pace(mates).hold
    }

    /// Сколько теней сейчас в кольце вместе с этой. Тень налёта и лазутчик не в счёт.
    fn count_mates(&mut self, world: &GameWorld, others: &mut Others) -> usize {
        let mut near = usize::from(self.touch_gap(world) <= RING);
        for other in others.iter_mut().flat_map(|part| part.iter_mut()) {
            let counts = other.alive && !other.is_small();
            near += usize::from(counts && other.touch_gap(world) <= RING);
        }
        near.max(1)
    }

    /// Сколько пикселей до героя или до ближней постройки базы.
    pub(in crate::world) fn touch_gap(&mut self, world: &GameWorld) -> f64 {
        self.gather_base(world);
        let hero = self.position.distance_to(self.quarry(world).position);
        let base = self.breath.base.iter();
        base.map(|&cell| self.position.distance_to(middle(cell)))
            .fold(hero, f64::min)
    }

    /// Место героя или ближней постройки базы: от него тень и отходит.
    pub(super) fn anchor(&mut self, world: &GameWorld) -> Vec2 {
        self.gather_base(world);
        let mut best = self.quarry(world).position;
        let mut near = self.position.distance_to(best);
        for &cell in &self.breath.base {
            let gap = self.position.distance_to(middle(cell));
            if gap < near {
                (near, best) = (gap, middle(cell));
            }
        }
        best
    }

    fn gather_base(&mut self, world: &GameWorld) {
        let breath = &mut self.breath;
        breath.base_wait -= STEP;
        if breath.base_wait > 0.0 {
            return;
        }
        breath.base_wait = BASE_PERIOD;
        breath.base.clear();
        breath.base.extend(world.base_cells());
    }

    /// Постройки больше нет.
    pub(in crate::world) fn forget(&mut self, gone: &[Cell]) {
        self.breath.base.retain(|cell| !gone.contains(cell));
        self.prey = self.prey.filter(|cell| !gone.contains(cell));
        self.catch.pail = self.catch.pail.filter(|cell| !gone.contains(cell));
        self.lose_bank(gone);
    }

    fn notice_stuck(&mut self, world: &GameWorld) {
        if matches!(self.kind, Shadow::Swarm | Shadow::Burrower) {
            return;
        }
        let breath = &mut self.breath;
        if breath.rebirths >= REBIRTHS || !world.night.can_be_reborn(self.kind) {
            return;
        }
        let waits = self.fear.left > 0.0 || breath.out;
        if waits || !self.route.is_stuck() {
            breath.stuck = 0.0;
            return;
        }
        breath.stuck += STEP;
        if breath.stuck > STUCK {
            breath.stuck = 0.0;
            breath.stuck_pause = STUCK_PAUSE;
            self.route.clear();
        }
    }

    /// Выйти в другом месте, откуда есть дорога.
    fn be_reborn(&mut self, world: &mut GameWorld) {
        if self.breath.rebirths >= REBIRTHS || !world.night.can_be_reborn(self.kind) {
            return;
        }
        let anchor = self.anchor(world);
        let Some(cell) = world.rebirth_cell(self, anchor, self.breath.reborn_at) else {
            return;
        };
        let at = middle(cell).offset(0.0, 5.0);
        self.position = at;
        self.birth = at;
        self.velocity = Vec2::default();
        self.route.reset();
        self.breath.stuck = 0.0;
        self.prey = None;
        self.breath.reborn_at = Some(cell);
        self.breath.rebirths += 1;
        if world.hero.quiet == 0 {
            self.call(REBORN_SEEK, world.hero.position, true);
        }
        world.night.note_rebirth(self.kind);
        world.omens.push(super::Omen::Reborn {
            kind: self.kind,
            at,
        });
        debug_assert_eq!(spot(at), cell);
    }
}

impl GameWorld {
    /// Клетки построек, у которых тени стоят, как у героя.
    pub(in crate::world) fn base_cells(&self) -> impl Iterator<Item = Cell> + '_ {
        let base = self.buildings.iter();
        base.filter(|building| BASE.contains(&building.kind))
            .map(|building| building.cell)
    }
}
