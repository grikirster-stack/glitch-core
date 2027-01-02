//! Куда котолёт летает из дома (engine/src/world/voyage/visit.rs): «Наши миры» и кто в них сейчас. Где эти миры, игра помнит в своей
//! папке. А спрашивает их, только пока открыта доска или котик в кабине, и только у того, кто прочитал «Прежде чем играть по сети».
use super::lobby::Worlds;
use mur_glitch_core::world::Sister;
use std::path::Path;

/// Так часто спрашиваем, в миллисекундах.
const ASK: u32 = 20_000;

/// «Наши миры», какими игра их помнит. Сети это не касается.
pub(crate) fn known(folder: &Path) -> Vec<Sister> {
    Worlds::quiet(folder).sisters()
}

#[derive(Default)]
pub(crate) struct Visits {
    asking: Option<Worlds>,
    wait: u32,
    remainder: u32,
}

impl Visits {
    /// В проверках мир живёт в эфире, а не в сети: игра никого не спрашивает.
    #[cfg(test)]
    pub fn hush(&mut self) {
        self.wait = u32::MAX;
    }

    /// В игре прошло столько миллисекунд. `Some` — вот что известно о мирах сейчас: кто ещё не ответил, у того двери открыты.
    pub fn advance(&mut self, ms: u32, folder: &Path) -> Option<Vec<Sister>> {
        let ms = ms.min(250);
        self.wait = self.wait.saturating_sub(ms);
        if self.asking.is_none() && self.wait == 0 {
            self.wait = ASK;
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
}
