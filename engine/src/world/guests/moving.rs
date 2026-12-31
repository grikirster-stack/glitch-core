//! Мир переезжает из игры на сервер и обратно (docs/home-server.md).
//!
//! В своей игре номера у хозяина нет: он ноль. На сервере ноль — сторож, и всё нулевое не слушалось бы никого. Поэтому по
//! дороге туда двор и рюкзак записывают за хозяином, который ещё не вошёл: номер у него особый, а вещи ждут там же, где
//! вещи любого вышедшего. Первый, кого мир не знает, и есть он: дальше всё это за номером его профиля. До тех пор его двор
//! стерегут обычные правила чужого, а в игре у себя дома он снова ноль.

use super::FLOWN;
use crate::{
    catalog::{Item, Machine as Kind},
    godot::Variant,
    inventory::Stack,
    state::State,
    world::{away::news, save, voyage::PARKS, GameWorld, Work},
};
use alloc::{
    string::{String, ToString},
    vec::Vec,
};
use core::mem::replace;

/// Раздел файла: чей это мир, если он ездил на сервер, номер и имя.
const HOST: &str = "host";
/// Сроки хозяев. Пишет их только сервер.
const TERMS: &str = "lapse";
/// Хозяин, который ещё не вошёл.
const AWAITED: i64 = 0x6E42_0000_0000_0010;
/// Номер профиля пробы (engine/server/src/trial.rs). Она заглядывает и в живой мир, а хозяином не бывает.
pub const PROBE: i64 = 24_642;
/// Такие постройки ставит и сам мир, без подписи: чья она, по файлу не узнать.
const WILD: [Kind; 5] = [
    Kind::Ember,
    Kind::Lever,
    Kind::Pylon,
    Kind::Scoreboard,
    Kind::SkiRental,
];
/// Кто уже был на вулкане и у мурозавра: рыбок за это дают один раз.
const SEEN: [&str; 2] = ["volcano_seen", "muro_seen"];

/// Чей это мир.
#[derive(Clone, Debug, PartialEq, State)]
pub(in crate::world) struct Settler {
    uid: i64,
    nick: String,
}

impl Settler {
    /// Из двух краёв одной вселенной прав тот, где хозяин уже вошёл.
    pub(in crate::world) fn settle(ours: &mut Option<Self>, theirs: &Option<Self>) {
        let is_known = ours.as_ref().is_some_and(|host| host.uid != AWAITED);
        if !is_known && theirs.is_some() {
            ours.clone_from(theirs);
        }
    }
}

/// Номер `from` теперь `to`.
pub(in crate::world) fn change(uid: &mut i64, from: i64, to: i64) {
    if *uid == from {
        *uid = to;
    }
}

impl GameWorld {
    /// Чей это мир. `None` — он ещё не выезжал из дома или родился на сервере.
    pub(in crate::world) fn settler(&self) -> Option<Settler> {
        let saved = self.rest.get(HOST)?;
        Some(Settler {
            uid: saved.int("uid", 0),
            nick: saved.text("nick", "").into(),
        })
    }

    fn set_settler(&mut self, uid: i64, nick: &str) {
        let mut host = Variant::Nil;
        host.set("uid", uid);
        host.set("nick", nick);
        self.rest.set(HOST, host);
    }

    /// Ждут ли тут хозяина рюкзак и двор, с которыми мир приехал из игры.
    pub fn awaits_settler(&self) -> bool {
        let host = self.rest.get(HOST);
        host.is_some_and(|host| host.int("uid", 0) == AWAITED)
    }

    /// Лежит ли здесь его рюкзак. У игры со многими краями он в одном из них.
    pub fn keeps_settler(&self) -> bool {
        self.parked(AWAITED).is_some()
    }

    /// Как зовут хозяина, если мир ездил на сервер.
    pub fn settler_nick(&self) -> &str {
        self.rest.get(HOST).map_or("", |host| host.text("nick", ""))
    }

    /// Сервер взял мир из игры, а записали его в час `since`: рюкзак, место и двор её котика ждут того, кто войдёт первым.
    /// `false` — ждать некому: он тут ничего не оставил.
    pub fn await_settler(&mut self, since: i64) -> bool {
        match self.settler() {
            Some(host) if host.uid != 0 => return self.awaits_settler(),
            // На сервере мир и родился, а его котик — сторож.
            None if self.rest.get(TERMS).is_some() => return false,
            _ => {}
        }
        let is_bare = self.bag.slots.iter().all(Stack::is_empty) || self.has_only_kit();
        if is_bare && !self.has_yard(0) {
            return false;
        }
        let signs = self.buildings.iter().enumerate().rev();
        let signs = signs.filter(|&(i, _)| self.owner(i) == Some(0));
        let mut nicks = signs.map(|(_, building)| building.owner_nick());
        let nick = nicks.find(|nick| !nick.is_empty()).unwrap_or("");
        let nick = nick.to_string();
        let now = replace(&mut self.unix, since);
        let mut entry = self.save_guest(self.seated());
        self.unix = now;
        entry.set("nick", &*nick);
        self.lift_cat();
        self.make_over(0, AWAITED, &nick);
        self.park(AWAITED, entry);
        // Сколько мир пролежал в файле, в срок двора не идёт.
        self.count_from_now(AWAITED);
        self.set_settler(AWAITED, &nick);
        true
    }

    /// Есть ли у него тут постройки, пруд или двор на ярмарке.
    fn remembers(&self, uid: i64) -> bool {
        self.masters().contains_key(&uid) || self.fair.id_of(uid).is_some()
    }

    fn has_yard(&self, uid: i64) -> bool {
        let mut ponds = self.waters.list.iter();
        (0..self.buildings.len()).any(|i| self.owner(i) == Some(uid))
            || ponds.any(|water| water.owner == Some(uid))
    }

    /// Записи о котике, который только что вошёл, в мире нет, а хозяин ещё не приходил, — значит, это он. В ответе —
    /// запись, которая его ждала.
    pub(super) fn move_in(&mut self, who: usize) -> Option<Variant> {
        let uid = self.uid_of(who);
        if uid == PROBE || self.remembers(uid) {
            return None;
        }
        let nick = self.nick_of(who).to_string();
        let entry = self.take_parked(AWAITED)?;
        self.make_over(AWAITED, uid, &nick);
        self.set_settler(uid, &nick);
        Some(entry)
    }

    /// Рассказать хозяину, который только что вошёл, что всё его здесь.
    pub(super) fn greet_settler(&mut self) {
        let words = if self.has_yard(self.uid) {
            "Твой мир переехал на сервер: рюкзак и хозяйство ждали тебя здесь."
        } else {
            "Твой мир переехал на сервер: рюкзак ждал тебя здесь."
        };
        self.welcome.seconds = self.welcome.seconds.max(1);
        self.welcome.farm.insert(0, news(Item::CHEST, words));
    }

    /// Мир, который гостил на сервере, открыли в своей игре, а номер профиля игрока — `uid`. Здесь он снова ноль, и всё его
    /// при нём. Мир не его — двор он начнёт свой, а чужое останется чужим. `true` — хозяин вернулся.
    pub fn settle_home(&mut self, uid: i64) -> bool {
        let host = self.settler();
        let is_home = match &host {
            Some(host) => host.uid == 0,
            None => self.rest.get(TERMS).is_none(),
        };
        if is_home {
            return false;
        }
        let Some(host) = host.filter(|host| [AWAITED, uid].contains(&host.uid)) else {
            self.set_settler(0, "");
            return false;
        };
        self.make_over(host.uid, 0, &host.nick);
        self.set_settler(0, &host.nick);
        let mut entry = self.take_parked(host.uid);
        // Он улетел в другой край вселенной и остался там, а игру записали здесь.
        let there = entry.as_ref().and_then(|entry| entry.get(FLOWN)).cloned();
        if let Some(there) = there.as_ref().and_then(Variant::as_str) {
            entry = self.fetch_from(there, host.uid);
        }
        if let Some(entry) = entry {
            let player = self.player();
            self.read_cat(entry.get("state").unwrap_or(&Variant::Nil), player);
            self.hand = crate::world::stack(entry.get("held_stack").unwrap_or(&Variant::Nil));
            self.close_bag();
            if there.is_some() {
                self.hero.cross(self.spawn, false);
            }
        }
        true
    }

    /// Забрать запись котика из края, который ждёт в файле: второго рюкзака там не останется.
    fn fetch_from(&mut self, land: &str, uid: i64) -> Option<Variant> {
        let park = self.rest.get(PARKS)?.get(land)?.as_bytes()?;
        let mut tree = save::read(park).ok()?.data;
        let Variant::Dictionary(players) = tree.get_mut(super::PLAYERS)? else {
            return None;
        };
        let mut rows = players.0.iter();
        let known = rows.position(|(key, _)| key.as_int() == Some(uid))?;
        let (_, entry) = players.0.remove(known);
        self.rest.get_mut(PARKS)?.set(land, save::encode(&tree));
        Some(entry)
    }

    /// Другой край той же игры, а хозяин у неё один: здешний двор — тоже его.
    pub(in crate::world) fn follow_settler(&mut self, host: &Option<Settler>) {
        let known = self.settler().map_or(0, |host| host.uid);
        if let Some(Settler { uid, nick }) = host.as_ref().filter(|host| host.uid != known) {
            self.make_over(known, *uid, nick);
            self.set_settler(*uid, nick);
        }
    }

    /// Всё, что мир помнит за котиком `from`, теперь за котиком `to`. Без имени постройки остаются с прежним.
    fn make_over(&mut self, from: i64, to: i64, nick: &str) {
        // В нашем готовом мире без подписи стоит и то, что поставил его автор.
        let has_pack = self.has_pack();
        for i in 0..self.buildings.len() {
            let is_his = self.owner(i) == Some(from);
            let building = &mut self.buildings[i];
            if is_his {
                building.give_to(Some(to), Some(nick).filter(|nick| !nick.is_empty()));
            }
            let is_loose = !building.permanent && !building.kept && !WILD.contains(&building.kind);
            let is_built = building.builder == from && (from != 0 || is_loose && !has_pack);
            if if building.has_owner() {
                is_his
            } else {
                is_built
            } {
                building.sign(to);
            }
            if let Work::Keeper(keeper) = &mut building.work {
                keeper.make_over(from, to);
            }
        }
        let ponds = self.waters.list.iter_mut();
        for owner in ponds.filter_map(|water| water.owner.as_mut()) {
            change(owner, from, to);
        }
        if self.household(to).is_none() {
            for (owner, _) in &mut self.farms {
                change(owner, from, to);
            }
        }
        self.crew.make_over(from, to);
        self.fair.make_over(from, to);
        self.voyage.make_over(from, to);
        self.owners.make_over(from, to);
        for drop in &mut self.drops.list {
            if from != 0 {
                change(&mut drop.kept_for, from, to);
            }
        }
        for loot in &mut self.loot {
            if loot.bag_owner.unwrap_or(0) == from {
                loot.bag_owner = Some(to).filter(|&owner| owner != 0);
            }
        }
        for key in SEEN {
            let game = self.rest.get("game").unwrap_or(&Variant::Nil);
            let mut seen: Vec<Variant> = game.list(key).to_vec();
            if let Some(uid) = seen.iter_mut().find(|uid| uid.as_int() == Some(from)) {
                *uid = to.into();
                self.set_game(key, Variant::Array(seen));
            }
        }
    }
}

#[cfg(test)]
mod tests;
