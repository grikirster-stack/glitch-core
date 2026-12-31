//! Друзья хозяйства (`NetLapse.friends`). Хозяин сам выбирает, с кем его делит: друг берёт из его сундуков,
//! настраивает его ящики и снимает его постройки, а хозяйство и без хозяина кладёт в сундуки друга. Делят в одну
//! сторону: открыть ли в ответ своё, решает друг.
//!
//! Во [вселенной](crate::world::voyage::universe) делят сразу во всех краях: поделился дома — друг откроет сундук и в Снегу.

use super::Owners;
use crate::{
    godot::{Dictionary, Variant},
    state::State,
    world::GameWorld,
};
use alloc::{
    collections::BTreeMap,
    format,
    string::{String, ToString},
    vec::Vec,
};
use core::cmp::Ordering;

/// Столько друзей у одного хозяина.
const MOST: usize = 8;
/// Столько хозяев с друзьями читаем из файла.
const OWNERS: usize = 512;

/// С кем котик делит хозяйство.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(in crate::world) struct Farm {
    owner: i64,
    friends: Vec<i64>,
    /// Сколько раз хозяин менял этот список: по счёту края вселенной видят, чей новее.
    turns: i64,
}

impl Farm {
    /// Прибавить то, что знает другой край: верим списку, который меняли позже. Поровну бывает у файлов, где края ещё жили
    /// порознь, — там друзья складываются.
    pub fn absorb(mine: &mut Vec<Self>, others: &[Self]) {
        for other in others {
            let Some(known) = mine.iter_mut().find(|farm| farm.owner == other.owner) else {
                mine.push(other.clone());
                continue;
            };
            match other.turns.cmp(&known.turns) {
                Ordering::Greater => known.clone_from(other),
                Ordering::Equal => {
                    let friends = other.friends.iter();
                    friends.for_each(|&uid| known.add(uid));
                }
                Ordering::Less => {}
            }
        }
    }

    fn add(&mut self, uid: i64) {
        let is_fresh = uid > 0 && uid != self.owner && !self.friends.contains(&uid);
        if is_fresh && self.friends.len() < MOST {
            self.friends.push(uid);
        }
    }
}

/// Как зовут хозяев и их друзей: во вселенной друг мог в этом краю и не бывать.
pub(in crate::world) type Nicks = BTreeMap<i64, String>;

impl Owners {
    /// С кем делит хозяйство котик `owner`.
    pub(super) fn friends_of(&self, owner: i64) -> &[i64] {
        let known = self.farms.iter().find(|farm| farm.owner == owner);
        known.map_or(&[], |farm| &farm.friends)
    }

    fn farm_mut(&mut self, owner: i64) -> &mut Farm {
        let known = self.farms.iter().position(|farm| farm.owner == owner);
        let i = known.unwrap_or_else(|| {
            let farm = Farm {
                owner,
                ..Farm::default()
            };
            self.farms.push(farm);
            self.farms.len() - 1
        });
        &mut self.farms[i]
    }

    pub(super) fn set_friend(&mut self, owner: i64, uid: i64, shares: bool) {
        let farm = self.farm_mut(owner);
        farm.turns += 1;
        farm.friends.retain(|&friend| friend != uid);
        if shares {
            farm.add(uid);
        }
    }

    pub(super) fn forget_farm(&mut self, owner: i64) {
        self.farms.retain(|farm| farm.owner != owner);
    }

    /// Друзья из раздела `lapse` файла мира: `{хозяин: [друг, …]}`. У вселенной рядом лежит счёт перемен.
    pub(super) fn read_friends(&mut self, lapse: &Variant) {
        let rows = |key| {
            let saved = lapse.get(key).and_then(Variant::as_dictionary);
            let rows = saved.map_or(&[][..], |saved| &saved.0).iter().take(OWNERS);
            rows.filter_map(|(owner, value)| Some((owner.as_int().filter(|&uid| uid > 0)?, value)))
        };
        for (owner, friends) in rows("friends") {
            let friends = friends.as_array().unwrap_or_default().iter();
            for uid in friends.filter_map(Variant::as_int) {
                self.farm_mut(owner).add(uid);
            }
        }
        for (owner, turns) in rows("friend_turns") {
            self.farm_mut(owner).turns = turns.as_int().unwrap_or(0).max(0);
        }
    }

    pub(super) fn save_friends(&self, is_universe: bool, lapse: &mut Variant) {
        let table = |rows: Vec<(Variant, Variant)>| {
            (!rows.is_empty()).then(|| Variant::Dictionary(Dictionary(rows)))
        };
        let shared = self.farms.iter().filter(|farm| !farm.friends.is_empty());
        let friends = shared.map(|farm| {
            let friends = farm.friends.iter().map(|&uid| Variant::Int(uid));
            (Variant::Int(farm.owner), friends.collect())
        });
        lapse.set_or_drop("friends", table(friends.collect()));
        // Разлюбил — тоже перемена: край, который в это время спал, должен узнать и о ней.
        let changed = self
            .farms
            .iter()
            .filter(|farm| is_universe && farm.turns > 0);
        let turns = changed.map(|farm| (Variant::Int(farm.owner), Variant::Int(farm.turns)));
        lapse.set_or_drop("friend_turns", table(turns.collect()));
    }
}

impl GameWorld {
    /// Делит ли котик `owner` своё хозяйство с котиком `uid`.
    pub(in crate::world) fn is_farm_friend(&self, owner: i64, uid: i64) -> bool {
        self.owners.friends_of(owner).contains(&uid)
    }

    /// Делит ли с ним хозяйство хоть кто-нибудь.
    pub(in crate::world) fn is_befriended(&self, uid: i64) -> bool {
        let mut all = self.owners.farms.iter();
        all.any(|farm| farm.friends.contains(&uid))
    }

    /// Кто с кем делит хозяйство и как их зовут — для остальных краёв вселенной.
    pub(in crate::world) fn farms(&self) -> (Vec<Farm>, Nicks) {
        let (farms, mut nicks) = (self.owners.farms.clone(), self.owners.nicks.clone());
        for farm in &farms {
            for &uid in farm.friends.iter().chain([&farm.owner]) {
                let nick = self.nick_by(uid);
                if !nick.is_empty() {
                    nicks.entry(uid).or_insert_with(|| nick.into());
                }
            }
        }
        (farms, nicks)
    }

    /// Хозяин поделился в другом краю — здесь это тоже так. Друг играет здесь — говорим ему мы.
    pub(in crate::world) fn follow_farms(&mut self, all: &[Farm], nicks: Nicks) {
        self.owners.nicks = nicks;
        let mut farms = self.owners.farms.clone();
        Farm::absorb(&mut farms, all);
        let mut news = Vec::new();
        for farm in &farms {
            let before = self.owners.friends_of(farm.owner);
            let shared = farm.friends.iter().filter(|uid| !before.contains(uid));
            let closed = before.iter().filter(|uid| !farm.friends.contains(uid));
            news.extend(shared.map(|&uid| (farm.owner, uid, true)));
            news.extend(closed.map(|&uid| (farm.owner, uid, false)));
        }
        self.owners.farms = farms;
        for (owner, uid, shares) in news {
            self.tell_farm(owner, uid, shares);
        }
    }

    /// Сказать другу, что хозяин делит с ним хозяйство или больше не делит.
    fn tell_farm(&mut self, owner: i64, uid: i64, shares: bool) {
        let own = self.name_by(owner);
        let words = if shares {
            format!("Котик {own} делит с тобой хозяйство: бери из его сундуков.")
        } else {
            format!("Котик {own} больше не делит с тобой хозяйство.")
        };
        self.tell_one(uid, &words);
    }

    /// С кем делит хозяйство котик, чей ход.
    pub fn farm_friends(&self) -> &[i64] {
        self.owners.friends_of(self.uid)
    }

    /// Имя котика с этим номером. Забытого зовём просто котиком.
    pub fn name_by(&self, uid: i64) -> &str {
        match self.nick_by(uid) {
            "" => "Котик",
            nick => nick,
        }
    }

    /// Делить ли котику, чей ход, хозяйство с котиком `uid` (`NetLapse.set_friend`). Друга, который вышел, тоже можно
    /// убрать. Отвечаем словами, а другу, если он в мире, говорим сами.
    pub(in crate::world) fn share_farm(
        &mut self,
        uid: i64,
        shares: bool,
    ) -> Result<String, String> {
        let me = self.uid;
        if !self.is_served() || me <= 0 {
            return Err("Делить хозяйство можно только в мире на сервере.".into());
        } else if uid == me {
            return Err("Своё хозяйство и так твоё.".into());
        }
        let is_friend = self.is_farm_friend(me, uid);
        let plays = self.seat_of(uid).is_some() || self.far_friend(uid).is_some();
        if uid <= 0 || !is_friend && !plays {
            return Err("Этого котика сейчас нет в игре.".into());
        } else if shares && !is_friend && self.farm_friends().len() >= MOST {
            return Err(format!(
                "Делить хозяйство можно не больше чем с {MOST} котиками."
            ));
        }
        let name = self.name_by(uid).to_string();
        if shares != is_friend {
            self.owners.set_friend(me, uid, shares);
            self.tell_farm(me, uid, shares);
        }
        Ok(if shares {
            format!(
                "Хозяйство общее с котиком {name}: он берёт из твоих сундуков, а твои работники без тебя кладут и в \
                 его."
            )
        } else {
            format!("Хозяйство больше не общее с котиком {name}.")
        })
    }
}
