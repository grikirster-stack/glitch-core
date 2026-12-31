//! Край, который сломался, поднимают заново (docs/adr/0041-rust-net.md, «Один край не роняет остальные»). В игре нашлась ошибка,
//! ход оборвался на середине, и верить такому миру больше нельзя. Землю берём из последней записи, а котиков — такими, какие они
//! сейчас: где стояли и что несли, пропасть не должно. Поэтому последние минуты забывает край, а не котик.

use super::super::GameWorld;
use crate::legacy_save::{Error, LegacySave};
use alloc::vec::Vec;

impl GameWorld {
    /// Запись мира, который сломался. Ломается обычно то, что мир держит только на ходу: гул вентиляций, дороги теней, новости
    /// шага. В записи этого нет, и мир из неё поднимается целым.
    pub fn salvage(&mut self) -> LegacySave {
        self.share_turn();
        LegacySave { data: self.save() }
    }

    /// Этот край из его записи вместе со всеми, кто в нём играет, по тем же местам. `None` — открыли его уже после записи: он
    /// строится заново. `keeps_cats` — котиков берём отсюда. Иначе и они такие, какими их записали: вдруг дело было в ком-то
    /// из них.
    pub fn mended(&mut self, save: Option<LegacySave>, keeps_cats: bool) -> Result<Self, Error> {
        let mut land = self.open_saved(self.harbour(), save)?;
        land.is_universe = self.is_universe;
        land.talk = self.talk.clone();
        land.sisters.clone_from(&self.sisters);
        // Остальные края той же игры лежат в файле, а живут сами по себе.
        land.take_parks();
        let seats: Vec<i64> = self.guest_uids().collect();
        for uid in seats {
            let Some(who) = self.seat_of(uid) else {
                continue;
            };
            if keeps_cats {
                let cat = self.as_cat(who, |world| {
                    world.close_bag();
                    world.leave_room();
                    world.copy_cat()
                });
                land.land_cat(uid, &cat);
            } else {
                let guest = self.as_cat(who, |world| world.guest());
                land.join(guest);
            }
        }
        land.share_turn();
        land.keep_rocket(self);
        Ok(land)
    }

    /// Гости по местам: номера их профилей.
    pub fn guest_uids(&self) -> impl Iterator<Item = i64> + '_ {
        let seats = (0..self.players()).map(|who| self.uid_of(who));
        seats.filter(|&uid| uid != 0)
    }
}
