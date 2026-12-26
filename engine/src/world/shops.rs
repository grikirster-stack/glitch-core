//! Лавки Города котиков (scripts/world/city_shop.gd). Пока отсюда известна только редкость: о ней
//! рассказывает телескоп, и ради неё в Город летят из других краёв.

use super::{work::words::plural, GameWorld};
use crate::catalog::Item;
use alloc::{format, string::String};

/// Раз в столько смен одна из лавок, по очереди, кладёт на прилавок то, чего в ней больше не купить.
const RARE_EVERY: i64 = 4;
/// Что это, сколько штук и где лежит.
const RARE: [(Item, u32, &str); 4] = [
    (Item::LAUNCHER, 1, "в лавке игрушек"),
    (Item::PANCAKE, 3, "в пекарне"),
    (Item::LIGHT_BUD, 1, "в зелёной лавке"),
    (Item::NET, 1, "в рыбной лавке"),
];

impl GameWorld {
    /// Когда в Городе ближайшая редкость, что это и в какой лавке.
    pub(super) fn rarity_words(&self) -> String {
        let today = self.clock.day;
        let round = (today.max(RARE_EVERY) + RARE_EVERY - 1) / RARE_EVERY;
        let (item, count, place) = RARE[(round - 1) as usize % RARE.len()];
        let name = self.catalog.item_name(item).to_lowercase();
        let what = if count > 1 {
            format!("{name} ×{count}")
        } else {
            name
        };
        let when: String = match round * RARE_EVERY - today {
            0 => return format!("Сегодня в Городе редкость: {what} — {place}!"),
            1 => "Завтра".into(),
            wait => format!("Через {wait} {}", plural(wait, ["день", "дня", "дней"])),
        };
        format!("{when} в Городе редкость: {what} — {place}.")
    }
}
