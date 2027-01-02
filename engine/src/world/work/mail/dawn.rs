//! Рассвет на почте (`Mail.dawn` из scripts/world/mail.gd): ракета возвращается, берёт вчерашние заказы и
//! улетает, а на доске появляются новые.

use super::{
    super::{household::Missed, GameWorld},
    drip_share, is_potion, launch_fuel, payout, words, Address, Parcel, BOARD,
};
use crate::{
    brew,
    catalog::{
        balance::{MAIL_FUEL, MAIL_POTION_COUNT, MAIL_POTION_EVERY, MAIL_POTION_FISH, MAIL_TILL},
        Item,
    },
    hash,
    sound::Sound,
    terrain::Biome,
    world::building::is_fair_neighbor,
};
use alloc::{string::String, vec::Vec};

/// Первую посылку соседа собирают по заказам не старше стольких дней.
const DAYS_BACK: i64 = 40;

/// Что случилось на рассвете (`Mail.dawn`).
#[derive(Default)]
pub(super) struct Dawn {
    pub back: Option<i32>,
    pub letter: Option<(Address, String)>,
    pub sent: Vec<Parcel>,
    /// Края, которым посылка улетела впервые.
    pub first: Vec<Biome>,
    pub trouble: Option<Trouble>,
    /// Заработанное не поместилось в ящик.
    pub is_full: bool,
}

/// Почему ракета не улетела.
#[derive(Clone, Copy, Eq, PartialEq)]
pub(super) enum Trouble {
    Fuel,
    Full,
}

impl GameWorld {
    /// Какие заказы сундуки закрывают прямо сейчас. Вещь, которую просят двое, делится по порядку.
    pub(super) fn ready_parcels(&self, parcels: &[Parcel], chests: &[usize]) -> Vec<bool> {
        let mut spent = launch_fuel();
        let ready = parcels.iter().map(|&Parcel { item, count, .. }| {
            let is_ready = self.count_for_sale(chests, item) - spent.count(item) >= count.into();
            if is_ready {
                spent.add(item, count.into());
            }
            is_ready
        });
        ready.collect()
    }

    fn has_launch_fuel(&self, chests: &[usize]) -> bool {
        self.count_for_sale(chests, Item::COAL) >= MAIL_FUEL.into()
    }

    /// Ракета возвращается, забирает вчерашние заказы и улетает, а на доске появляются новые
    /// (`Mail.dawn`).
    pub(super) fn send_rocket(&mut self, owner: i64, day: i64, chests: &[usize]) -> Dawn {
        let home = self.fruits();
        let mut dawn = Dawn::default();
        let mail = self.mail_mut(owner);
        let is_new = mail.day < 0;
        if core::mem::take(&mut mail.away) {
            let due = core::mem::take(&mut mail.due);
            mail.waiting = mail.waiting.saturating_add(due);
            dawn.back = Some(due);
            let is_brew = core::mem::take(&mut mail.brewed);
            let from = core::mem::take(&mut mail.from).first().copied();
            let from = from.map(|from| (from, mail.trust(from).unwrap_or(1) - 1));
            dawn.letter = from.map(|(from, turn)| {
                let words = match from {
                    Address::Land(_) if is_brew => words::BREW_LETTER.into(),
                    Address::Land(land) => words::letter(land, turn).into(),
                    Address::World(id) => self.world_letter(id, turn),
                };
                (from, words)
            });
        }
        let mail = self.mail_mut(owner);
        if is_fair_neighbor(owner) {
            mail.drip = drip_share(mail.waiting);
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
        let seed = self.mail_seed(owner, day);
        let is_known = self.secret.known;
        let sisters = self.sisters.clone();
        let sent: Vec<Item> = dawn.sent.iter().map(|parcel| parcel.item).collect();
        let mail = self.mail_mut(owner);
        if is_new {
            mail.demand.clear();
        } else {
            mail.sway_demand(home, &sent);
        }
        mail.parcels = mail.draw_parcels(seed, home);
        // Последний заказ уступает место соседу другого мира, если он чего-то ждёт.
        let lands = &mail.parcels[..mail.parcels.len().min(BOARD - 1)];
        let taken: Vec<Item> = lands.iter().map(|parcel| parcel.item).collect();
        if let Some(parcel) = mail.world_parcel(&sisters, seed, &taken) {
            mail.parcels.truncate(BOARD - 1);
            mail.parcels.push(parcel);
        }
        // Рецепт края найден — раз в несколько дней первый край просит зелья вместо своего.
        let is_brew_due = mail.potion < 0 || day - mail.potion >= MAIL_POTION_EVERY.into();
        if let Some(first) = mail.parcels.first_mut().filter(|_| is_known && is_brew_due) {
            (first.item, first.count) = (brew::potion(home.biome), MAIL_POTION_COUNT as u32);
            first.price = MAIL_POTION_FISH;
            mail.potion = day;
        }
        mail.day = day;
        dawn
    }

    fn mail_seed(&self, owner: i64, day: i64) -> i64 {
        let numbers = [self.land.seed, owner, day].map(hash::int);
        hash::list(numbers.into_iter().chain([hash::text("mail")])).into()
    }

    /// Двор соседа встаёт сегодня, а посылку он собрал накануне: ракета уже в пути и вернётся на первом рассвете.
    /// Просили в тот день не то, что лежит в его сундуке, — на доске висели заказы одного из прошлых дней
    /// (`Mail.set_out`).
    pub(in crate::world) fn send_first_rocket(&mut self, owner: i64, store: usize) {
        let (day, home) = (self.clock.day, self.fruits());
        self.send_rocket(owner, day - 1, &[store]);
        for back in 2..DAYS_BACK {
            let parcels = self.mail_mut(owner).parcels.clone();
            if self.ready_parcels(&parcels, &[store]).contains(&true) {
                break;
            }
            let seed = self.mail_seed(owner, day - back);
            let mail = self.mail_mut(owner);
            mail.parcels = mail.draw_parcels(seed, home);
        }
        self.send_rocket(owner, day, &[store]);
    }

    /// Собранное — в ракету, и два угля на старт.
    fn load_rocket(&mut self, owner: i64, chests: &[usize], dawn: &mut Dawn) {
        self.mail_mut(owner).due = 0;
        for &Parcel {
            to,
            item,
            count,
            price,
            ..
        } in &dawn.sent
        {
            self.take_for_sale(chests, item, count);
            let mail = self.mail_mut(owner);
            mail.due += payout(price, mail.demand(item));
            // Отметки в книге товаров — только за края.
            if let (true, Address::Land(land)) = (mail.note_parcel(to), to) {
                dawn.first.push(land);
            }
            if mail.from.is_empty() {
                mail.brewed = is_potion(item);
            }
            mail.from.push(to);
        }
        self.take_for_sale(chests, Item::COAL, MAIL_FUEL as u32);
        let mail = self.mail_mut(owner);
        mail.away = true;
        mail.flights += 1;
    }

    /// Ракета улетела или вернулась: видно, слышно, и хозяину — строка.
    pub(super) fn greet_rocket(&mut self, i: usize, owner: i64, dawn: &Dawn) {
        let leaves = !dawn.sent.is_empty();
        let nick = self.pad_mut(i).nick.clone();
        self.post_parcels(owner, &nick, dawn);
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
    pub(in crate::world::work) fn mail_shortage(&self, owner: i64) -> Vec<Missed> {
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
            let have = (self.count_for_sale(&chests, item) - spent.count(item)).clamp(0, need);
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
}
