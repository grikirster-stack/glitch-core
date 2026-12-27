//! Приручение (docs/worms.md): червь чует лакомство в лапе, подползает и ждёт, а за каждое угощение у него
//! прибавляется сердечко. Набралось три — уползает жить в нору этого котика.

use super::{Doing, Wild};
use crate::{
    catalog::{balance::*, Item},
    inventory::Stack,
    sound::Sound,
    world::{
        work::words::{plural, NAMES as WORKERS},
        worm::{is_feed, HUG, NAMES},
        GameWorld, Worm, STEP,
    },
    worm::Breed,
};
use alloc::{format, string::String, vec::Vec};

/// Пока чует лакомство, не кусает ещё столько секунд.
const POLITE: f64 = 0.5;
/// Соперницу по ярмарке зовут так же: эта кличка достаётся последней.
const RIVAL: &str = "Ириска";

impl Wild {
    /// Ближайший котик с лакомством в лапе. Обиженный червь ему не верит.
    pub(super) fn smell(&self, world: &GameWorld) -> Option<usize> {
        if self.offence > 0.0 {
            return None;
        }
        let (mut best, mut near) = (None, PET_SMELL);
        for who in 0..world.players() {
            let cat = world.cat(who);
            let gap = cat.position.distance_to(self.position);
            if !cat.is_dead() && gap < near && world.is_bait(world.held_by(who).item) {
                (best, near) = (Some(who), gap);
            }
        }
        best
    }

    /// Чует лакомство и ждёт угощения, но недолго.
    pub(super) fn sniff(&mut self, world: &mut GameWorld, treat: Option<usize>, breed: &Breed) {
        let Some(who) = treat else {
            self.waits = (self.waits - STEP).max(0.0);
            return;
        };
        self.calm = self.calm.max(POLITE);
        self.waits += STEP;
        let name = breed.name;
        if !self.told_smell {
            self.told_smell = true;
            world.introduce_worm(who);
            let words = format!("{name} принюхивается к лакомству! Подойди и нажми E — угости.");
            world.tell_cat(who, words);
        }
        if self.waits > PET_SNIFF {
            (self.waits, self.offence, self.calm) = (0.0, PET_TEASE, 0.0);
            self.told_smell = false;
            world.tell_cat(who, format!("{name} не дождался угощения и сердится!"));
        }
    }

    /// Дожевал. Третье сердечко — и он уползает в нору друга.
    pub(super) fn chew(&mut self, world: &mut GameWorld) {
        self.chews -= STEP;
        if self.chews > 0.0 {
            return;
        }
        self.doing = Doing::Wanders;
        if i32::from(self.hearts) < PET_HEARTS {
            return;
        }
        let friend = self.friend.and_then(|uid| world.seat_of(uid));
        let home = friend.and_then(|who| Some((who, world.free_burrow(who)?)));
        let Some((who, home)) = home else {
            // Нору сняли, пока он жевал: ждёт новую.
            self.hearts = PET_HEARTS as u8 - 1;
            return;
        };
        let nick = world.settle_worm(who, home, self.rng.word());
        self.sink();
        world.hear_from(self.position, Sound::CatMeow, -8.0, 1.6);
        world.den.rest_day = world.clock.day;
        let name = Breed::of(world.land.biome).name;
        let help = world.burrow_needs(home);
        let words = format!("{name} уполз в твою нору. Теперь его зовут {nick}! {help}");
        world.tell_cat(who, words);
    }
}

impl GameWorld {
    /// Чем можно угостить здешнего червя: всем, что берёт кормушка, и его любимым.
    pub(super) fn is_bait(&self, item: Item) -> bool {
        is_feed(item) || item == Breed::of(self.land.biome).treat
    }

    /// Держит ли котик лакомство. Таким котиком червя не ударить: его угощают.
    pub fn holds_bait(&self) -> bool {
        self.is_bait(self.bag.selected_stack().item)
    }

    /// Что в лапе у котика на этом месте.
    fn held_by(&self, who: usize) -> Stack {
        if who == self.seated() {
            self.bag.selected_stack()
        } else {
            self.mates[who].bag.selected_stack()
        }
    }

    /// Червь, которого котик угостит: в лапе лакомство, а голова или колечко рядом (`Player._worm_target`).
    pub fn wild_at_hand(&self) -> Option<usize> {
        if !self.holds_bait() {
            return None;
        }
        let at = self.hero.position;
        let near = |worm: &Wild| {
            let mut rings = worm.rings().into_iter();
            worm.is_foe() && rings.any(|ring| ring.distance_to(at) < PET_FEED_REACH)
        };
        self.wilds.iter().position(near)
    }

    /// Угостить его (`GiantWorm.feed`).
    pub(in crate::world) fn treat_wild(&mut self, i: usize) {
        let mut wilds = core::mem::take(&mut self.wilds);
        let words = self.feed_wild(&mut wilds[i]);
        self.wilds = wilds;
        self.said.push(words);
    }

    fn feed_wild(&mut self, worm: &mut Wild) -> String {
        let breed = Breed::of(self.land.biome);
        let name = breed.name;
        let held = self.bag.selected_stack().item;
        if worm.doing == Doing::Eats {
            return format!("{name} ещё жуёт. Подожди!");
        }
        if worm.doing == Doing::Raids {
            self.bag.remove(held, 1);
            worm.sink();
            self.hear_from(worm.position, Sound::Pickup, -6.0, 0.6);
            return format!("{name} взял угощение вместо груза и уполз довольный. Ящик цел!");
        }
        self.introduce_worm(self.seated());
        if let Some(refusal) = self.has_enough_worms() {
            return refusal;
        }
        let is_favourite = held == breed.treat;
        let gain = if is_favourite { 2 } else { 1 };
        if i32::from(worm.hearts) + gain >= PET_HEARTS {
            let count = self
                .burrows()
                .filter(|(_, home)| home.worm.is_some())
                .count();
            if count >= PET_WORLD_MAX as usize {
                return "В этом мире уже слишком много ручных червей.".into();
            }
            if self.free_burrow(self.seated()).is_none() {
                return format!(
                    "{name} почти твой друг, но ему негде жить! Сделай нору, поставь её — и угости ещё раз."
                );
            }
        }
        self.bag.remove(held, 1);
        worm.hearts = (i32::from(worm.hearts) + gain).min(PET_HEARTS) as u8;
        worm.friend = Some(self.uid);
        (worm.doing, worm.chews) = (Doing::Eats, PET_EAT_TIME);
        (worm.calm, worm.waits) = (PET_EAT_TIME + PET_CALM_TIME, 0.0);
        self.hear_from(worm.position, Sound::Pickup, -6.0, 0.6);
        let yum = if is_favourite {
            "Ням-ням! Любимое лакомство — сразу два сердечка!"
        } else {
            "Ням!"
        };
        let hearts = worm.hearts;
        if i32::from(hearts) >= PET_HEARTS {
            format!("{yum} Три сердечка — {name} теперь твой друг!")
        } else {
            format!("{yum} Сердечко {hearts} из {PET_HEARTS}. Угости ещё!")
        }
    }

    /// Больше червей котику не разрешает «Мастер червей».
    fn has_enough_worms(&self) -> Option<String> {
        let have = self.own_worms().count();
        let top = self.worm_limit();
        if have < top {
            return None;
        }
        let worms = plural(have as i64, ["червь", "червя", "червей"]);
        Some(if top >= PET_LIMITS[PET_LIMITS.len() - 1] as usize {
            format!("У тебя уже {have} {worms} — больше не бывает.")
        } else if top <= 1 {
            let nick = self.own_worms().next().map_or("", |(_, worm)| worm.nick());
            format!(
                "У тебя уже есть ручной червь — {nick}. Второго разрешит навык «Мастер червей»."
            )
        } else {
            format!("У тебя уже {have} {worms}. Ещё одного разрешит следующий уровень «Мастера червей».")
        })
    }

    /// Свободная нора котика, своя или ничья.
    fn free_burrow(&self, who: usize) -> Option<usize> {
        let uid = self.uid_of(who);
        let free = || self.burrows().filter(|(_, home)| home.worm.is_none());
        let own = free().find(|(_, home)| home.is_of(uid));
        let spare = || free().find(|(_, home)| home.owner.is_none());
        own.or_else(spare).map(|(i, _)| i)
    }

    /// Приручённый червь заселяется в нору. Ответ — его кличка.
    fn settle_worm(&mut self, who: usize, i: usize, seed: u32) -> &'static str {
        let owner = self.as_cat(who, |world| {
            (world.uid, world.sower.nick.clone(), world.sower.coat)
        });
        let worm = Worm::new(self.free_nick(owner.0, seed));
        let nick = worm.nick();
        if let Some(home) = self.burrow_mut(i) {
            (home.owner, home.nick, home.coat) = (Some(owner.0), owner.1, owner.2);
            (home.worm, home.hug) = (Some(worm), HUG);
        }
        self.buildings[i].progress = 0.0;
        nick
    }

    /// Кличка новому червю: не та, что уже носит червь этого хозяина. Клички чужих червей и тех, кто в игре
    /// уже есть, достаются последними (`WormPets.free_name`).
    fn free_nick(&self, uid: i64, seed: u32) -> u8 {
        let (mut own, mut others) = (Vec::new(), Vec::new());
        for (_, home) in self.burrows() {
            if let Some(worm) = &home.worm {
                if home.is_of(uid) {
                    own.push(worm.name);
                } else {
                    others.push(worm.name);
                }
            }
        }
        let names = || (0..NAMES.len()).map(|k| ((seed as usize + k) % NAMES.len()) as u8);
        let is_new = |name: &u8| !own.contains(name);
        let is_rare = |name: &u8| {
            let nick = Worm::name_of(*name);
            !others.contains(name) && nick != RIVAL && !WORKERS.contains(&nick)
        };
        let free = names().find(|name| is_new(name) && is_rare(name));
        let free = free.or_else(|| names().find(is_new));
        free.unwrap_or((seed as usize % NAMES.len()) as u8)
    }

    /// Чего новой норе ещё не хватает для первого рейса (`WormBurrow.setup_pack`).
    fn burrow_needs(&self, i: usize) -> String {
        let (feeder, chest) = (self.worm_feeder(i), self.worm_box(i));
        let is_hungry = |n: usize| self.feeder(n).is_some_and(|feeder| feeder.stock.is_empty());
        match (feeder, chest) {
            (None, None) => "Поставь рядом кормушку и ящик червя.".into(),
            (None, _) => {
                format!("Поставь рядом кормушку — не дальше {PET_LINK_CELLS} клеток от норы.")
            }
            (_, None) => {
                format!("Поставь рядом ящик червя — не дальше {PET_LINK_CELLS} клеток от норы.")
            }
            (Some(n), _) if is_hungry(n) => {
                "Положи лакомство в кормушку — и он пойдёт в рейс.".into()
            }
            _ => "Кормушка и ящик червя рядом — он уже собирается в рейс.".into(),
        }
    }

    /// Котик впервые познакомился с червём: как его приручить и новые рецепты (`WormPets.introduce`).
    pub(super) fn introduce_worm(&mut self, who: usize) {
        let treat = Breed::of(self.land.biome).treat;
        let treat = self.catalog.item_name(treat).to_lowercase();
        self.as_cat(who, |world| {
            if world.bag.seen.insert(Item::WORM_BURROW) {
                world.said.push(format!(
                    "Червя можно приручить! Возьми в лапу яблоко, вишню, кокос, гриб или шишку и трижды \
                     угости его: E. Любимое — {treat}: два сердечка сразу."
                ));
                world.said.push(
                    "Новые рецепты: нора, кормушка и ящик червя. Другу нужна нора — без неё он не \
                     останется."
                        .into(),
                );
            }
        });
    }
}
