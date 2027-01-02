//! Куда котолёт летает из дома (engine/src/world/voyage/visit.rs): «Наши миры», кто в них сейчас и что там нового. Где эти миры, игра
//! помнит в своей папке. Спрашивает она их, пока открыта доска или котик в кабине, а изредка и сама: не пришла ли
//! [открытка](crate::scene) от соседа. И только у того, кто прочитал «Прежде чем играть по сети».
use super::lobby::Worlds;
use mur_glitch_core::world::Sister;
use std::path::Path;

/// Так часто спрашиваем, пока смотрят на доску, в миллисекундах.
const ASK: u32 = 20_000;
/// А так часто — сами: первый раз, когда котик освоился дома, и потом.
const FIRST: u32 = 40_000;
const LOOK: u32 = 10 * 60_000;

/// «Наши миры», какими игра их помнит. Сети это не касается.
pub(crate) fn known(folder: &Path) -> Vec<Sister> {
    Worlds::quiet(folder).sisters()
}

pub(crate) struct Visits {
    asking: Option<Worlds>,
    /// Сколько ждать следующего вопроса у доски и вдали от неё.
    near: u32,
    far: u32,
    remainder: u32,
    /// За этот вопрос открытка уже пришла: по одной за раз.
    has_card: bool,
}

impl Default for Visits {
    fn default() -> Self {
        Self {
            asking: None,
            near: 0,
            far: FIRST,
            remainder: 0,
            has_card: false,
        }
    }
}

impl Visits {
    /// В проверках мир живёт в эфире, а не в сети: игра никого не спрашивает.
    #[cfg(test)]
    pub fn hush(&mut self) {
        (self.near, self.far) = (u32::MAX, u32::MAX);
    }

    /// В игре прошло столько миллисекунд. `is_near` — на миры сейчас смотрят. `Some` — вот что о них известно: кто ещё не ответил, у
    /// того двери открыты.
    pub fn advance(&mut self, ms: u32, is_near: bool, folder: &Path) -> Option<Vec<Sister>> {
        let ms = ms.min(250);
        self.near = self.near.saturating_sub(ms);
        self.far = self.far.saturating_sub(ms);
        let wait = if is_near { self.near } else { self.far };
        if self.asking.is_none() && wait == 0 {
            (self.near, self.far) = (ASK, LOOK);
            self.has_card = false;
            self.asking = Some(Worlds::open(Some(folder), Vec::new()));
        }
        let worlds = self.asking.as_mut()?;
        self.remainder += ms * 60;
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            worlds.step(None);
        }
        let sisters = worlds.sisters();
        if worlds.busy().is_some() {
            self.asking = None;
        }
        Some(sisters)
    }

    /// Можно ли принести открытку. Второй раз за тот же вопрос — нет.
    pub fn brings_card(&mut self) -> bool {
        !std::mem::replace(&mut self.has_card, true)
    }
}
