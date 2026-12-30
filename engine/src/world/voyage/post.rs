//! Что летит из мира в мир: груз котолёта, посылки соседям и плата за них (scripts/net/links.gd, ADR-009 § 7). Между собой
//! миры не говорят. Что отправить, мир складывает в [`GameWorld::outbox`], а в общую папку это относит сервер
//! (engine/server/src/links.rs). Там запись находит сервер другого мира и приносит её ходом, письмом ([`Letter`]).

use super::{GameWorld, WorldId};
use crate::{catalog::Item, inventory::Stack, state::State};
use alloc::{string::String, vec::Vec};

/// Что один мир может попросить у другого и сколько этого в заказе (`Mail.WORLD_GOODS`). Своих блоков мира и машин здесь нет.
pub(in crate::world) const GOODS: [(Item, u32); 11] = [
    (Item::RUBBER, 10),
    (Item::GLASS, 20),
    (Item::LAMP, 7),
    (Item::COAL, 20),
    (Item::LOG, 30),
    (Item::STONE, 30),
    (Item::MUSH_CAP, 30),
    (Item::PANEL, 50),
    (Item::PLATE, 10),
    (Item::EMBER, 3),
    (Item::CLOCKWORK, 2),
];
/// Вещей, которых сосед ждёт, и вещей, которых у него в избытке, в карточке мира — не больше.
pub const ASKS: usize = 3;
pub const GIVES: usize = 2;

/// Сколько этой вещи в заказе другого мира. `None` — почтой такое не просят.
pub fn lot(item: Item) -> Option<u32> {
    let mut goods = GOODS.iter();
    goods.find_map(|&(known, count)| (known == item).then_some(count))
}

/// Чего сосед мира ждёт от других миров и чем может расплатиться. Это видно в карточке мира.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Trade {
    /// Как его зовут. Пусто — соседа в мире нет.
    pub keeper: String,
    pub asks: Vec<(Item, u32)>,
    pub gives: Vec<(Item, u32)>,
}

/// Доплата вещами из излишка: сколько их и скольких рыбок они стоят (`Mail.barter`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Barter {
    pub item: Item,
    pub count: u32,
    pub fish: i32,
}

/// Чем сосед доплатил: излишком, а нет его больше — рыбками.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Pay {
    Goods(Item, u32),
    Fish(i32),
}

/// Что летит из мира в мир.
#[derive(Clone, Debug, PartialEq, State)]
pub enum Load {
    /// Груз котика с этим номером профиля.
    Cargo(i64, Vec<Stack>),
    /// Посылка соседу того мира. `back` — кому из здешних котиков он доплатит и чем.
    Parcel {
        nick: String,
        goods: (Item, u32),
        back: Option<(i64, Barter)>,
    },
    /// Доплата котику с этим номером профиля.
    Payment(i64, Pay),
}

/// Что принёс сервер. `title` — как зовётся мир, откуда это.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Letter {
    pub from: WorldId,
    pub title: String,
    pub load: Load,
}

impl GameWorld {
    /// Раздать принесённое: груз — в трюм, посылку — соседу, доплату — в почтовый ящик.
    pub fn open_letter(&mut self, letter: &Letter) {
        let Letter { from, title, load } = letter;
        match load {
            Load::Cargo(uid, cargo) => self.stow_cargo(*uid, cargo),
            Load::Parcel { nick, goods, back } => {
                self.take_parcel(*from, [title, nick], *goods, *back)
            }
            Load::Payment(uid, pay) => self.take_payment(*uid, title, *pay),
        }
    }
}
