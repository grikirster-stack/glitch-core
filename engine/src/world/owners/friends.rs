//! Друзья хозяйства (`NetLapse.friends`). Хозяин сам выбирает, с кем его делит: друг берёт из его сундуков,
//! настраивает его ящики и снимает его постройки, а хозяйство и без хозяина кладёт в сундуки друга. Делят в одну
//! сторону: открыть ли в ответ своё, решает друг.

use super::Owners;
use crate::{
    godot::{Dictionary, Variant},
    world::GameWorld,
};
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};

/// Столько друзей у одного хозяина.
const MOST: usize = 8;
/// Столько хозяев с друзьями читаем из файла.
const OWNERS: usize = 512;

impl Owners {
    /// С кем делит хозяйство котик `owner`.
    fn friends_of(&self, owner: i64) -> &[i64] {
        let known = self.friends.iter().find(|(uid, _)| *uid == owner);
        known.map_or(&[], |(_, friends)| friends)
    }

    fn set_friend(&mut self, owner: i64, uid: i64, shares: bool) {
        let known = self.friends.iter().position(|(known, _)| *known == owner);
        let i = known.unwrap_or_else(|| {
            self.friends.push((owner, Vec::new()));
            self.friends.len() - 1
        });
        let friends = &mut self.friends[i].1;
        friends.retain(|&friend| friend != uid);
        if shares {
            friends.push(uid);
        } else if friends.is_empty() {
            self.friends.remove(i);
        }
    }

    /// Друзья из раздела `lapse` файла мира: `{хозяин: [друг, …]}`.
    pub(in crate::world) fn read_friends(&mut self, lapse: Option<&Variant>) {
        let saved = lapse.and_then(|lapse| lapse.get("friends"));
        let saved = saved.and_then(Variant::as_dictionary);
        for (owner, friends) in saved.iter().flat_map(|saved| &saved.0).take(OWNERS) {
            let Some(owner) = owner.as_int().filter(|&uid| uid > 0) else {
                continue;
            };
            let friends = friends.as_array().unwrap_or_default().iter();
            for uid in friends.filter_map(Variant::as_int) {
                let is_known = self.friends_of(owner).contains(&uid);
                if uid > 0 && uid != owner && !is_known && self.friends_of(owner).len() < MOST {
                    self.set_friend(owner, uid, true);
                }
            }
        }
    }

    pub(in crate::world) fn save_friends(&self) -> Option<Variant> {
        let rows = self.friends.iter().map(|(owner, friends)| {
            let friends = friends.iter().map(|&uid| Variant::Int(uid));
            (Variant::Int(*owner), friends.collect())
        });
        let rows: Vec<_> = rows.collect();
        (!rows.is_empty()).then(|| Variant::Dictionary(Dictionary(rows)))
    }
}

impl GameWorld {
    /// Делит ли котик `owner` своё хозяйство с котиком `uid`.
    pub(in crate::world) fn is_farm_friend(&self, owner: i64, uid: i64) -> bool {
        self.owners.friends_of(owner).contains(&uid)
    }

    /// Делит ли с ним хозяйство хоть кто-нибудь.
    pub(in crate::world) fn is_befriended(&self, uid: i64) -> bool {
        let mut all = self.owners.friends.iter();
        all.any(|(_, friends)| friends.contains(&uid))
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
        if uid <= 0 || !is_friend && self.seat_of(uid).is_none() {
            return Err("Этого котика сейчас нет в игре.".into());
        } else if shares && !is_friend && self.farm_friends().len() >= MOST {
            return Err(format!(
                "Делить хозяйство можно не больше чем с {MOST} котиками."
            ));
        }
        let name = self.name_by(uid).to_string();
        if shares != is_friend {
            self.owners.set_friend(me, uid, shares);
            let own = self.shown_nick();
            let words = if shares {
                format!("Котик {own} делит с тобой хозяйство: бери из его сундуков.")
            } else {
                format!("Котик {own} больше не делит с тобой хозяйство.")
            };
            self.tell_one(uid, &words);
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
