//! О чём позвать котика, если он сейчас уйдёт (scripts/core/call_deeds.gd): какие черви встанут и какие цветы
//! раскроются без него.

use super::{AWAY_MAX_DAYS, DAY_LENGTH};
use crate::{
    calls::{Deed, Event},
    world::{worm::Lack, GameWorld, Work},
};
use alloc::{format, vec::Vec};

impl GameWorld {
    /// Дела, которые кончатся без котика. Мир проживает весь отдых на своей копии, поэтому зовём ровно о том, что
    /// потом скажет карточка «С возвращением!».
    ///
    /// Червь, который принёс, сколько просили, отдыхает, как ему велели: о нём молчит и карточка. Черви и ростки
    /// гостей — их дела.
    pub fn deeds_ahead(&self) -> Vec<Deed> {
        let is_mine = |&i: &usize| self.owner(i).is_none_or(|owner| owner == self.uid);
        let homes: Vec<_> = self.worm_homes().into_iter().filter(is_mine).collect();
        let buds: Vec<_> = self.closed_buds().filter(is_mine).collect();
        if homes.is_empty() && buds.is_empty() {
            return Vec::new();
        }
        let Some(mut later) = Self::from_snapshot(&self.snapshot()) else {
            return Vec::new();
        };
        let longest = f64::from(AWAY_MAX_DAYS) * DAY_LENGTH;
        if later.come_back(longest, false).is_none() {
            return Vec::new();
        }
        let key = |event: Event, i: usize, count: i64| {
            let cell = self.buildings[i].cell;
            format!("{}:{}:{}:{count}", event.key(), cell.x, cell.y)
        };
        let worms = homes.into_iter().filter_map(|i| {
            let before = self.burrow(i)?.worm.as_ref()?;
            let after = later.burrow(i)?.worm.as_ref()?;
            let event = match after.lack.filter(|_| !after.is_away())? {
                Lack::Food => Event::Treats,
                Lack::Room => Event::Full,
                _ => return None,
            };
            let trips = after.trips - before.trips;
            (trips > 0).then(|| Deed {
                event,
                key: key(event, i, after.trips),
                who: after.nick(),
                trips,
            })
        });
        let blooms = buds
            .into_iter()
            .filter_map(|i| match &later.buildings[i].work {
                Work::Bud(bud) if bud.bloom != 0 => Some(Deed {
                    event: Event::Bloom,
                    key: key(Event::Bloom, i, bud.harvests),
                    who: "",
                    trips: 0,
                }),
                _ => None,
            });
        worms.chain(blooms).collect()
    }
}
