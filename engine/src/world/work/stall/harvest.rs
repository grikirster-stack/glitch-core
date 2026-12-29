//! Урожай, до которого прилавок не достаёт (`Stall.far_harvest` из scripts/machines/stall.gd): корзины
//! складывают плоды в ящики подальше, прилавок их не видит и просит камень. А не стоит он вовсе — урожай
//! копится зря.

use super::Trade;
use crate::{
    catalog::{balance::WORK_CHEST_CELLS, Item},
    world::{
        building::is_fair_neighbor,
        work::{gap, market, GameWorld, Household, Job, Workplace},
    },
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;
use core::cmp::Reverse;

/// Столько плодов вдали — уже потеря, а столько у самого прилавка — ещё нет.
const LOST: i64 = 60;
const NEAR: i64 = 10;
/// С этой звезды урожай берут двойной порцией. До неё камень и уголь с полки дают ту же выручку.
const RICH: usize = 3;
/// Покупателей за день.
const GUESTS: i64 = 4;

impl GameWorld {
    /// Ближний ящик своих корзин, где копится такой урожай. `None` — всё в порядке.
    pub(in crate::world::work) fn far_harvest(&self, i: usize) -> Option<usize> {
        let stall = self.stall(i)?;
        let owner = self.place(i).owner.filter(|_| stall.is_hiring())?;
        if is_fair_neighbor(owner) {
            return None;
        }
        let stars = market::stars(stall.hearts);
        let own = self.shelves(i);
        let crops = self.crops_on_sale(stars);
        let lies = |n: usize| self.pieces(n, &crops);
        if own.iter().map(|&n| lies(n)).sum::<i64>() >= NEAR {
            return None;
        }
        // У новичка платят по рыбке, а камень и уголь на полке уже есть: урожай выручки не прибавит.
        let goods = market::goods(self.land.biome, 1).into_iter();
        let plain = goods.flat_map(|(ware, _)| {
            let orders = |&n| self.pieces(n, &[ware.item]) / i64::from(ware.count);
            own.iter().map(orders).collect::<Vec<_>>()
        });
        if stars < RICH && plain.sum::<i64>() >= GUESTS {
            return None;
        }
        let mut far = self.harvest_chests(owner);
        far.retain(|n| !own.contains(n));
        let cell = self.buildings[i].cell;
        let away = |&n: &usize| gap(cell, self.buildings[n].cell);
        let heaps = far.iter().copied().filter(|&n| lies(n) * 2 >= LOST);
        let nearest = heaps.min_by_key(away);
        nearest.filter(|_| self.spare_crops(&far, &crops) >= LOST)
    }

    /// Прилавка у котика нет, а в ящиках его корзин копится такой урожай: самый полный из них.
    pub(in crate::world) fn idle_harvest(&self) -> Option<usize> {
        if self.has_built(Item::STALL) {
            return None;
        }
        let stars = self.household(self.uid).map_or(1, Household::stars);
        let (crops, chests) = (self.crops_on_sale(stars), self.harvest_chests(self.uid));
        let is_lost = self.spare_crops(&chests, &crops) >= LOST;
        let fullest = chests
            .into_iter()
            .min_by_key(|&n| Reverse(self.pieces(n, &crops)));
        fullest.filter(|_| is_lost)
    }

    /// Плоды, которые в этом краю спрашивают у прилавка с такими звёздами.
    fn crops_on_sale(&self, stars: usize) -> Vec<Item> {
        let goods = market::goods(self.land.biome, stars).into_iter();
        let crops = goods.map(|(ware, _)| ware.item);
        crops.filter(|&item| PlantKind::bears(item)).collect()
    }

    /// Сколько таких вещей лежит в ящике.
    fn pieces(&self, chest: usize, items: &[Item]) -> i64 {
        let chest = &self.buildings[chest];
        let counts = items.iter().map(|&item| i64::from(chest.count_of(item)));
        counts.sum()
    }

    /// Сколько плодов в этих ящиках можно продать. Чего ещё ждёт котолёт — это груз, а не товар.
    fn spare_crops(&self, chests: &[usize], crops: &[Item]) -> i64 {
        let spare = crops.iter().map(|&item| {
            let lies: i64 = chests.iter().map(|&n| self.pieces(n, &[item])).sum();
            let mut cargo = self.voyage.cargo.iter().filter(|line| line.item == item);
            let kept = cargo
                .next()
                .map_or(0, |line| line.need.saturating_sub(line.have));
            (lies - i64::from(kept)).max(0)
        });
        spare.sum()
    }

    /// Сундуки, куда складывают урожай корзины хозяина. Рядом с почтой — это запас для неё.
    fn harvest_chests(&self, owner: i64) -> Vec<usize> {
        let pads = (0..self.buildings.len()).filter(|&n| {
            let pad = self.mail_pad(n);
            pad.is_some_and(|pad| pad.owner == Some(owner))
        });
        let pads: Vec<Cell> = pads.map(|n| self.buildings[n].cell).collect();
        let picks = |&(_, place): &(usize, &Workplace)| {
            let is_ours = place.owner == Some(owner) && place.worker.is_some();
            matches!(place.job, Job::Basket(_)) && is_ours
        };
        let baskets = self.places().filter(picks).map(|(basket, _)| basket);
        let mut chests: Vec<usize> = Vec::new();
        for n in baskets.flat_map(|basket| self.own_chests(basket)) {
            let at = self.buildings[n].cell;
            let is_mail = pads.iter().any(|&pad| gap(pad, at) <= WORK_CHEST_CELLS);
            if !is_mail && !chests.contains(&n) && self.gives_to(n, owner) {
                chests.push(n);
            }
        }
        chests
    }

    /// Урожай этой корзины копится там, куда прилавок хозяина не достаёт.
    pub(in crate::world::work) fn is_out_of_trade(&self, i: usize) -> bool {
        let Some(owner) = self.place(i).owner else {
            return false;
        };
        let cell = self.buildings[i].cell;
        let trades = |&(n, place): &(usize, &Workplace)| {
            let is_open = self
                .stall(n)
                .is_some_and(|stall| stall.trade != Trade::Spare);
            is_open && place.owner == Some(owner)
        };
        let stall = self.places().find(trades);
        stall.is_some_and(|(n, _)| {
            gap(cell, self.buildings[n].cell) > WORK_CHEST_CELLS && self.far_harvest(n).is_some()
        })
    }
}
