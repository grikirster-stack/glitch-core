//! Груз за рыбок: в окне склада у неполной строки стоит цена, и посылка приходит сразу на склад
//! (scripts/world/cargo_buy.gd). Собрать самому всегда выгоднее, а придёт она раз в день.

use super::{Answer, GameWorld, REACH};
use crate::{
    body::center,
    catalog::Item,
    inventory::{stow, Stack},
    sound::Sound,
    world::Cause,
};

/// Дороже посылок не бывает.
const MOST: u32 = 200;

/// Сколько рыбок просят за десять штук. Чего здесь нет, того посылкой не шлют.
fn ten(item: Item) -> Option<u32> {
    Some(match item {
        Item::PANEL => 3,
        Item::STONE => 5,
        Item::LOG | Item::SPORE_FIBER => 6,
        Item::FLOWER | Item::SEED_BUSH => 7,
        Item::COAL
        | Item::GLASS
        | Item::APPLE
        | Item::CHERRY
        | Item::COCONUT
        | Item::SEED_SPRUCE
        | Item::MUSHROOM => 8,
        Item::COPPER_ORE => 9,
        Item::IRON_ORE => 12,
        Item::CRYSTAL => 18,
        Item::COPPER_INGOT => 20,
        Item::IRON_INGOT | Item::LAMP => 27,
        _ => return None,
    })
}

impl GameWorld {
    /// Сколько штук этой вещи пришлют: то, что в рюкзаке, котик донесёт сам.
    pub fn parcel_size(&self, item: Item) -> u32 {
        let line = self.voyage.cargo.iter().find(|line| line.item == item);
        line.map_or(0, |line| {
            line.short().saturating_sub(self.bag.count_of(item))
        })
    }

    /// Сколько рыбок стоит недостающее в этой строке. `None` — его не продают.
    pub fn parcel_price(&self, item: Item) -> Option<u32> {
        let count = self.parcel_size(item);
        if count == 0 || !self.wants_cargo() || self.is_workshop() {
            return None;
        }
        let price = (count * ten(item)?).div_ceil(10);
        (price <= MOST).then_some(price)
    }

    /// Почему посылку за столько рыбок сейчас не купить.
    pub fn parcel_refusal(&self, price: u32) -> Option<Answer> {
        let have = self.purse.fish.unwrap_or(price.into());
        if self.voyage.bought == Some(self.clock.day) {
            Some(Answer::Spent)
        } else if self.cargo_chests().is_empty() {
            Some(Answer::NoChests)
        } else if have < price.into() {
            Some(Answer::Poor { price, have })
        } else {
            None
        }
    }

    /// Купить недостающее в этой строке. Ложится оно на склад, а что не влезло — котику.
    pub fn buy_cargo(&mut self, item: Item) -> Option<Answer> {
        let price = self.parcel_price(item)?;
        if let Some(no) = self.parcel_refusal(price) {
            return Some(no);
        }
        // Пока выбирали, груз могли донести: тогда и цена уже другая.
        self.count_cargo();
        let board = self.voyage.board.map(|cell| center((cell.x, cell.y)));
        let far = board.is_some_and(|board| board.distance_to(self.hero.position) > REACH);
        if self.hero.is_dead() || !self.wants_cargo() {
            return Some(Answer::Unsold);
        } else if far {
            return Some(Answer::Far);
        } else if self.parcel_price(item) != Some(price) {
            return Some(Answer::Unsold);
        }
        self.purse.spend_up_to(price as i32, Cause::Cargo);
        let count = self.parcel_size(item);
        let mut parcel = Stack::new(item, count);
        for chest in self.cargo_chests() {
            parcel = stow(&self.catalog, self.buildings[chest].slots(), parcel);
        }
        let spilled = !parcel.is_empty();
        if spilled {
            self.hand_over(parcel);
        }
        self.voyage.bought = Some(self.clock.day);
        self.count_cargo();
        self.hear(Sound::Coin, -6.0, 1.0);
        Some(Answer::Parcel {
            item,
            count,
            spilled,
        })
    }
}
