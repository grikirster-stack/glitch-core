//! Детали схемы за рыбки (scripts/world/scheme_kit.gd; docs/logic.md, «Детали за рыбки»; ADR-020 § 8): Рыжик-кузнец
//! присылает блоки автоматики, которых не хватает схеме из тетради. Цена — по правилу лавок: не меньше трёх цен
//! труда и двух цен перепродажи, поэтому собрать самому всегда выгоднее. Рабочее место, сундук, копилку, печку,
//! взрывчатку и нейрон не присылают: их делают лапками.

use crate::catalog::Item;
use alloc::vec::Vec;

/// Дороже заказ не принимают. Такое бывает только у своей большой схемы.
pub const MOST: u32 = 200;

/// Сколько рыбок стоит деталь. `None` — её кузнец не присылает.
pub fn price(item: Item) -> Option<u32> {
    Some(match item {
        Item::BUTTON | Item::COLOR_GLASS => 1,
        Item::PLATE | Item::SIGNAL_LAMP | Item::DELAY | Item::LIGHT_DOOR | Item::SCREEN => 2,
        Item::LEVER | Item::SENSOR | Item::LATCH | Item::PRISM | Item::COLLECTOR | Item::BURNER => {
            3
        }
        Item::SHUTTER | Item::PIANO | Item::BLINKER | Item::MIRROR => 4,
        Item::EMBER | Item::DISPENSER | Item::MIXER | Item::COUNTER => 5,
        Item::LAUNCHER => 6,
        Item::ACCUMULATOR => 7,
        Item::CLOCKWORK => 8,
        _ => return None,
    })
}

/// Что из недостающего пришлёт кузнец (`parts_of`): остальное делают лапками.
pub fn parts(lack: &[(Item, u32)]) -> Vec<(Item, u32)> {
    let priced = lack.iter().filter(|&&(item, _)| price(item).is_some());
    priced.copied().collect()
}

/// Сколько рыбок стоят эти детали.
pub fn sum(parts: &[(Item, u32)]) -> u32 {
    let each = parts
        .iter()
        .map(|&(item, count)| price(item).unwrap_or(0) * count);
    each.sum()
}
