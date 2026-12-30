//! Лавки за рыбки (scripts/world/city_shop.gd): что сегодня на прилавке, почём и что выйдет, если
//! купить. Прилавки стоят в Городе котиков, в Снегу у кузнеца и в Мурграде у разведчика.
//!
//! О редкостях рассказывает и телескоп: ради них в Город летят из других краёв.

use super::{work::words::plural, Cause, GameWorld, NPCS};
use crate::{
    catalog::Item,
    inventory::Stack,
    math::Vec2,
    room::{home_shop, Fixture, Shop},
    sound::Sound,
    terrain::Biome,
};
use alloc::{format, string::String};

/// Что лежит на прилавке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Offer {
    pub item: Item,
    pub count: u32,
    pub price: i32,
    /// В другие дни этого здесь не купить.
    pub is_rare: bool,
}

const fn ware(item: Item, count: u32, price: i32) -> Offer {
    Offer {
        item,
        count,
        price,
        is_rare: false,
    }
}

const fn rare(item: Item, count: u32, price: i32) -> Offer {
    Offer {
        is_rare: true,
        ..ware(item, count, price)
    }
}

/// Раз в столько смен одна из лавок, по очереди, кладёт на прилавок редкость вместо товара дня.
const RARE_EVERY: i64 = 4;
const RARITIES: [(Shop, Offer, &str); 4] = [
    (Shop::Toys, rare(Item::LAUNCHER, 1, 6), "в лавке игрушек"),
    (Shop::Pie, rare(Item::PANCAKE, 3, 5), "в пекарне"),
    (Shop::Green, rare(Item::LIGHT_BUD, 1, 5), "в зелёной лавке"),
    (Shop::Fish, rare(Item::NET, 1, 4), "в рыбной лавке"),
];

/// Товары вещи: в первый день на прилавке первый, во второй — второй, и дальше по кругу.
fn goods(thing: Fixture) -> &'static [Offer] {
    let shop = match thing {
        Fixture::Counter(shop) => shop,
        Fixture::Crates => return const { &[ware(Item::WHEAT, 3, 2)] },
        _ => return &[],
    };
    match shop {
        Shop::Green => {
            const {
                &[
                    ware(Item::SEED_SPRUCE, 1, 2),
                    ware(Item::SEED_APPLE, 1, 1),
                    ware(Item::SPORE, 1, 2),
                    ware(Item::SEED_SAKURA, 1, 2),
                    ware(Item::SEED_PALM, 1, 2),
                    ware(Item::SEED_RUBBER, 1, 3),
                ]
            }
        }
        Shop::Fish => {
            const {
                &[
                    ware(Item::WORK_ROD, 1, 4),
                    ware(Item::BUCKET, 1, 4),
                    ware(Item::RAIN_BARREL, 1, 6),
                ]
            }
        }
        Shop::Toys => {
            const {
                &[
                    ware(Item::FIREWORK, 2, 2),
                    ware(Item::PIANO, 1, 4),
                    ware(Item::GARLAND, 1, 4),
                    ware(Item::MUSH_CAP, 2, 2),
                    ware(Item::BALL, 1, 3),
                    ware(Item::GOAL, 1, 5),
                ]
            }
        }
        Shop::Pie => {
            const {
                &[
                    ware(Item::PIE, 1, 5),
                    ware(Item::BREAD, 1, 4),
                    ware(Item::APPLE_PIE, 1, 5),
                    ware(Item::COOKIE, 3, 5),
                ]
            }
        }
        Shop::Snow => {
            const {
                &[
                    ware(Item::SHAPER, 1, 4),
                    ware(Item::PYLON, 1, 5),
                    ware(Item::CABLE, 2, 5),
                    ware(Item::GONDOLA, 1, 7),
                    ware(Item::SCOREBOARD, 1, 7),
                ]
            }
        }
        Shop::Home => {
            const {
                &[
                    ware(Item::BASKETBALL, 1, 3),
                    ware(Item::HOOP, 1, 3),
                    ware(Item::FLASHLIGHT, 1, 4),
                    ware(Item::CAT_BED, 1, 3),
                    ware(Item::FLOWER_LAMP, 1, 3),
                    ware(Item::SIREN, 1, 6),
                    ware(Item::PHAROS, 1, 7),
                ]
            }
        }
    }
}

/// Редкость этого дня, в чьей она лавке и как сказать, где это.
fn rarity(day: i64) -> Option<&'static (Shop, Offer, &'static str)> {
    let round = day / RARE_EVERY;
    let today = day >= RARE_EVERY && day % RARE_EVERY == 0;
    today.then(|| &RARITIES[(round - 1) as usize % RARITIES.len()])
}

/// Что сегодня продают у этой вещи. `None` — она не торгует.
pub fn offer(thing: Fixture, day: i64) -> Option<Offer> {
    let rare = rarity(day).filter(|(shop, ..)| thing == Fixture::Counter(*shop));
    if let Some((_, offer, _)) = rare {
        return Some(*offer);
    }
    let goods = goods(thing);
    let count = goods.len().max(1) as i64;
    goods.get((day - 1).rem_euclid(count) as usize).copied()
}

/// «2 рыбки», «6 рыбок» — за сколько.
fn price_words(price: i32) -> String {
    let fish = plural(price.into(), ["рыбку", "рыбки", "рыбок"]);
    format!("{price} {fish}")
}

impl GameWorld {
    /// «шишка», «колоски ×3».
    pub(super) fn pack_words(&self, item: Item, count: u32) -> String {
        let name = self.catalog.item_name(item).to_lowercase();
        match count {
            0 | 1 => name,
            count => format!("{name} ×{count}"),
        }
    }

    /// Что сделает E у прилавка.
    pub(super) fn offer_words(&self, thing: Fixture) -> Option<String> {
        let offer = offer(thing, self.clock.day)?;
        let what = self.pack_words(offer.item, offer.count);
        let price = price_words(offer.price);
        let rare = if offer.is_rare {
            " редкость"
        } else {
            ""
        };
        Some(format!("[E] — купить{rare}: {what} за {price}"))
    }

    /// Купить товар дня. Что не влезло в рюкзак, ложится за дверь лавки, `door`.
    pub(super) fn buy(&mut self, thing: Fixture, door: Vec2) {
        let Some(offer) = offer(thing, self.clock.day) else {
            return;
        };
        let price = offer.price;
        if !self.purse.spend(price, Cause::Shop) {
            let have = self.purse.fish.unwrap_or(0);
            self.said.push(format!(
                "Не хватает рыбок: нужно {price}, а у тебя {have}. Рыбки дают котики за задания, \
                 рыбалка и рассветы"
            ));
            return;
        }
        let what = self.pack_words(offer.item, offer.count);
        self.said.push(if self.is_workshop() {
            format!("Куплено: {what} — бесплатно: это мастерская")
        } else {
            format!("Куплено: {what} за {}", price_words(price))
        });
        self.hear(Sound::Coin, -6.0, 1.0);
        let left = self
            .bag
            .add(&self.catalog, Stack::new(offer.item, offer.count));
        if !left.is_empty() {
            self.drops.toss(left, door);
            self.said
                .push("Рюкзак полон: покупка лежит за дверью лавки".into());
        }
    }

    /// Новость рассвета: в Городе — о сегодняшней редкости, дома — о товаре в лавке разведчика, если
    /// рыбок на него хватает. Мир сервера о лавках молчит. В главе тоже не до них: ждёт котолёт, а разведчик в Снегу.
    pub(super) fn shop_news(&self) -> Option<String> {
        if self.is_hosted() || self.is_story() {
            return None;
        }
        let day = self.clock.day;
        match self.land.biome {
            Biome::City => rarity(day).map(|(_, offer, place)| {
                let what = self.pack_words(offer.item, offer.count);
                format!("Сегодня {place} редкость: {what}!")
            }),
            Biome::Meadow => {
                let houses = self.land.houses.iter().map(|lot| &lot.house);
                let mut shops = houses.filter(|house| home_shop(house, Biome::Meadow).is_some());
                let host = NPCS[shops.next()?.kind.owner()?].name;
                let offer = offer(Fixture::Counter(Shop::Home), day)?;
                let enough = |fish: i64| fish >= offer.price.into();
                self.purse.fish.is_some_and(enough).then(|| {
                    format!(
                        "Лавка в Мурграде: сегодня {} за {}. Хозяин — {host}.",
                        self.pack_words(offer.item, offer.count),
                        price_words(offer.price)
                    )
                })
            }
            _ => None,
        }
    }

    /// Когда в Городе ближайшая редкость, что это и в какой лавке.
    pub(super) fn rarity_words(&self) -> String {
        let today = self.clock.day;
        let next = (today.max(RARE_EVERY) + RARE_EVERY - 1) / RARE_EVERY * RARE_EVERY;
        let Some(&(_, offer, place)) = rarity(next) else {
            return String::new();
        };
        let what = self.pack_words(offer.item, offer.count);
        let when: String = match next - today {
            0 => return format!("Сегодня в Городе редкость: {what} — {place}!"),
            1 => "Завтра".into(),
            wait => format!("Через {wait} {}", plural(wait, ["день", "дня", "дней"])),
        };
        format!("{when} в Городе редкость: {what} — {place}.")
    }
}
