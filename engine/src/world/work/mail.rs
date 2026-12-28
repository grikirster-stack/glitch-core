//! Почтовая ракета (scripts/world/mail.gd, scripts/machines/mail_pad.gd). На доске площадки — заказы трёх
//! других краёв. На рассвете ракета берёт заказанное из сундуков рядом и улетает, а на следующем
//! возвращается с рыбками и письмом. Спрос живой: что возят, то дешевеет, остальное дорожает.
//!
//! Миры созвездия присылают свои заказы по сети. Пока её нет, эти заказы ядро пропускает.

mod dawn;
mod pad;
mod words;

pub use pad::{Offer, Pad, Service};

use super::{
    household::{table, NOWHERE},
    market::Shelf,
    Cell, GameWorld, Variant,
};
use crate::{
    brew,
    catalog::{
        balance::{
            MAIL_DEMAND_DROP, MAIL_DEMAND_MAX, MAIL_DEMAND_MIN, MAIL_DEMAND_RISE, MAIL_FUEL,
            MAIL_ORDERS, MAIL_TILL, MAIL_TRUST, MAIL_TRUST_K,
        },
        Item,
    },
    godot::Dictionary,
    math::{ceil, floor, round},
    rng::Rng,
    state::State,
    terrain::Biome,
    world::{building::is_fair_neighbor, quests::local},
};
use alloc::{string::String, vec::Vec};

const BOARD: usize = MAIL_ORDERS as usize;
/// Рыбок за любой заказ, пока край не доверяет больше.
const PAY: f64 = 4.;

/// Чего просит край и сколько.
fn wants(land: Biome) -> [(Item, u32); 3] {
    match land {
        Biome::Meadow => [
            (Item::CRYSTAL, 10),
            (Item::IRON_INGOT, 6),
            (Item::GLASS, 20),
        ],
        Biome::Snow => [(Item::LOG, 30), (Item::COAL, 20), (Item::APPLE, 20)],
        Biome::Mushroom => [(Item::STONE, 38), (Item::COPPER_INGOT, 9), (Item::LAMP, 7)],
        Biome::City => [(Item::APPLE, 20), (Item::CHERRY, 20), (Item::FLOWER, 30)],
        Biome::Mountains => [(Item::APPLE, 20), (Item::LOG, 30), (Item::COAL, 20)],
        Biome::Hell => [(Item::LAMP, 7), (Item::GLASS, 20), (Item::STONE, 38)],
        Biome::Forest => [(Item::LAMP, 7), (Item::IRON_INGOT, 6), (Item::GLASS, 20)],
        Biome::Bones => [(Item::LOG, 30), (Item::LAMP, 7), (Item::APPLE, 20)],
    }
}

/// Заказ: какому краю, что, сколько и за сколько рыбок.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Parcel {
    pub to: Biome,
    pub item: Item,
    pub count: u32,
    pub price: i32,
}

/// Почта хозяйства, одна на все площадки (`Mail.state`).
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Mail {
    /// На какой день составлены заказы. −1 — площадки ещё не было.
    day: i64,
    parcels: Vec<Parcel>,
    /// Ракета в пути, и столько рыбок она привезёт.
    away: bool,
    due: i32,
    /// Края рейса: первый пришлёт письмо.
    from: Vec<Biome>,
    /// Она везёт зелье, и письмо будет о нём.
    brewed: bool,
    /// Рыбки в почтовом ящике и те, что ждут места в нём.
    till: i32,
    waiting: i32,
    bartered: i32,
    /// Почта соседа по ярмарке зачисляет заработанное не разом: столько ещё можно в эту смену.
    drip: i32,
    /// Во сколько раз дороже или дешевле обычного платят за каждую вещь.
    demand: Vec<(Item, f64)>,
    /// Сколько заказов края уже улетело. По именам из файла: там бывают и миры созвездия.
    trust: Vec<(String, i64)>,
    /// Площадка, которая работает. Остальные площадки хозяина — запасные.
    cell: Option<Cell>,
    flights: i64,
    /// В какой день край последний раз просил зелий. −1 — ещё не просил.
    potion: i64,
    rest: Variant,
}

fn is_potion(item: Item) -> bool {
    Biome::ALL.iter().any(|&land| brew::potion(land) == item)
}

/// Во сколько раз крупнее заказы края, который выполнил столько.
fn growth(trust: i64) -> f64 {
    let level = MAIL_TRUST.iter().filter(|&&need| trust >= need.into());
    MAIL_TRUST_K[level.count()]
}

/// Сколько рыбок заплатят при таком спросе.
fn payout(price: i32, demand: f64) -> i32 {
    round(f64::from(price) * demand).max(1)
}

fn dearer(demand: f64) -> f64 {
    (demand + MAIL_DEMAND_RISE).min(MAIL_DEMAND_MAX)
}

fn cheaper(demand: f64) -> f64 {
    (demand * MAIL_DEMAND_DROP).max(MAIL_DEMAND_MIN)
}

impl Parcel {
    fn read(row: &Variant) -> Option<Self> {
        let row = row.as_array()?;
        let number = |i: usize| row.get(i)?.as_int();
        let to = Biome::ALL.into_iter();
        let mut to = to.filter(|land| row.first().and_then(Variant::as_str) == Some(land.id()));
        Some(Self {
            to: to.next()?,
            item: Some(super::super::item(number(1)?)).filter(|&item| item != Item::NONE)?,
            count: number(2)?.clamp(1, 99) as u32,
            price: number(3)?.clamp(0, 99) as i32,
        })
    }

    fn save(&self) -> Variant {
        let numbers = [self.item.0.into(), i64::from(self.count), self.price.into()];
        let numbers = numbers.map(Variant::Int).into_iter();
        [self.to.id().into()].into_iter().chain(numbers).collect()
    }
}

impl Default for Mail {
    /// Почта, у которой ещё не было площадки (`Mail.fresh`).
    fn default() -> Self {
        Self::read(&table([
            ("day", (-1).into()),
            ("barter_waiting", 0.into()),
            ("inbox", Variant::Array(Vec::new())),
            ("news", Variant::Array(Vec::new())),
        ]))
    }
}

fn land_of(name: &str) -> Option<Biome> {
    Biome::ALL.into_iter().find(|land| land.id() == name)
}

impl Mail {
    pub(super) fn read(saved: &Variant) -> Self {
        let number = |key, most: i32| saved.int(key, 0).clamp(0, most.into()) as i32;
        let pairs = |key| {
            let pairs = saved.get(key).and_then(Variant::as_dictionary);
            pairs.map(|pairs| &pairs.0[..]).unwrap_or_default().iter()
        };
        let demand = pairs("demand").filter_map(|(item, demand)| {
            let demand = demand.as_float()?.clamp(MAIL_DEMAND_MIN, MAIL_DEMAND_MAX);
            Some((super::super::item(item.as_int()?), demand))
        });
        let trust = pairs("trust").filter_map(|(land, count)| {
            let count = count.as_int()?.clamp(0, 9999);
            Some((land.as_str()?.into(), count))
        });
        let from = saved.list("from").iter().filter_map(Variant::as_str);
        let parcels = saved.list("orders").iter().filter_map(Parcel::read);
        Self {
            day: saved.int("day", -1),
            parcels: parcels.take(BOARD).collect(),
            away: saved.flag("away", false),
            due: number("due", 999),
            from: from.filter_map(land_of).collect(),
            brewed: saved.flag("brewed", false),
            till: number("till", MAIL_TILL),
            waiting: number("waiting", i32::MAX),
            bartered: number("barter_waiting", i32::MAX),
            drip: number("drip_left", 999),
            demand: demand.collect(),
            trust: trust.collect(),
            cell: saved.get("cell").and_then(super::super::cell),
            flights: saved.int("sent", 0).max(0),
            potion: saved.int("potion", -1).max(-1),
            rest: saved.clone(),
        }
    }

    pub(super) fn save(&self) -> Variant {
        let demand = self.demand.iter();
        let demand = demand.map(|&(item, demand)| (i64::from(item.0).into(), demand.into()));
        let trust = self.trust.iter();
        let trust = trust.map(|(land, count)| (land.as_str().into(), (*count).into()));
        let mut file = self.rest.clone();
        file.set("day", self.day);
        file.set(
            "orders",
            self.parcels.iter().map(Parcel::save).collect::<Variant>(),
        );
        file.set("away", self.away);
        file.set("due", self.due);
        file.set(
            "from",
            self.from.iter().map(|land| land.id()).collect::<Variant>(),
        );
        file.set("brewed", self.brewed);
        file.set("till", self.till);
        file.set("waiting", self.waiting);
        file.set("barter_waiting", self.bartered);
        file.set_or_drop("drip_left", Some(self.drip).filter(|&drip| drip > 0));
        file.set("demand", Variant::Dictionary(Dictionary(demand.collect())));
        file.set("trust", Variant::Dictionary(Dictionary(trust.collect())));
        file.set("cell", self.cell.map_or(NOWHERE, Into::into));
        file.set("sent", self.flights);
        file.set("potion", self.potion);
        file
    }

    /// Сколько рыбок уже привезли рейсы и ждёт места в ящике, до одного зачёта (`mail_waiting`).
    pub(super) fn waits(&self) -> i32 {
        self.waiting
    }

    /// Ракета вернётся на рассвете: сколько рыбок и сколько их войдёт в ящик, если его не трогать
    /// (`scheduled_return`).
    pub(super) fn returns(&self, day: i64) -> Option<[i32; 2]> {
        let room = (MAIL_TILL - self.till - self.waiting).max(0);
        let room = (room - self.bartered).max(0);
        let is_due = self.away && self.day == day && self.due > 0;
        is_due.then(|| [self.due, self.due.min(room)])
    }

    /// Рыбки уже в кошельке: убрать их из ящика, из долга и из полёта.
    pub(super) fn drain(&mut self, mut count: i32) {
        for part in [
            &mut self.till,
            &mut self.waiting,
            &mut self.bartered,
            &mut self.due,
        ] {
            let used = count.min(*part);
            *part -= used;
            count -= used;
        }
    }

    fn demand(&self, item: Item) -> f64 {
        let known = self.demand.iter().find(|(known, _)| *known == item);
        known.map_or(1., |&(_, demand)| demand)
    }

    fn set_demand(&mut self, item: Item, demand: f64) {
        match self.demand.iter_mut().find(|(known, _)| *known == item) {
            Some((_, known)) => *known = demand,
            None => self.demand.push((item, demand)),
        }
    }

    /// Сколько заказов этого края уже улетело. `None` — ни одного.
    fn trust(&self, land: Biome) -> Option<i64> {
        let mut known = self.trust.iter();
        known.find_map(|(name, count)| (name == land.id()).then_some(*count))
    }

    /// Улетала ли в этот край хоть одна посылка.
    pub(super) fn has_sent(&self, land: Biome) -> bool {
        self.trust(land).is_some_and(|count| count > 0)
    }

    /// Посылка краю улетела. Возвращает, была ли она первой.
    fn note_parcel(&mut self, land: Biome) -> bool {
        match self.trust.iter_mut().find(|(name, _)| name == land.id()) {
            Some((_, count)) => {
                *count += 1;
                *count == 1
            }
            None => {
                self.trust.push((land.id().into(), 1));
                true
            }
        }
    }

    /// Привезённое дешевеет, остальное дорожает. Чего в этом краю не заказывают, то дороже обычного
    /// не станет.
    fn sway_demand(&mut self, home: Biome, sent: &[Item]) {
        let common = asked_for(home);
        for &item in &common {
            let demand = self.demand(item);
            let demand = if sent.contains(&item) {
                cheaper(demand)
            } else {
                dearer(demand)
            };
            self.set_demand(item, demand);
        }
        for (item, demand) in &mut self.demand {
            if !common.contains(item) {
                *demand = if sent.contains(item) {
                    cheaper(*demand)
                } else {
                    dearer(*demand).min(1.)
                };
            }
        }
        for &item in sent {
            if !self.demand.iter().any(|&(known, _)| known == item) {
                self.demand.push((item, cheaper(1.)));
            }
        }
    }

    /// Заказы дня: по одному от трёх краёв, и вещи в них разные. Чем больше доверия, тем крупнее заказ
    /// (`Mail.make_orders`).
    fn draw_parcels(&self, seed: i64, home: Biome) -> Vec<Parcel> {
        let mut rng = Rng::new(seed);
        let mut lands: Vec<Biome> = Biome::ALL.into();
        lands.retain(|&land| land != home);
        for i in (1..lands.len()).rev() {
            lands.swap(i, rng.pick(i + 1));
        }
        let mut parcels: Vec<Parcel> = Vec::new();
        for land in lands {
            if parcels.len() == BOARD {
                break;
            }
            let wants = wants(land);
            let start = rng.pick(wants.len());
            let mut wares = (0..wants.len()).map(|k| {
                let (item, count) = wants[(start + k) % wants.len()];
                (local(item, home), count)
            });
            let growth = growth(self.trust(land).unwrap_or(0));
            let ware = wares.find(|(item, _)| parcels.iter().all(|other| other.item != *item));
            parcels.extend(ware.map(|(item, count)| Parcel {
                to: land,
                item,
                count: ceil(f64::from(count) * growth) as u32,
                price: floor(PAY * growth),
            }));
        }
        parcels
    }
}

/// Всё, чего в этом краю могут попросить другие.
fn asked_for(home: Biome) -> Vec<Item> {
    let mut items = Vec::new();
    for land in Biome::ALL.into_iter().filter(|&land| land != home) {
        for (item, _) in wants(land) {
            let item = local(item, home);
            if !items.contains(&item) {
                items.push(item);
            }
        }
    }
    items
}

/// Уголь на старт: его заказам не отдают.
fn launch_fuel() -> Shelf {
    let mut shelf = Shelf::default();
    shelf.add(Item::COAL, MAIL_FUEL.into());
    shelf
}

/// Какую часть заработка почта соседа по ярмарке зачисляет за рассвет: половину, а нечётную рыбку — сразу.
fn drip_share(total: i32) -> i32 {
    (total.max(0) + 1) / 2
}

impl GameWorld {
    fn mail_mut(&mut self, owner: i64) -> &mut Mail {
        &mut self.household_mut(owner).mail
    }

    /// Сколько рыбок почта этого двора принесёт в новую смену: рейс вернётся, а в ящик войдёт, сколько есть места
    /// (`expected_route_payment`).
    pub(in crate::world) fn expected_fare(&self, owner: i64) -> i32 {
        let Some(mail) = self.household(owner).map(|farm| &farm.mail) else {
            return 0;
        };
        let mut fare = mail.waiting + if mail.away { mail.due } else { 0 };
        if is_fair_neighbor(owner) {
            fare = drip_share(fare);
        }
        fare.min(MAIL_TILL - mail.till)
    }
}
