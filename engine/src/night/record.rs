//! Ночь в файле мира (`Threat.save_state` и `load_state`).
//!
//! Теней поштучно файл не помнит. Те, что в мире, и те, что вот-вот выйдут, возвращаются в начало
//! состава и после загрузки выходят заново: от ночи не спрятаться, но и двойной она не станет. Тень
//! налёта сюда не попадает, о ней пишет сам налёт.

use super::{Night, Shadow};
use crate::{godot::Variant, rng::Rng};
use alloc::collections::BTreeSet;

impl Night {
    /// Состояния генератора в файле может не быть, тогда ночь начнёт с `seed`.
    pub(crate) fn read(saved: &Variant, seed: i64) -> Self {
        let mut night = Self::new(seed);
        night.active = saved.flag("active", false);
        night.day = saved.int("night_day", 0) as i32;
        night.budget = saved.float("budget", 0.0);
        let roster = saved.list("roster").iter().filter_map(Variant::as_str);
        night.roster = roster.filter_map(Shadow::from_id).collect();
        night.spawn_timer = saved.float("spawn_timer", 0.0);
        night.recalled = saved.float("wave_pause", 0.0);
        night.retreat_due = night.recalled > 0.0;
        night.relay_seen = saved.flag("relay_seen", false);
        night.packs = saved.int("pack_seq", 0) as u32;
        if let Some(state) = saved.get("rng_state").and_then(Variant::as_int) {
            night.rng = Rng::resume(state);
        }
        night
    }

    /// Прежние файлы держали тень налёта в общем составе. `true` — эхо там нашлось и вычеркнуто.
    pub(crate) fn strike_echo(&mut self) -> bool {
        let place = self.roster.iter().position(|&kind| kind == Shadow::Echo);
        place.and_then(|place| self.roster.remove(place)).is_some()
    }

    /// `alive` — тени в мире и номера их стай. Стая возвращается в состав одной строкой.
    pub(crate) fn save(&self, file: &mut Variant, alive: impl Iterator<Item = (Shadow, u32)>) {
        let mut packs = BTreeSet::new();
        let alive = alive.filter(|&(_, pack)| pack == 0 || packs.insert(pack));
        let waiting = self.pending.iter().filter(|exit| !exit.raid);
        let waiting = waiting.map(|exit| exit.kind);
        let roster = alive.map(|(kind, _)| kind).chain(waiting);
        let roster = roster.chain(self.roster.iter().copied()).map(Shadow::id);
        file.set("active", self.active);
        file.set("night_day", self.day);
        file.set("budget", self.budget);
        file.set("roster", roster.collect::<Variant>());
        file.set("spawn_timer", self.spawn_timer);
        file.set("wave_pause", self.recalled);
        file.set("relay_seen", self.relay_seen);
        file.set("pack_seq", self.packs);
        file.set("rng_state", self.rng.state());
    }
}
