//! Почтовая площадка (scripts/machines/mail_pad.gd): что она показывает на доске, рыбки в ящике и что
//! делает клавиша E.

use super::{
    super::{
        gap, household::MAIL, market::Shelf, nick_of, owner_of, save_owner, GameWorld, Variant,
    },
    launch_fuel, payout, words, Address, Parcel,
};
use crate::{
    catalog::balance::{MAIL_FLY_TIME, MAIL_STOCK_CELLS, MAIL_TILL},
    fair::Lane,
    sound::Sound,
    state::State,
    terrain::Biome,
    world::{
        building::{is_fair_neighbor, Chest},
        power::tick,
        Work, STEP,
    },
};
use alloc::{string::String, vec::Vec};
use core::cmp::Ordering;

/// Раз в столько секунд площадка оглядывается, а раз в столько взглядов — ещё и вокруг: нет ли места в
/// копилке, не лежит ли заказанное в дальних сундуках.
const LOOKS: f64 = 0.5;
const ROUNDS: i32 = 4;

/// Что мешает площадке работать (`MailPad.Why`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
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
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Offer {
    pub parcel: Parcel,
    /// Чей значок на доске: у заказа из другого мира это край, где тот мир лежит.
    pub land: Biome,
    /// Уже лежит в сундуках рядом.
    pub is_ready: bool,
    /// Лежит в сундуках хозяйства, но дальше: осталось донести.
    pub is_stored: bool,
    /// Платят больше обычного или меньше.
    pub price: Ordering,
}

/// Почтовая площадка. Почту она показывает такой, какой видела её в последний взгляд.
#[derive(Clone, Debug, Default, PartialEq, State)]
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

/// Дошёл ли счётчик взглядов. Дошёл — считает заново.
fn countdown(left: &mut i32) -> bool {
    *left -= 1;
    let is_due = *left <= 0;
    if is_due {
        *left = ROUNDS;
    }
    is_due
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

    /// Летает ли с неё ракета: запасная и ничья площадки закрыты.
    pub(in crate::world::work) fn is_open(&self) -> bool {
        matches!(self.service, Service::Works | Service::NoChest)
    }

    /// Рыбки в ящике ждут котика с этим номером: кнопка «забрать» площадку не снимет.
    pub fn has_fish(&self, uid: i64) -> bool {
        self.till > 0 && self.is_open() && self.owner == Some(uid)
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
                row.land as i64,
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

    pub(super) fn pad_mut(&mut self, i: usize) -> &mut Pad {
        match &mut self.buildings[i].work {
            Work::Mail(pad) => pad,
            other => unreachable!("не площадка: {other:?}"),
        }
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
                let dawn = self.send_rocket(owner, self.clock.day, &chests);
                self.greet_rocket(i, owner, &dawn);
                self.pad_mut(i).banks = 0;
            }
            if countdown(&mut self.pad_mut(i).banks) {
                self.empty_till(i, owner);
            }
            self.unload_inbox(i, owner, &chests);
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
        let land = |parcel: &Parcel| match parcel.to {
            Address::Land(land) => land,
            Address::World(id) => self.sister(id).map_or(Biome::Meadow, |sister| sister.biome),
        };
        let lands: Vec<Biome> = parcels.iter().map(land).collect();
        let mail = self.mail_mut(owner);
        let mut spent = launch_fuel();
        let rows = parcels.into_iter().zip(lands).zip(ready);
        let rows = rows.map(|((parcel, land), is_ready)| {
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
                land,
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
    pub(super) fn fill_till(&mut self, owner: i64) {
        let mail = self.mail_mut(owner);
        let room = MAIL_TILL - mail.till;
        let mut earned = room.min(mail.waiting);
        if is_fair_neighbor(owner) {
            earned = earned.min(mail.drip);
            mail.drip -= earned;
        }
        let bartered = (room - earned).min(mail.bartered);
        mail.waiting -= earned;
        mail.bartered -= bartered;
        mail.till += earned + bartered;
        self.note_fish(Some(owner), MAIL, earned);
        self.note_income(Some(owner), Lane::Mail, earned);
    }

    // ------------------------------------------------------------------ ИГРОК

    /// Клавиша E: забрать рыбок из ящика, а нет их — узнать, что просят края, по заказу за нажатие
    /// (`MailPad.interact`).
    pub(in crate::world::work) fn visit_pad(&mut self, i: usize) {
        let pad = self.pad_mut(i);
        let (Service::Works | Service::NoChest, Some(owner)) = (pad.service, pad.owner) else {
            let words = words::closed(pad.service);
            return self.said.push(words.into());
        };
        if owner == self.uid {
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
        let Some(owner) = owner.filter(|&owner| owner == self.uid) else {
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
