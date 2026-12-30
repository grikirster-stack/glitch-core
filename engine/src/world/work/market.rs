//! Что покупают у прилавка и почём (scripts/world/farm.gd): товары края, заказы дня, сердечки, звёзды и
//! серия. Очередь и сами покупатели — в [`super::stall`].

use crate::{
    catalog::{balance::STALL_STREAK, Item},
    rng::Rng,
    state::State,
    terrain::Biome,
    world::Fruits,
    worldgen::PlantKind,
};
use alloc::vec::Vec;

/// Звёзд у прилавка.
pub const STARS: usize = 5;
/// Сердечек до каждой звезды: вторая — с четырёх, это день без ошибок.
const HEARTS: [i64; STARS] = [0, 4, 12, 24, 40];
/// Больше сердечек копить незачем.
pub(super) const MOST_HEARTS: i64 = HEARTS[STARS - 1];
/// Сколько рыбок готовы потратить четыре покупателя дня при стольких звёздах.
const BUDGETS: [[i32; 4]; STARS] = [
    [1, 1, 1, 1],
    [1, 1, 1, 2],
    [1, 1, 2, 2],
    [1, 2, 2, 2],
    [1, 2, 2, 2],
];
/// Каждый такой покупатель берёт то, что уже лежит у прилавка.
const FROM_SHELF: usize = 2;
/// Один товар за день просят не больше стольких раз.
const REPEATS: usize = 2;

/// Заказ: что, сколько и за сколько рыбок.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Ware {
    pub item: Item,
    pub count: u32,
    pub price: i32,
}

/// Где такой товар знают.
#[derive(Clone, Copy)]
enum Market {
    Everywhere,
    /// Где растёт каучук, яблони и пальмы: их плоды местными не заменить.
    Rubber,
    Apples,
    Palms,
}
use Market::*;

/// Товары: сколько, цена в рыбках и с какой звезды спрашивают. Цена — рыбка примерно за пятнадцать
/// секунд труда.
const GOODS: [(Item, u32, i32, usize, Market); 21] = [
    (Item::APPLE, 5, 1, 1, Everywhere),
    (Item::CHERRY, 5, 1, 1, Everywhere),
    (Item::FLOWER, 6, 1, 1, Everywhere),
    (Item::LOG, 8, 1, 1, Everywhere),
    (Item::COAL, 5, 1, 1, Everywhere),
    (Item::STONE, 8, 1, 1, Everywhere),
    (Item::GLASS, 5, 1, 2, Everywhere),
    (Item::COPPER_INGOT, 4, 2, 2, Everywhere),
    (Item::IRON_INGOT, 3, 2, 3, Everywhere),
    (Item::LAMP, 3, 2, 3, Everywhere),
    (Item::CRYSTAL, 5, 2, 3, Everywhere),
    (Item::PRISM, 3, 2, 4, Everywhere),
    (Item::MIRROR, 2, 2, 4, Everywhere),
    (Item::DOOR, 5, 2, 4, Everywhere),
    (Item::PIE, 2, 2, 3, Everywhere),
    (Item::BREAD, 2, 2, 3, Everywhere),
    (Item::APPLE_PIE, 2, 2, 3, Apples),
    (Item::COOKIE, 6, 2, 3, Palms),
    (Item::LATEX, 5, 1, 1, Rubber),
    (Item::SULFUR, 4, 2, 3, Everywhere),
    (Item::RUBBER, 4, 2, 4, Rubber),
];
/// Эти товары есть не у всех: за ними приходят, только когда они уже лежат в сундуке.
const SHELF_ONLY: [Item; 7] = [
    Item::LATEX,
    Item::SULFUR,
    Item::RUBBER,
    Item::PIE,
    Item::BREAD,
    Item::APPLE_PIE,
    Item::COOKIE,
];

/// Сколько чего лежит у прилавка.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Shelf(Vec<(Item, i64)>);

impl Shelf {
    pub fn add(&mut self, item: Item, count: i64) {
        match self.0.iter_mut().find(|(known, _)| *known == item) {
            Some((_, total)) => *total += count,
            None => self.0.push((item, count)),
        }
    }

    pub fn count(&self, item: Item) -> i64 {
        let known = self.0.iter().find(|(known, _)| *known == item);
        known.map_or(0, |&(_, count)| count)
    }

    fn holds(&self, ware: &Ware) -> bool {
        self.count(ware.item) >= ware.count.into()
    }
}

/// Где торгуют. Без каучукового дерева сок и резину там не просят.
#[derive(Clone, Copy, Debug)]
pub(super) struct Fields {
    pub fruits: Fruits,
    pub rubber: bool,
}

/// Товары края для хозяйства с таким числом звёзд и звезда, с которой их спрашивают. Плод заменяет
/// местный, одинаковые после замены сливаются.
pub(super) fn goods(land: Fields, stars: usize) -> Vec<(Ware, usize)> {
    let fruits = land.fruits;
    let mut out: Vec<(Ware, usize)> = Vec::new();
    for (item, count, price, star, market) in GOODS {
        let sold = match market {
            Everywhere => true,
            Rubber => land.rubber,
            Apples => fruits.has(Item::APPLE),
            Palms => fruits.has(Item::COCONUT),
        };
        let item = fruits.local(item);
        if star <= stars && sold && !out.iter().any(|(ware, _)| ware.item == item) {
            out.push((Ware { item, count, price }, star));
        }
    }
    out
}

/// Приходят ли за товаром, только когда он уже лежит в сундуке. В Городе пирог просят всегда: там
/// пекарня.
fn is_shelf_only(item: Item, biome: Biome) -> bool {
    SHELF_ONLY.contains(&item) && !(item == Item::PIE && biome == Biome::City)
}

/// Заказы дня. От сида зависит всё: тот же день — те же покупатели. `shelf` — что лежит у прилавка,
/// `known` — редкие товары, которые хозяину уже под силу.
pub(super) fn plan(
    seed: i64,
    stars: usize,
    land: Fields,
    shelf: &Shelf,
    known: &[Item],
) -> Vec<Ware> {
    let mut rng = Rng::new(seed);
    let pool = goods(land, stars).into_iter().map(|(ware, _)| ware);
    let pool: Vec<Ware> = pool.collect();
    let (mut left, mut used) = (shelf.clone(), Vec::new());
    let mut out = Vec::new();
    for (guest, budget) in BUDGETS[stars.clamp(1, STARS) - 1].into_iter().enumerate() {
        let is_asked = |ware: &&Ware| {
            !is_shelf_only(ware.item, land.fruits.biome)
                || known.contains(&ware.item)
                || left.holds(ware)
        };
        let is_fresh = |ware: &&Ware| repeats(&used, ware.item) < REPEATS;
        let asked = pool.iter().filter(is_asked).copied();
        let exact = pool.iter().filter(is_asked).filter(is_fresh);
        let mut fit: Vec<Ware> = exact.filter(|w| w.price == budget).copied().collect();
        if fit.is_empty() {
            fit = asked.filter(|ware| ware.price <= budget).collect();
        }
        if fit.is_empty() {
            continue;
        }
        if guest % FROM_SHELF == 0 && !left.0.is_empty() {
            let ready = ready_wares(&pool, &left, &used, budget);
            if !ready.is_empty() {
                fit = ready;
            }
        }
        let ware = fit[rng.pick(fit.len())];
        used.push(ware.item);
        if let Some((_, count)) = left.0.iter_mut().find(|(item, _)| *item == ware.item) {
            *count -= i64::from(ware.count);
        }
        out.push(ware);
    }
    // Дорогой заказ не всегда последний.
    for i in (1..out.len()).rev() {
        out.swap(i, rng.pick(i + 1));
    }
    out
}

fn repeats(used: &[Item], item: Item) -> usize {
    used.iter().filter(|&&other| other == item).count()
}

/// Что из запаса покупатель унесёт сразу: самое дорогое, на что ему хватит рыбок. А хватит на две
/// порции урожая — возьмёт двойную.
fn ready_wares(pool: &[Ware], left: &Shelf, used: &[Item], budget: i32) -> Vec<Ware> {
    let ready = |ware: &&Ware| {
        ware.price <= budget && left.holds(ware) && repeats(used, ware.item) < REPEATS
    };
    let ready: Vec<Ware> = pool.iter().filter(ready).copied().collect();
    let best = ready.iter().map(|ware| ware.price).max().unwrap_or(0);
    let ready = ready.into_iter().filter(|ware| ware.price == best);
    if best * 2 > budget {
        return ready.collect();
    }
    let twice = |ware: &Ware| Ware {
        count: ware.count * 2,
        price: ware.price * 2,
        ..*ware
    };
    let ready: Vec<Ware> = ready.collect();
    let crops = ready
        .iter()
        .filter(|ware| PlantKind::bears(ware.item))
        .map(twice);
    let double: Vec<Ware> = crops.filter(|ware| left.holds(ware)).collect();
    if double.is_empty() {
        ready
    } else {
        double
    }
}

/// Заказ за столько рыбок из того, что у хозяина уже есть: чего заказов в запасе больше. `spare` —
/// сколько у него вещи.
pub(super) fn carried(
    land: Fields,
    stars: usize,
    price: i32,
    spare: impl Fn(Item) -> i64,
    known: &[Item],
) -> Option<Ware> {
    let mut best: Option<(f64, Ware)> = None;
    for (ware, _) in goods(land, stars) {
        let rare = is_shelf_only(ware.item, land.fruits.biome) && !known.contains(&ware.item);
        let orders = spare(ware.item) as f64 / f64::from(ware.count);
        let better = best.map_or(orders >= 1., |(most, _)| orders > most);
        if ware.price == price && !rare && better {
            best = Some((orders, ware));
        }
    }
    best.map(|(_, ware)| ware)
}

/// До трёх разных вещей плана: частые первыми, при равенстве — как в плане.
pub(super) fn top_items(plan: &[Ware]) -> Vec<Item> {
    let mut items: Vec<(Item, usize)> = Vec::new();
    for ware in plan {
        match items.iter_mut().find(|(item, _)| *item == ware.item) {
            Some((_, count)) => *count += 1,
            None => items.push((ware.item, 1)),
        }
    }
    items.sort_by_key(|&(_, count)| core::cmp::Reverse(count));
    items.into_iter().map(|(item, _)| item).take(3).collect()
}

/// Сколько звёзд дают сердечки. Одна есть у всех.
pub fn stars(hearts: i64) -> usize {
    HEARTS.iter().filter(|&&need| hearts >= need).count().max(1)
}

/// Сколько сердечек до следующей звезды. `None` — звёзд уже пять.
pub(super) fn hearts_left(hearts: i64) -> Option<i64> {
    Some(HEARTS.get(stars(hearts))? - hearts)
}

/// Цена в половинах: трое довольных подряд платят в полтора раза больше, шестеро — вдвое. Продавец
/// выручит не больше, чем в полтора.
pub fn halves(streak: i64, by_seller: bool) -> i64 {
    let [some, many] = STALL_STREAK.map(i64::from);
    if streak >= many && !by_seller {
        4
    } else if streak >= some {
        3
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOTHING: [Item; 0] = [];
    const MEADOW: Fields = Fields {
        fruits: Fruits::usual(Biome::Meadow),
        rubber: true,
    };

    fn ware(item: Item, count: u32, price: i32) -> Ware {
        Ware { item, count, price }
    }

    #[test]
    fn a_land_sells_its_own_fruit() {
        let items = |land, stars| -> Vec<Item> {
            let goods = goods(land, stars).into_iter();
            goods.map(|(ware, _)| ware.item).collect()
        };
        let land = |biome| Fields {
            fruits: Fruits::usual(biome),
            rubber: false,
        };
        let snow = items(land(Biome::Snow), 1);
        assert_eq!(snow[0], Item::SEED_SPRUCE);
        assert!(!snow.contains(&Item::APPLE) && !snow.contains(&Item::LATEX));
        assert_eq!(items(MEADOW, 1).len(), 7);
        assert_eq!(items(MEADOW, STARS).len(), GOODS.len());
        assert!(!items(land(Biome::Meadow), STARS).contains(&Item::RUBBER));
        assert!(items(land(Biome::Bones), STARS).contains(&Item::COOKIE));
    }

    #[test]
    fn a_rich_guest_takes_two_portions_of_fruit() {
        let mut shelf = Shelf::default();
        shelf.add(Item::APPLE, 10);
        shelf.add(Item::STONE, 40);
        let pool: Vec<Ware> = goods(MEADOW, 4).into_iter().map(|w| w.0).collect();
        let ready = ready_wares(&pool, &shelf, &[], 2);
        assert_eq!(ready, [ware(Item::APPLE, 10, 2)]);
        // На одну рыбку — по порции, а яблок на третьего уже не хватит.
        let single = ready_wares(&pool, &shelf, &[Item::APPLE; 2], 1);
        assert_eq!(single, [ware(Item::STONE, 8, 1)]);
    }

    #[test]
    fn rare_goods_wait_for_the_shelf() {
        for seed in 0..200 {
            let day = plan(seed, STARS, MEADOW, &Shelf::default(), &NOTHING);
            assert!(day.iter().all(|ware| !SHELF_ONLY.contains(&ware.item)));
        }
        let mut shelf = Shelf::default();
        shelf.add(Item::PIE, 2);
        let asks = |seed| plan(seed, STARS, MEADOW, &shelf, &NOTHING);
        assert!((0..20).any(|seed| asks(seed).iter().any(|ware| ware.item == Item::PIE)));
    }

    #[test]
    fn the_first_guest_asks_for_what_is_carried() {
        let bag = |item| match item {
            Item::COAL => 10,
            Item::STONE => 24,
            Item::LOG => 7,
            _ => 0,
        };
        let order = carried(MEADOW, 1, 1, bag, &NOTHING);
        assert_eq!(order, Some(ware(Item::STONE, 8, 1)));
        assert_eq!(carried(MEADOW, 1, 1, |_| 4, &NOTHING), None);
    }

    #[test]
    fn stars_come_from_hearts() {
        assert_eq!([0, 3, 4, 12, 24, 40].map(stars), [1, 1, 2, 3, 4, 5]);
        assert_eq!(hearts_left(5), Some(7));
        assert_eq!(hearts_left(MOST_HEARTS), None);
        assert_eq!([2, 3, 6].map(|streak| halves(streak, false)), [2, 3, 4]);
        assert_eq!(halves(9, true), 3);
    }
}
