//! Лазутчик соседа по ярмарке: крадётся к копилке, возится у неё и уходит. Героя он не ищет и не бьёт. Когда
//! ему красть и когда бежать, решает книга заданий (`fair/spy.rs`), а здесь — как он ходит (`_decide_spy` из
//! scripts/entities/phantom.gd).

use super::{middle, Mood, Phantom};
use crate::{
    catalog::balance::SHADE_LOOT_SHY,
    math::Vec2,
    night::Shadow,
    rng::Rng,
    state::State,
    world::{fair::Bot, GameWorld},
    worldgen::Cell,
};

/// У копилки он стоит и возится, а не дрожит вокруг середины клетки.
const STANDS: f64 = 12.0;

#[derive(Clone, Copy, Debug, State)]
pub(super) struct Sneak {
    whose: Bot,
    /// К какой копилке крадётся. `None` — её уже сняли.
    bank: Option<Cell>,
    /// Уже уходит.
    leaves: bool,
    /// Насколько он ещё виден: пойманный и ушедший тают.
    haze: f64,
}

impl Phantom {
    /// Лазутчик выходит в этой точке. Он не из ночной стаи, и номер ему дают отдельно.
    pub(in crate::world) fn spy(
        whose: Bot,
        at: Vec2,
        bank: Cell,
        number: i64,
        dice: &mut Rng,
    ) -> Self {
        let mut shade = Self::new(Shadow::Shade, at, 0, dice);
        shade.number = number;
        shade.sneak = Some(Sneak {
            whose,
            bank: Some(bank),
            leaves: false,
            haze: 1.0,
        });
        shade
    }

    /// Чей это лазутчик. `None` — обычная тень.
    pub fn spies_for(&self) -> Option<Bot> {
        self.sneak.map(|sneak| sneak.whose)
    }

    pub fn is_spy(&self) -> bool {
        self.sneak.is_some()
    }

    /// Насколько он виден: единица — целиком.
    pub fn haze(&self) -> f64 {
        self.sneak.map_or(1.0, |sneak| sneak.haze)
    }

    pub(in crate::world) fn melt(&mut self, haze: f64) {
        if let Some(sneak) = &mut self.sneak {
            sneak.haze = haze.clamp(0.0, 1.0);
        }
    }

    /// Пора уходить, с рыбкой в лапах или без неё.
    pub(in crate::world) fn slip_away(&mut self, fish: i32) {
        self.catch.fish = fish;
        if let Some(sneak) = &mut self.sneak {
            sneak.leaves = true;
        }
    }

    /// Копилку, к которой он крался, сняли.
    pub(super) fn lose_bank(&mut self, gone: &[Cell]) {
        if let Some(sneak) = &mut self.sneak {
            sneak.bank = sneak.bank.filter(|bank| !gone.contains(bank));
        }
    }

    /// К копилке, а потом прочь: от котика, если он рядом, иначе от копилки.
    pub(super) fn creep(&mut self, world: &GameWorld, gap: f64) -> Mood {
        let Some(Sneak { bank, leaves, .. }) = self.sneak else {
            return Mood::Roam;
        };
        if let Some(bank) = bank.filter(|_| !leaves) {
            self.prey = Some(bank);
            return Mood::Chase;
        }
        self.prey = None;
        if gap < SHADE_LOOT_SHY {
            self.fear.from = Some(world.hero.position);
        } else if self.fear.from.is_none() {
            self.fear.from = bank.map(middle);
        }
        Mood::Flee
    }

    pub(super) fn is_at_bank(&self) -> bool {
        let bank = self
            .prey
            .filter(|_| self.is_spy() && self.mood == Mood::Chase);
        bank.is_some_and(|bank| self.position.distance_to(middle(bank)) < STANDS)
    }

    /// Налётчик и лазутчик ниже обычной тени: проходят в дверь в одну клетку. Тени друг с другом и с ниндзя
    /// их не касаются, а далеко от котика они не растворяются.
    pub(in crate::world) fn is_small(&self) -> bool {
        self.is_raider() || self.is_spy()
    }
}
