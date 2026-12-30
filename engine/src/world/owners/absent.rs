//! Хозяина нет в мире, и его хозяйство работает на него (`NetLapse.stranger_to`, `cargo_barred`, `hold`): работники,
//! печка и червь обходят чужие постройки рядом, груз из его запертого сундука идёт только в его постройки, а то, что
//! легло на землю, ждёт его. Иначе гость ставил бы свой сундук ближе хозяйского, и всё наработанное шло бы ему.
//! Хозяин вернулся — договорятся сами, но вещь, которая его ждала, и тогда возьмёт только он.

use super::Told;
use crate::{
    catalog::Machine as Kind, drops::Drop, inventory::Stack, math::Vec2, world::GameWorld,
};
use alloc::{format, string::String, vec::Vec};

/// Больше такого не помним: забудем всё и скажем заново.
const TOLD: usize = 256;

impl GameWorld {
    /// Играет ли сейчас котик с этим номером. В счёте на бумаге мир спал, и в нём не было никого.
    pub(super) fn is_here(&self, uid: i64) -> bool {
        !self.on_paper && self.seat_of(uid).is_some()
    }

    /// Работает ли хозяйство котика `uid` без него.
    fn is_gone(&self, uid: i64) -> bool {
        uid > 0 && self.is_served() && !self.is_here(uid)
    }

    /// Чужая ли постройка `other` хозяйству ушедшего, чья постройка — `home`. Ничьи и те, о которых неизвестно, чьи
    /// они, — не чужие.
    pub(in crate::world) fn is_stranger(&self, home: usize, other: usize) -> bool {
        let owner = self.keeper_of(home);
        self.is_gone(owner)
            && self
                .builder_of(other)
                .is_some_and(|uid| !self.may_take(owner, uid))
    }

    /// Не положить ли груз из сундука `from` в постройку `into`: он хозяйский, а она чужая.
    pub(in crate::world) fn is_cargo_barred(&self, from: usize, into: usize) -> bool {
        let owner = self.buildings[from]
            .chest
            .as_ref()
            .and_then(|chest| chest.owner);
        let keeper = self.keeper_of(into);
        owner.is_some_and(|uid| self.is_gone(uid))
            && self.is_locked_up(from)
            && keeper > 0
            && !self.opens_to(from, keeper)
    }

    /// Сказать котику с этим номером то, чего он ещё не слышал.
    pub(super) fn tell_once(&mut self, uid: i64, about: Told, words: impl FnOnce(&Self) -> String) {
        if !self.is_here(uid) || self.owners.told.contains(&about) {
            return;
        }
        if self.owners.told.len() >= TOLD {
            self.owners.told.clear();
        }
        self.owners.told.push(about);
        let words = words(self);
        self.tell_one(uid, &words);
    }

    /// Хозяйство ушедшего обошло постройки рядом. Тому, чьи они, говорим почему: иначе он поставил сундук к чужой
    /// корзине помочь и не понимает, отчего котик в него не кладёт.
    pub(in crate::world) fn tell_skipped(
        &mut self,
        home: usize,
        near: impl FnOnce(&Self) -> Vec<usize>,
    ) {
        if !self.is_gone(self.keeper_of(home)) {
            return;
        }
        for other in near(self) {
            if !self.is_stranger(home, other) {
                continue;
            }
            let about = Told::Skipped {
                home: self.buildings[home].cell,
                other: self.buildings[other].cell,
            };
            let (owner, keeper) = (self.keeper_of(home), self.keeper_of(other));
            self.tell_once(keeper, about, |world| {
                let name = |i: usize| world.name_building(world.buildings[i].kind);
                let (what, place) = (name(home), name(other).to_lowercase());
                match world.nick_by(owner) {
                    "" => format!(
                        "{what} работает только с постройками своего хозяина, пока его нет в мире. Твоя постройка рядом \
                         ({place}) не в счёт."
                    ),
                    who => format!(
                        "{what} котика {who} работает только с его постройками, пока его нет в мире. Твоя постройка \
                         рядом ({place}) не в счёт."
                    ),
                }
            });
        }
    }

    // ------------------------------------------------------------------ ВЕЩИ НА ЗЕМЛЕ

    /// Кого ждёт вещь, которую положила на землю постройка `i`: ушедшего хозяина — её или запертого сундука `from`,
    /// откуда вещь взята. Ноль — никого.
    fn awaited_by(&self, i: usize, from: Option<usize>) -> i64 {
        let locked = from.filter(|&chest| self.is_locked_up(chest));
        let owner = locked.and_then(|chest| self.owner(chest));
        let owner = owner.filter(|&uid| self.is_gone(uid));
        let uid = owner.unwrap_or_else(|| self.keeper_of(i));
        if self.is_gone(uid) {
            uid
        } else {
            0
        }
    }

    /// Последняя вещь на земле — от постройки `i`, из сундука `from`. Пока хозяина нет, она ждёт его (`NetLapse.hold`).
    pub(in crate::world) fn hold_last(&mut self, i: usize, from: Option<usize>) {
        let uid = self.awaited_by(i, from);
        if uid != 0 {
            self.count_from_now(uid);
            self.drops.hold_last(uid);
        }
    }

    /// Постройка `i` кладёт сюда то, чему не нашла места. `from` — сундук, откуда оно взято.
    pub(in crate::world) fn set_down(
        &mut self,
        i: usize,
        from: Option<usize>,
        parcel: Stack,
        at: Vec2,
        keeps: bool,
    ) {
        if !parcel.is_empty() {
            self.spill(parcel, at, keeps);
            self.hold_last(i, from);
        }
    }

    /// Дарит ли раздатчик `i` вещь из этого сундука: на нём цветок, а чужое без спросу не дарят. Чей раздатчик, иногда
    /// неизвестно — такой дарит только из открытого (`Dispenser.gifts_from`).
    pub(in crate::world) fn gives_away(&self, i: usize, chest: usize, has_flower: bool) -> bool {
        has_flower && (self.keeper_of(i) > 0 || !self.is_locked_up(chest))
    }

    /// Ждёт ли вещь другого: в лапы котику `uid` она не пойдёт (`ItemEntity.kept_from`).
    fn is_kept_from(&self, drop: &Drop, uid: i64) -> bool {
        let owner = drop.kept_for;
        owner != 0 && !self.may_take(owner, uid) && self.keeps(owner)
    }

    /// Ждёт ли вещь не того котика, чей ход. На такой виден замочек.
    pub fn is_kept(&self, drop: &Drop) -> bool {
        self.is_kept_from(drop, self.uid)
    }

    /// Возьмёт ли её постройка этого котика. О которой неизвестно, чья она, — берёт (`ItemEntity.gives_to`).
    pub(in crate::world) fn yields_to(&self, drop: &Drop, keeper: i64) -> bool {
        keeper <= 0 || !self.is_kept_from(drop, keeper)
    }

    /// Котик на этом месте подошёл к вещи, которая ждёт другого. Говорим почему, но раз на хозяина: у его кормушки
    /// раздатчик бросает лакомства одно за другим.
    pub(in crate::world) fn tell_waiting(&mut self, who: usize, owner: i64) {
        let cat = self.uid_of(who);
        self.tell_once(cat, Told::Waits { cat, owner }, |world| {
            match world.nick_by(owner) {
                "" => "Эта вещь ждёт хозяина: взять её может только он.".into(),
                name => format!(
                    "Эта вещь — из хозяйства котика {name}: она ждёт его, взять её может только он."
                ),
            }
        });
    }

    /// Он ушёл. Вернётся — про вещи, которые ждут не его, скажем снова.
    pub(in crate::world) fn forget_waits(&mut self, uid: i64) {
        let told = &mut self.owners.told;
        told.retain(|about| !matches!(about, Told::Waits { cat, .. } if *cat == uid));
    }

    /// Как постройка называется в каталоге.
    pub(super) fn name_building(&self, kind: Kind) -> &str {
        kind.item()
            .map_or("Постройка", |item| self.catalog.item_name(item))
    }
}
