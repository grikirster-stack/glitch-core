//! Почтовая ракета (scripts/world/mail.gd, scripts/machines/mail_pad.gd). На доске площадки — заказы трёх
//! других краёв. На рассвете ракета берёт заказанное из сундуков рядом и улетает, а на следующем
//! возвращается с рыбками и письмом. Спрос живой: что возят, то дешевеет, остальное дорожает.
//!
//! Миры созвездия присылают свои заказы по сети. Пока её нет, всё о них лежит в файле нетронутым.

mod words;

use super::{
    gap,
    household::{table, Missed, MAIL, NOWHERE},
    market::Shelf,
    nick_of, owner_of, save_owner, Cell, GameWorld, Variant, SELF,
};
use crate::{
    brew,
    catalog::{
        balance::{
            MAIL_DEMAND_DROP, MAIL_DEMAND_MAX, MAIL_DEMAND_MIN, MAIL_DEMAND_RISE, MAIL_FLY_TIME,
            MAIL_FUEL, MAIL_ORDERS, MAIL_POTION_COUNT, MAIL_POTION_EVERY, MAIL_POTION_FISH,
            MAIL_STOCK_CELLS, MAIL_TILL, MAIL_TRUST, MAIL_TRUST_K,
        },
        Item,
    },
    godot::Dictionary,
    hash,
    math::{ceil, floor, round},
    rng::Rng,
    sound::Sound,
    terrain::Biome,
    world::{
        building::{is_fair_neighbor, Chest},
        power::tick,
        quests::local,
        Work, STEP,
    },
};
use alloc::{string::String, vec::Vec};
use core::cmp::Ordering;

const BOARD: usize = MAIL_ORDERS as usize;
/// Раз в столько секунд площадка оглядывается, а раз в столько взглядов — ещё и вокруг: нет ли места в
/// копилке, не лежит ли заказанное в дальних сундуках.
const LOOKS: f64 = 0.5;
const ROUNDS: i32 = 4;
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
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Parcel {
    pub to: Biome,
    pub item: Item,
    pub count: u32,
    pub price: i32,
}

/// Почта хозяйства, одна на все площадки (`Mail.state`).
#[derive(Clone, Debug, PartialEq)]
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

/// Что мешает площадке работать (`MailPad.Why`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum Service {
    Works,
    NoChest,
    /// Работает другая площадка хозяина.
    Spare,
    /// Ничья или только что поставлена.
    #[default]
    Nobody,
}

/// Строка доски: заказ с нынешней ценой и что о нём видно.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Offer {
    pub parcel: Parcel,
    /// Уже лежит в сундуках рядом.
    pub is_ready: bool,
    /// Лежит в сундуках хозяйства, но дальше: осталось донести.
    pub is_stored: bool,
    /// Платят больше обычного или меньше.
    pub price: Ordering,
}

/// Почтовая площадка. Почту она показывает такой, какой видела её в последний взгляд.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Pad {
    pub owner: Option<i64>,
    pub nick: String,
    pub service: Service,
    pub away: bool,
    pub till: i32,
    pub board: Vec<Offer>,
    /// Сколько ещё взлетать или садиться: единица — только начала.
    pub flight: f64,
    pub rises: bool,
    look: f64,
    /// Через сколько взглядов рыбки пойдут в копилку, а заказанное поищут по дальним сундукам.
    banks: i32,
    counts: i32,
    /// Сколько заказанного лежало там в прошлый раз.
    stock: Shelf,
    /// О скольких заказах уже рассказали.
    told: usize,
}

/// Что случилось на рассвете (`Mail.dawn`).
#[derive(Default)]
struct Dawn {
    back: Option<i32>,
    letter: Option<(Biome, &'static str)>,
    sent: Vec<Parcel>,
    /// Края, которым посылка улетела впервые.
    first: Vec<Biome>,
    trouble: Option<Trouble>,
    /// Заработанное не поместилось в ящик.
    is_full: bool,
}

/// Почему ракета не улетела.
#[derive(Clone, Copy, Eq, PartialEq)]
enum Trouble {
    Fuel,
    Full,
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
        file.set("demand", Variant::Dictionary(Dictionary(demand.collect())));
        file.set("trust", Variant::Dictionary(Dictionary(trust.collect())));
        file.set("cell", self.cell.map_or(NOWHERE, Into::into));
        file.set("sent", self.flights);
        file.set("potion", self.potion);
        file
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

impl Pad {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        Self {
            owner: owner_of(saved),
            nick: nick_of(saved),
            ..Self::default()
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        save_owner(file, self.owner, &self.nick);
    }

    /// Площадка соседа по ярмарке.
    pub fn is_neighbors(&self) -> bool {
        self.owner.is_some_and(is_fair_neighbor)
    }

    /// Рыбки в ящике ждут этого котика: кнопка «забрать» площадку не снимет.
    pub fn has_fish(&self) -> bool {
        let works = matches!(self.service, Service::Works | Service::NoChest);
        self.till > 0 && works && self.owner == Some(SELF)
    }

    /// Площадка в числах: по ним её сверяют с игрой.
    pub fn numbers(&self) -> Vec<i64> {
        let head = [
            self.service as i64,
            self.away.into(),
            self.till.into(),
            self.flight.to_bits() as i64,
            (self.rises && self.flight > 0.).into(),
            self.look.to_bits() as i64,
            self.banks.into(),
            self.counts.into(),
            self.told as i64,
        ];
        let rows = self.board.iter().flat_map(|row| {
            [
                row.parcel.to as i64,
                row.parcel.item.0.into(),
                row.parcel.count.into(),
                row.parcel.price.into(),
                row.is_ready.into(),
                row.is_stored.into(),
                row.price as i64,
            ]
        });
        head.into_iter().chain(rows).collect()
    }
}

impl GameWorld {
    /// Почтовая площадка под этим номером постройки.
    pub fn mail_pad(&self, i: usize) -> Option<&Pad> {
        match &self.buildings.get(i)?.work {
            Work::Mail(pad) => Some(pad),
            _ => None,
        }
    }

    fn pad_mut(&mut self, i: usize) -> &mut Pad {
        match &mut self.buildings[i].work {
            Work::Mail(pad) => pad,
            other => unreachable!("не площадка: {other:?}"),
        }
    }

    fn mail_mut(&mut self, owner: i64) -> &mut Mail {
        &mut self.household_mut(owner).mail
    }

    /// Работает одна площадка хозяина — та, что поставлена первой.
    fn claims_mail(&mut self, i: usize, owner: i64) -> bool {
        let cell = self.buildings[i].cell;
        let known = self.mail_mut(owner).cell.filter(|&known| known != cell);
        let other = known.and_then(|known| self.mail_pad(self.building_at(known)?));
        let is_taken = other.is_some_and(|other| other.owner == Some(owner));
        if !is_taken {
            self.mail_mut(owner).cell = Some(cell);
        }
        !is_taken
    }

    // ------------------------------------------------------------------ ПЛОЩАДКА

    /// Шаг площадки (`MailPad._process`).
    pub(in crate::world) fn run_pad(&mut self, i: usize) {
        let pad = self.pad_mut(i);
        pad.flight = (pad.flight - STEP / MAIL_FLY_TIME).max(0.);
        if tick(&mut pad.look, LOOKS) {
            self.watch_pad(i);
        }
    }

    /// Не пора ли ракете лететь, рыбкам — в копилку и что показать на доске (`MailPad._refresh`).
    fn watch_pad(&mut self, i: usize) {
        let Some(owner) = self.pad_mut(i).owner else {
            self.pad_mut(i).service = Service::Nobody;
            return;
        };
        let chests = self.open_stores(self.buildings[i].cell, owner);
        let is_main = self.claims_mail(i, owner);
        let mut board = Vec::new();
        if is_main {
            if self.mail_mut(owner).day != self.clock.day && !self.clock.is_night() {
                if self.mail_mut(owner).till > 0 {
                    self.empty_till(i, owner);
                }
                let dawn = self.send_rocket(owner, &chests);
                self.greet_rocket(i, owner, &dawn);
                self.pad_mut(i).banks = 0;
            }
            if countdown(&mut self.pad_mut(i).banks) {
                self.empty_till(i, owner);
            }
            board = self.read_board(i, owner, &chests);
        }
        let mail = self.mail_mut(owner);
        let (away, till) = (mail.away, mail.till);
        let pad = self.pad_mut(i);
        (pad.away, pad.till, pad.board) = (away, till, board);
        pad.service = match is_main {
            true if chests.is_empty() => Service::NoChest,
            true => Service::Works,
            false => Service::Spare,
        };
    }

    fn read_board(&mut self, i: usize, owner: i64, chests: &[usize]) -> Vec<Offer> {
        let parcels = self.mail_mut(owner).parcels.clone();
        let ready = self.ready_parcels(&parcels, chests);
        if countdown(&mut self.pad_mut(i).counts) {
            let stock = self.farm_stock(i, owner, &parcels);
            self.pad_mut(i).stock = stock;
        }
        let stock = self.pad_mut(i).stock.clone();
        let mail = self.mail_mut(owner);
        let mut spent = launch_fuel();
        let rows = parcels.into_iter().zip(ready).map(|(parcel, is_ready)| {
            let Parcel { item, count, .. } = parcel;
            let demand = mail.demand(item);
            let enough = stock.count(item) - spent.count(item) >= count.into();
            if enough {
                spent.add(item, count.into());
            }
            Offer {
                parcel: Parcel {
                    price: payout(parcel.price, demand),
                    ..parcel
                },
                is_ready,
                is_stored: enough && !is_ready,
                price: match demand {
                    _ if demand > 1.05 => Ordering::Greater,
                    _ if demand < 0.95 => Ordering::Less,
                    _ => Ordering::Equal,
                },
            }
        });
        rows.collect()
    }

    /// Сколько заказанного лежит в сундуках хозяйства вокруг, и в дальних тоже.
    fn farm_stock(&self, i: usize, owner: i64, parcels: &[Parcel]) -> Shelf {
        let cell = self.buildings[i].cell;
        let near = self.buildings.iter().filter(|building| {
            let chest = building.chest.as_ref();
            let is_ours = |chest: &Chest| chest.owner.is_none_or(|whose| whose == owner);
            !building.permanent
                && chest.is_some_and(is_ours)
                && gap(building.cell, cell) <= MAIL_STOCK_CELLS
        });
        let near: Vec<_> = near.collect();
        let mut stock = Shelf::default();
        for parcel in parcels.iter().filter(|_| !near.is_empty()) {
            if stock.count(parcel.item) == 0 {
                let lies = near
                    .iter()
                    .map(|chest| i64::from(chest.count_of(parcel.item)));
                stock.add(parcel.item, lies.sum());
            }
        }
        stock
    }

    /// Рыбки из ящика — в копилку, в чьей зоне стоит площадка, а полна она — в другие. На их место
    /// ложатся те, что ждали.
    fn empty_till(&mut self, i: usize, owner: i64) {
        let held = self.mail_mut(owner).till;
        if held > 0 {
            let near = self.pail_over(self.buildings[i].cell, Some(owner));
            let left = self.bank(near, Some(owner), held, true);
            self.mail_mut(owner).till = left;
        }
        self.fill_till(owner);
    }

    /// Заработанное ложится в ящик, пока в нём есть место (`Mail.settle_till`).
    fn fill_till(&mut self, owner: i64) {
        let mail = self.mail_mut(owner);
        let room = MAIL_TILL - mail.till;
        let earned = room.min(mail.waiting);
        let bartered = (room - earned).min(mail.bartered);
        mail.waiting -= earned;
        mail.bartered -= bartered;
        mail.till += earned + bartered;
        self.note_fish(Some(owner), MAIL, earned);
    }

    // ------------------------------------------------------------------ РАССВЕТ

    /// Какие заказы сундуки закрывают прямо сейчас. Вещь, которую просят двое, делится по порядку.
    fn ready_parcels(&self, parcels: &[Parcel], chests: &[usize]) -> Vec<bool> {
        let mut spent = launch_fuel();
        let ready = parcels.iter().map(|&Parcel { item, count, .. }| {
            let is_ready = self.count_in(chests, item) - spent.count(item) >= count.into();
            if is_ready {
                spent.add(item, count.into());
            }
            is_ready
        });
        ready.collect()
    }

    fn has_launch_fuel(&self, chests: &[usize]) -> bool {
        self.count_in(chests, Item::COAL) >= MAIL_FUEL.into()
    }

    /// Ракета возвращается, забирает вчерашние заказы и улетает, а на доске появляются новые
    /// (`Mail.dawn`).
    fn send_rocket(&mut self, owner: i64, chests: &[usize]) -> Dawn {
        let (day, home) = (self.clock.day, self.land.biome);
        let mut dawn = Dawn::default();
        let mail = self.mail_mut(owner);
        let is_new = mail.day < 0;
        if core::mem::take(&mut mail.away) {
            let due = core::mem::take(&mut mail.due);
            mail.waiting = mail.waiting.saturating_add(due);
            dawn.back = Some(due);
            let is_brew = core::mem::take(&mut mail.brewed);
            dawn.letter = core::mem::take(&mut mail.from).first().map(|&land| {
                let turn = mail.trust(land).unwrap_or(1) - 1;
                let words = if is_brew {
                    words::BREW_LETTER
                } else {
                    words::letter(land, turn)
                };
                (land, words)
            });
        }
        self.fill_till(owner);
        let mail = self.mail_mut(owner);
        dawn.is_full = mail.waiting > 0;
        let (parcels, till) = (core::mem::take(&mut mail.parcels), mail.till);
        let ready = self.ready_parcels(&parcels, chests);
        if !is_new && ready.contains(&true) {
            if till >= MAIL_TILL {
                dawn.trouble = Some(Trouble::Full);
            } else if !self.has_launch_fuel(chests) {
                dawn.trouble = Some(Trouble::Fuel);
            } else {
                let ready = parcels
                    .into_iter()
                    .zip(ready)
                    .filter(|(_, is_ready)| *is_ready);
                dawn.sent = ready.map(|(parcel, _)| parcel).collect();
                self.load_rocket(owner, chests, &mut dawn);
            }
        }
        let numbers = [self.land.seed, owner, day].map(hash::int);
        let seed = hash::list(numbers.into_iter().chain([hash::text("mail")]));
        let is_known = self.secret.known;
        let sent: Vec<Item> = dawn.sent.iter().map(|parcel| parcel.item).collect();
        let mail = self.mail_mut(owner);
        if is_new {
            mail.demand.clear();
        } else {
            mail.sway_demand(home, &sent);
        }
        mail.parcels = mail.draw_parcels(seed.into(), home);
        // Рецепт края найден — раз в несколько дней первый край просит зелья вместо своего.
        let is_brew_due = mail.potion < 0 || day - mail.potion >= MAIL_POTION_EVERY.into();
        if let Some(first) = mail.parcels.first_mut().filter(|_| is_known && is_brew_due) {
            (first.item, first.count) = (brew::potion(home), MAIL_POTION_COUNT as u32);
            first.price = MAIL_POTION_FISH;
            mail.potion = day;
        }
        mail.day = day;
        dawn
    }

    /// Собранное — в ракету, и два угля на старт.
    fn load_rocket(&mut self, owner: i64, chests: &[usize], dawn: &mut Dawn) {
        self.mail_mut(owner).due = 0;
        for &Parcel {
            to,
            item,
            count,
            price,
        } in &dawn.sent
        {
            self.draw_from(chests, item, count);
            let mail = self.mail_mut(owner);
            mail.due += payout(price, mail.demand(item));
            if mail.note_parcel(to) && !dawn.first.contains(&to) {
                dawn.first.push(to);
            }
            if mail.from.is_empty() {
                mail.brewed = is_potion(item);
            }
            mail.from.push(to);
        }
        self.draw_from(chests, Item::COAL, MAIL_FUEL as u32);
        let mail = self.mail_mut(owner);
        mail.away = true;
        mail.flights += 1;
    }

    /// Ракета улетела или вернулась: видно, слышно, и хозяину — строка.
    fn greet_rocket(&mut self, i: usize, owner: i64, dawn: &Dawn) {
        let leaves = !dawn.sent.is_empty();
        if leaves || dawn.back.is_some() {
            let pad = self.pad_mut(i);
            (pad.flight, pad.rises) = (1., leaves);
            let cell = self.buildings[i].cell;
            if leaves {
                self.hear_at(cell, Sound::FireworkWhoosh, -8., 0.8);
            } else {
                self.hear_at(cell, Sound::Coin, -8., 0.9);
            }
        }
        if let Some(words) = self.dawn_words(dawn) {
            self.tell(Some(owner), words);
        }
    }

    /// Чего вчерашним заказам не хватило, чтобы улететь: вещь, сколько её и рыбок за заказ
    /// (`MailPad.short_of`). О нехватке угля площадка скажет сама.
    pub(super) fn mail_shortage(&self, owner: i64) -> Vec<Missed> {
        let mail = self.household(owner).map(|farm| &farm.mail);
        let Some(mail) = mail.filter(|mail| mail.day >= 0) else {
            return Vec::new();
        };
        let pad = mail.cell.filter(|&cell| {
            let pad = self.building_at(cell).and_then(|i| self.mail_pad(i));
            pad.is_some_and(|pad| pad.owner == Some(owner))
        });
        let Some(cell) = pad else {
            return Vec::new();
        };
        let chests = self.open_stores(cell, owner);
        let ready = self.ready_parcels(&mail.parcels, &chests);
        if ready.contains(&true) && !self.has_launch_fuel(&chests) {
            return Vec::new();
        }
        // Готовым заказам запас достаётся целиком, остальным — что осталось.
        let mut spent = launch_fuel();
        let (ready, short): (Vec<_>, Vec<_>) = mail
            .parcels
            .iter()
            .zip(ready)
            .partition(|(_, ready)| *ready);
        for (parcel, _) in ready {
            spent.add(parcel.item, parcel.count.into());
        }
        let mut out: Vec<Missed> = Vec::new();
        for (
            &Parcel {
                item, count, price, ..
            },
            _,
        ) in short
        {
            let need = i64::from(count);
            let have = (self.count_in(&chests, item) - spent.count(item)).clamp(0, need);
            spent.add(item, have);
            let fish = i64::from(payout(price, mail.demand(item)));
            match out.iter_mut().find(|row| row.item == item) {
                Some(row) => {
                    row.count += need - have;
                    row.fish += fish;
                }
                None => out.push(Missed {
                    item,
                    count: need - have,
                    fish,
                    guests: 0,
                }),
            }
        }
        out
    }

    // ------------------------------------------------------------------ ИГРОК

    /// Клавиша E: забрать рыбок из ящика, а нет их — узнать, что просят края, по заказу за нажатие
    /// (`MailPad.interact`).
    pub(super) fn visit_pad(&mut self, i: usize) {
        let pad = self.pad_mut(i);
        let (Service::Works | Service::NoChest, Some(owner)) = (pad.service, pad.owner) else {
            let words = words::closed(pad.service);
            return self.said.push(words.into());
        };
        if owner == SELF {
            self.fill_till(owner);
            let fish = self.mail_mut(owner).till;
            if fish > 0 {
                return self.take_till(i, owner, fish);
            }
        }
        let pad = self.pad_mut(i);
        let turn = pad.told;
        pad.told += 1;
        let words = self.mail_story(i, turn);
        self.said.extend(words);
    }

    fn take_till(&mut self, i: usize, owner: i64, fish: i32) {
        if !self.cash_out(&words::source(owner), fish) {
            return;
        }
        self.mail_mut(owner).till = 0;
        self.fill_till(owner);
        let left = self.mail_mut(owner).till;
        self.pad_mut(i).till = left;
        self.hear_at(self.buildings[i].cell, Sound::Coin, -8., 1.1);
        self.said.push(words::taken(fish));
    }

    /// Площадку снимают: рыбки из ящика — хозяину. Ракета вернётся на новую.
    pub(in crate::world) fn close_pad(&mut self, i: usize) {
        let cell = self.buildings[i].cell;
        let owner = self.pad_mut(i).owner;
        let Some(owner) = owner.filter(|&owner| owner == SELF) else {
            return;
        };
        let mail = self.mail_mut(owner);
        let fish = mail.till;
        let is_main = mail.cell == Some(cell);
        if fish > 0 && is_main && self.cash_out(&words::source(owner), fish) {
            self.mail_mut(owner).till = 0;
        }
    }
}

/// Дошёл ли счётчик взглядов. Дошёл — считает заново.
fn countdown(left: &mut i32) -> bool {
    *left -= 1;
    let is_due = *left <= 0;
    if is_due {
        *left = ROUNDS;
    }
    is_due
}
