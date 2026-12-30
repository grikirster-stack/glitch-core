//! Хозяина нет в мире, и его хозяйство работает на него (`NetLapse.stranger_to`, `cargo_barred`): работники, печка
//! и червь обходят чужие постройки рядом, а груз из его запертого сундука идёт только в его постройки. Иначе гость
//! ставил бы свой сундук ближе хозяйского, и всё наработанное шло бы ему. Хозяин вернулся — договорятся сами.

use super::Told;
use crate::{catalog::Machine as Kind, world::GameWorld};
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

    /// Как постройка называется в каталоге.
    pub(super) fn name_building(&self, kind: Kind) -> &str {
        kind.item()
            .map_or("Постройка", |item| self.catalog.item_name(item))
    }
}
