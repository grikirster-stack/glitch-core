//! Продажа (`Stall._sell` из scripts/machines/stall.gd) и продавец за стойкой
//! (scripts/machines/work_seller.gd).

use super::{
    super::{household::TRADE, Duty, GameWorld, Why},
    words::{self, FAR},
    Guest, Step, MEETS,
};
use crate::{
    catalog::balance::{STALL_GREEN, STALL_SELLER_SERVE, STALL_SERVE},
    echo::song::Shape,
    fair::Lane,
    sound::Sound,
    world::{building::is_fair_neighbor, Cause},
};
use alloc::format;
use core::mem::replace;

/// Из чьих лап товар.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Hands {
    /// Покупатель взял сам.
    Guest,
    Seller,
    Hero,
}

impl GameWorld {
    /// Покупатели берут товар из сундуков сами, первый в очереди первым. При продавце заказ отдаёт он.
    pub(super) fn serve_from_chest(&mut self, i: usize, owner: i64) {
        if self.stall_mut(i).remote || self.has_seller(i) {
            return;
        }
        let waits = |guest: &Guest| guest.step == Step::Waits && guest.timer >= STALL_SERVE;
        for n in 0..self.stall_mut(i).queue.len() {
            let guest = self.stall_mut(i).queue[n];
            if waits(&guest) && self.take_goods(i, &guest.ware) {
                return self.sell(i, owner, n, Hands::Guest);
            }
        }
    }

    /// Рыбки — хозяину или тому, кто отдал товар из лап, сердечко — прилавку. Выручку продавца кладут в
    /// копилку: из неё работники берут рыбку за смену.
    fn sell(&mut self, i: usize, owner: i64, n: usize, hands: Hands) {
        let guest = self.stall_mut(i).queue[n];
        let green = guest.share() > STALL_GREEN;
        let by_seller = hands == Hands::Seller;
        let farm = self.household_mut(owner);
        let is_opening = farm.sold == 0;
        let sale = farm.sell(guest.ware, green, by_seller);
        let (hearts, streak) = (farm.hearts, farm.streak);
        let stall = self.stall_mut(i);
        stall.queue[n].leave(if green { Step::Pleased } else { Step::Paid });
        stall.queue[n].paid = sale.fish;
        (stall.hearts, stall.streak) = (hearts, streak);
        let mut left = sale.fish;
        if by_seller {
            left = self.bank(self.linked_pail(i), Some(owner), left, false);
            let is_told = left == sale.fish || owner != self.uid;
            if !is_told && !replace(&mut self.lessons.farm.till, true) {
                self.said.push(words::TILL.into());
            }
        }
        let is_ours = owner == self.uid;
        if is_ours || hands == Hands::Hero {
            self.purse.earn(left, Cause::Stall);
        }
        // Продажа из лап — труд хозяина, а не двора: в зачёт ярмарки она не идёт.
        if hands != Hands::Hero {
            let kept = sale.fish - if is_ours { 0 } else { left };
            self.note_income(Some(owner), Lane::Stall, kept);
            self.credit(i, Shape::Market);
        }
        if is_ours || hands != Hands::Hero {
            self.note_fish(Some(owner), TRADE, sale.fish);
        }
        let pitch = 1. + 0.06 * streak.min(8) as f64;
        self.hear_place(i, Sound::Coin, -9., pitch);
        let words = self.sale_words(owner, &sale, guest.ware.item, green, is_opening);
        if hands == Hands::Hero {
            let thanks = || (!is_ours).then(|| words::thanks(&guest));
            self.said.extend(words.or_else(thanks));
        } else if let Some(words) = words {
            self.tell(Some(owner), words);
        }
    }

    /// E у прилавка: отдать товар из рюкзака тому, кто его ждёт, а нечего — узнать, что просят и что
    /// спросят завтра.
    pub(in crate::world::work) fn visit_stall(&mut self, i: usize) {
        // Соседу по ярмарке товар из лап не нужен: он торгует своим.
        let owner = self
            .place(i)
            .owner
            .filter(|&owner| !is_fair_neighbor(owner));
        if let (Some(n), Some(owner)) = (self.handout(i), owner) {
            let ware = self.stall_mut(i).queue[n].ware;
            self.bag.remove(ware.item, ware.count);
            return self.sell(i, owner, n, Hands::Hero);
        }
        self.greet(i);
        let status = self.stall_status(i);
        self.said.extend(status);
        let is_ours = self.place(i).owner == Some(self.uid);
        if is_ours && self.far_harvest(i).is_some() {
            self.said.push(format!("Совет: {FAR}."));
        }
    }

    /// Кому из очереди котик отдаст товар из рюкзака прямо сейчас.
    pub(super) fn handout(&self, i: usize) -> Option<usize> {
        let stall = self.stall(i)?;
        let has = |guest: &Guest| self.bag.count_of(guest.ware.item) >= guest.ware.count;
        let mut queue = stall.queue.iter();
        let found = queue.position(|guest| guest.is_queued() && has(guest));
        found.filter(|_| stall.is_hiring())
    }

    // ------------------------------------------------------------------ ПРОДАВЕЦ

    /// Продавец за прилавком или идёт к нему.
    pub(in crate::world::work) fn has_seller(&self, i: usize) -> bool {
        let place = self.place(i);
        place.worker.is_some() && matches!(place.duty, Duty::Idle | Duty::Works | Duty::Comes)
    }

    /// Дело есть, когда заказ пришедшего лежит в сундуке рядом.
    pub(in crate::world::work) fn seller_why(&self, i: usize) -> Option<Why> {
        let stall = self.stall(i)?;
        if !self.is_hiring(i) {
            Some(Why::Nothing)
        } else if self.servable(i, true).is_some() {
            None
        } else if stall.waiting().is_none() {
            Some(Why::Nothing)
        } else {
            Some(Why::NoSource)
        }
    }

    pub(in crate::world::work) fn go_selling(&mut self, i: usize) {
        if let Some(why) = self.seller_why(i) {
            return self.turn_to(i, Duty::Idle, Some(why));
        }
        let Some(n) = self.servable(i, false) else {
            // Покупатель ещё подходит.
            self.turn_to(i, Duty::Idle, None);
            self.place_mut(i).timer = MEETS;
            return;
        };
        let stall = self.stall_mut(i);
        let guest = stall.queue[n];
        stall.serving = Some((guest.who, guest.ware.item));
        self.set_out(i, (0, 0));
        self.leave(i, STALL_SELLER_SERVE);
    }

    /// Отдал заказ: товар из сундука, рыбки в копилку, сердечко прилавку.
    pub(in crate::world::work) fn finish_sale(&mut self, i: usize) {
        let owner = self.place(i).owner;
        let stall = self.stall_mut(i);
        let served = stall.serving.take().map(|(who, _)| who);
        let mut queue = stall.queue.iter();
        let guest = queue.position(|guest| {
            // Пока он подавал, покупатель мог уйти.
            guest.step == Step::Waits && served == Some(guest.who)
        });
        let (Some(n), Some(owner)) = (guest, owner) else {
            return;
        };
        let ware = stall.queue[n].ware;
        if owner != self.uid && !self.has_till(i, owner, ware.price) {
            return self.stall_mut(i).queue[n].leave(Step::Upset);
        }
        if self.take_goods(i, &ware) {
            self.sell(i, owner, n, Hands::Seller);
            self.count_moved(i, 1);
        }
    }

    /// Влезет ли выручка в копилки. Хозяина в игре нет, и отдать остаток некому.
    fn has_till(&self, i: usize, owner: i64, price: i32) -> bool {
        let farm = self.household(owner);
        let fish = farm.map_or(0, |farm| farm.price_halves(price, true) / 2);
        let room: i32 = self.pails(Some(owner)).map(|(_, pail)| pail.room()).sum();
        self.linked_pail(i).is_some() && i64::from(room) >= fish
    }
}
