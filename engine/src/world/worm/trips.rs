//! Рейсы (`WormBurrow._try_leave` и `_come_back`): что просит ящик, чего не несут соседи и за чем хватит
//! снаряжения. А дома червь шипит на копателей, что роют рядом.

use super::{Lack, Mood, Worm, HUG};
use crate::{
    body::center,
    catalog::{
        balance::{
            PET_LINK_CELLS, PET_PIE_K, PET_PIE_TRIPS, PET_SCALE_EVERY, PET_SCARE_CD, PET_SCARE_R,
            PET_SCARE_TIME, PET_TRIPS,
        },
        Item, Machine as Kind,
    },
    inventory::Stack,
    math::floor,
    night::Shadow,
    sound::Sound,
    world::{request::cargo, GameWorld, STEP},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Не ушёл — попробует снова через столько секунд. Копателей рядом он ищет чаще.
const RETRY: f64 = 1.0;
const LOOK: f64 = 0.33;
/// О копателе скажут котику не дальше стольких пикселей от норы и не чаще раза в столько секунд.
const HEARD: f64 = 240.0;
const TOLD: f64 = 240.0;

/// За чем пойдёт червь: в какой слой и сколько просит ящик, если меньше целого груза.
struct Load {
    item: Item,
    layer: u8,
    most: u32,
}

impl Worm {
    /// Сколько он принесёт за рейс, с пирогом — больше.
    pub fn load_of(&self, item: Item, rich: bool) -> u32 {
        let load = cargo(item).map_or(0, |(_, loads)| loads[usize::from(self.level()) - 1]);
        if rich {
            floor(f64::from(load) * PET_PIE_K) as u32
        } else {
            load.into()
        }
    }

    /// Сколько он несёт сейчас.
    fn carries(&self) -> u32 {
        let load = self.load_of(self.cargo, self.rich);
        if self.most > 0 {
            load.min(self.most)
        } else {
            load
        }
    }
}

impl GameWorld {
    /// Ящик и кормушка норы.
    pub(in crate::world) fn worm_box(&self, i: usize) -> Option<usize> {
        self.linked(i, Kind::RequestBox)
    }

    pub fn worm_feeder(&self, i: usize) -> Option<usize> {
        self.linked(i, Kind::WormFeeder)
    }

    /// Ближайшая такая постройка у норы. Из равных — верхняя, потом левая. Без хозяина червь обходит чужие.
    fn linked(&self, i: usize, kind: Kind) -> Option<usize> {
        let near = self.around_burrow(i, kind);
        let near = near.filter(|&(.., n)| !self.is_stranger(i, n));
        near.min().map(|(.., n)| n)
    }

    /// Такие постройки в квадрате вокруг норы: как далеко, где и под каким номером.
    fn around_burrow(
        &self,
        i: usize,
        kind: Kind,
    ) -> impl Iterator<Item = (i32, i32, i32, usize)> + '_ {
        let home = self.buildings[i].cell;
        let built = self.buildings.iter().enumerate();
        built
            .filter(move |(_, b)| b.kind == kind)
            .filter_map(move |(n, b)| {
                let (dx, dy) = (b.cell.x - home.x, b.cell.y - home.y);
                let is_near = dx.abs().max(dy.abs()) <= PET_LINK_CELLS;
                is_near.then_some((dx * dx + dy * dy, b.cell.y, b.cell.x, n))
            })
    }

    /// Шаг норы (`WormBurrow._process`).
    pub(in crate::world) fn run_burrow(&mut self, i: usize) {
        let Some(home) = self.burrow_mut(i) else {
            return;
        };
        for wait in [&mut home.hug, &mut home.call, &mut home.hiss] {
            *wait = (*wait - STEP).max(0.0);
        }
        let Some(worm) = &home.worm else {
            return;
        };
        let is_home = !worm.is_away();
        home.quiet = (home.quiet - STEP).max(0.0);
        home.look -= STEP;
        if home.look <= 0.0 {
            home.look = LOOK;
            if is_home {
                self.scare_burrowers(i);
            }
        }
        let Some(home) = self.burrow_mut(i) else {
            return;
        };
        let span = home.span;
        let Some(worm) = &mut home.worm else {
            return;
        };
        worm.timer -= STEP;
        let is_due = worm.timer <= 0.0;
        if !is_home {
            let share = 1.0 - worm.timer / span.max(1.0);
            self.buildings[i].progress = share.clamp(0.0, 1.0);
            if is_due {
                self.end_trip(i);
            }
        } else if is_due {
            worm.timer = RETRY;
            self.send_worm(i);
        }
    }

    /// Копателей рядом червь гонит от норы, пока он дома, и спящий тоже. Налёт он не трогает.
    fn scare_burrowers(&mut self, i: usize) {
        let cell @ Cell { x, y } = self.buildings[i].cell;
        let at = center((x, y));
        let mut pack = core::mem::take(&mut self.phantoms);
        let mut is_any = false;
        for shade in &mut pack {
            let digs = shade.kind == Shadow::Burrower && shade.alive && !shade.is_raider();
            if digs && shade.position.distance_to(at) <= PET_SCARE_R {
                shade.drop_fish(self);
                shade.scare(PET_SCARE_TIME, at);
                is_any = true;
            }
        }
        self.phantoms = pack;
        let Some(home) = self
            .burrow_mut(i)
            .filter(|home| is_any && home.quiet <= 0.0)
        else {
            return;
        };
        (home.quiet, home.hiss) = (PET_SCARE_CD, HUG);
        let nick = home.worm.as_ref().map_or("", Worm::nick);
        self.hear_at(cell, Sound::CatMeow, -6.0, 0.6);
        let near = self.cat_near(at, |hero| {
            !hero.is_dead() && hero.position.distance_to(at) < HEARD
        });
        if let Some(who) = near {
            self.as_cat(who, |world| {
                let now = world.clock.seconds;
                // Отметка из будущего осталась от прошлого мира.
                if (0.0..TOLD).contains(&(now - world.lessons.hissed)) {
                    return;
                }
                world.lessons.hissed = now;
                let words = format!("Червь {nick} шипит на копателя: к норе он не подойдёт.");
                world.said.push(words);
            });
        }
    }

    /// Что уже несут в этот ящик другие черви.
    fn coming_to(&self, target: usize, me: usize) -> Vec<(Item, u32)> {
        let others = self.burrows().filter(|&(n, _)| n != me);
        let away = others.filter_map(|(n, home)| {
            let worm = home.worm.as_ref().filter(|worm| worm.is_away())?;
            (self.worm_box(n) == Some(target)).then(|| (worm.cargo, worm.carries()))
        });
        away.collect()
    }

    /// Первое из того, что просит ящик, за чем стоит идти: червю по зубам, влезет и ещё не хватает. За
    /// грузом, за которым уже ушёл сосед, идут, только если больше не за чем.
    fn pick_load(&self, worm: &Worm, target: usize, me: usize) -> Result<Load, (Lack, u8)> {
        let request = self.request_at(target).ok_or((Lack::Box, 0))?;
        let coming = self.coming_to(target, me);
        let (mut needs, mut is_full, mut is_enough) = (u8::MAX, false, false);
        for is_first in [true, false] {
            for item in request.ask_ids() {
                let same = coming.iter().filter(|(other, _)| *other == item);
                if is_first && same.clone().next().is_some() {
                    continue;
                }
                let Some((layer, _)) = cargo(item) else {
                    continue;
                };
                let load = worm.load_of(item, worm.boost > 0);
                if layer > worm.gear {
                    needs = needs.min(layer);
                } else if !request.has_room(item, load) {
                    is_full = true;
                } else {
                    let on_way = same.map(|(_, count)| count).sum();
                    let bring = request.load_under_keep(item, load, on_way);
                    if bring > 0 {
                        let most = if bring < load { bring } else { 0 };
                        return Ok(Load { item, layer, most });
                    }
                    is_enough = true;
                }
            }
            if coming.is_empty() {
                break;
            }
        }
        Err(if is_full {
            (Lack::Room, 0)
        } else if is_enough || needs == u8::MAX {
            (Lack::Nothing, 0)
        } else {
            (Lack::Gear, needs)
        })
    }

    /// Отправить червя в рейс, если есть за чем, чем перекусить и снаряжение впору.
    pub(in crate::world) fn send_worm(&mut self, i: usize) {
        let Some(worm) = self.burrow(i).and_then(|home| home.worm.clone()) else {
            return;
        };
        let nick = worm.nick();
        self.tell_skipped(i, |world| {
            let kinds = [Kind::RequestBox, Kind::WormFeeder].into_iter();
            let near = kinds.flat_map(|kind| world.around_burrow(i, kind));
            near.map(|(.., n)| n).collect()
        });
        let Some(target) = self.worm_box(i) else {
            return self.keep_worm(i, Mood::Waits, Lack::Box);
        };
        let load = match self.pick_load(&worm, target, i) {
            Ok(load) => load,
            Err((Lack::Gear, layer)) => {
                self.keep_worm(i, Mood::Waits, Lack::Gear);
                if worm.told_gear != layer {
                    self.note_gear(i, layer);
                    for words in worm.gear_help(&self.catalog, layer) {
                        self.tell_worm_owner(i, words);
                    }
                }
                return;
            }
            Err((lack, _)) => {
                self.note_gear(i, 0);
                return self.keep_worm(i, Mood::Waits, lack);
            }
        };
        self.note_gear(i, 0);
        let cell = self.buildings[target].cell;
        self.set_request_current(cell, load.item);
        let Some(n) = self.worm_feeder(i) else {
            return self.keep_worm(i, Mood::Waits, Lack::Feeder);
        };
        let Some(treat) = self.feeder_mut(n).and_then(super::Feeder::serve) else {
            self.keep_worm(i, Mood::Sleeps, Lack::Food);
            if !worm.told_hunger {
                self.worm_mut(i).expect("червь дома").told_hunger = true;
                let words = match self.bypass_words(n) {
                    Some(miss) => format!(
                        "{nick} проголодался и уснул: {miss}. Поставь кормушку ближе к тележке."
                    ),
                    None => {
                        format!("{nick} проголодался и уснул. Положи лакомство в кормушку у норы.")
                    }
                };
                self.tell_worm_owner(i, words);
            }
            return;
        };
        if treat == Item::PIE {
            self.worm_mut(i).expect("червь дома").boost = PET_PIE_TRIPS as u8;
            let words = format!(
                "{nick} съел пирог! {PET_PIE_TRIPS} рейса несёт больше и сам сторожит ящик."
            );
            self.tell_worm_owner(i, words);
        }
        let home = self.burrow_mut(i).expect("нора");
        (home.span, home.layer) = (PET_TRIPS[usize::from(load.layer)], load.layer);
        let span = home.span;
        let worm = home.worm.as_mut().expect("червь дома");
        (worm.mood, worm.lack, worm.told_hunger) = (Mood::Away, None, false);
        (worm.cargo, worm.most, worm.timer) = (load.item, load.most, span);
        worm.rich = worm.boost > 0;
        self.buildings[i].progress = 0.0;
        self.hear_at(self.buildings[i].cell, Sound::Pickup, -10.0, 0.7);
    }

    // ------------------------------------------------------------------ ПОКА ХОЗЯИНА НЕТ

    /// Норы с червями слева направо и сверху вниз.
    pub(in crate::world) fn worm_homes(&self) -> Vec<usize> {
        let homes = self.burrows().filter(|(_, home)| home.worm.is_some());
        let mut homes: Vec<_> = homes
            .map(|(i, _)| {
                let Cell { x, y } = self.buildings[i].cell;
                (x, y, i)
            })
            .collect();
        homes.sort_unstable();
        homes.into_iter().map(|(.., i)| i).collect()
    }

    /// Пустую кормушку у норы пополнит сундук, из которого её кормили при хозяине.
    pub(in crate::world) fn cater(&mut self, i: usize) {
        let Some(n) = self.worm_feeder(i) else {
            return;
        };
        if self.feeder(n).is_some_and(|feeder| feeder.stock.is_empty()) {
            self.refill_feeder(n);
        }
    }

    /// Сколько длится нынешний или последний рейс из этой норы.
    pub(in crate::world) fn trip_span(&self, i: usize) -> f64 {
        self.burrow(i).map_or(0.0, |home| home.span)
    }

    /// Хозяин вернулся. Червь, который в рейсе, придёт через столько секунд, а кто дома, тот скоро снова
    /// поищет дело и расскажет, чего ему не хватает: без хозяина он молчал.
    pub(in crate::world) fn resume_worm(&mut self, i: usize, left: f64) {
        let Some(home) = self.burrow_mut(i) else {
            return;
        };
        let span = home.span;
        let Some(worm) = &mut home.worm else {
            return;
        };
        (worm.told_hunger, worm.told_gear) = (false, 0);
        if worm.is_away() {
            worm.timer = left.clamp(0.1, span.max(0.1));
            let share = 1.0 - worm.timer / span.max(1.0);
            self.buildings[i].progress = share.clamp(0.0, 1.0);
        } else {
            worm.timer = RETRY;
        }
    }

    fn keep_worm(&mut self, i: usize, mood: Mood, lack: Lack) {
        if let Some(worm) = self.worm_mut(i) {
            worm.stay(mood, lack);
        }
    }

    /// Хозяину сказано о снаряжении этого слоя. Ноль — ни о каком.
    pub(in crate::world) fn note_gear(&mut self, i: usize, layer: u8) {
        if let Some(worm) = self.worm_mut(i) {
            worm.told_gear = layer;
        }
    }

    /// Рейс закончен: груз ложится в ящик, а каждый двенадцатый раз с ним и чешуйка.
    pub(in crate::world) fn end_trip(&mut self, i: usize) {
        let Some(worm) = self.worm_mut(i) else {
            return;
        };
        let (nick, item, count, was) = (worm.nick(), worm.cargo, worm.carries(), worm.level());
        worm.most = 0;
        worm.trips += 1;
        if core::mem::take(&mut worm.rich) {
            worm.boost = worm.boost.saturating_sub(1);
        }
        let (trips, level) = (worm.trips, worm.level());
        self.stow_load(i, item, count);
        self.credit_deed(i);
        if trips == 1 {
            let name = self.catalog.item_name(item);
            let words = format!(
                "{nick} вернулся из первого рейса: {name} × {count}. Загляни в ящик червя!"
            );
            self.tell_worm_owner(i, words);
        }
        if trips % i64::from(PET_SCALE_EVERY) == 0 {
            self.stow_load(i, Item::WORM_SCALE, 1);
            let words = format!(
                "{nick} принёс чешуйку! Она в ящике червя: на снаряжение или украшение норы."
            );
            self.tell_worm_owner(i, words);
        }
        if level > was {
            self.burrow_mut(i).expect("нора").hug = HUG;
            let gear = self.catalog.item_name(super::gear_item(level - 1));
            let words = format!("{nick} подрос! Теперь носит больше и ему впору {gear}.");
            self.tell_worm_owner(i, words);
        }
        // Просят несколько — следующий рейс за следующим. Сосед мог уйти позже и поставить своё.
        if let Some(target) = self.worm_box(i) {
            let cell = self.buildings[target].cell;
            let wanted = self.request_at(target).map(|request| request.wanted());
            if wanted == Some(item) {
                self.advance_request(cell);
            }
        }
        let worm = self.worm_mut(i).expect("червь вернулся");
        worm.cargo = Item::NONE;
        worm.settle();
        self.buildings[i].progress = 0.0;
        self.hear_at(self.buildings[i].cell, Sound::Pickup, -8.0, 1.2);
    }

    /// Положить груз в ящик, а что не влезло — на землю у норы.
    fn stow_load(&mut self, i: usize, item: Item, count: u32) {
        let left = match self.worm_box(i) {
            Some(target) => self.put_request(self.buildings[target].cell, item, count),
            None => count,
        };
        self.put_out(i, Stack::new(item, left), false);
    }

    /// Сказать хозяину норы. На бумаге молчим: что случилось, расскажет карточка возвращения.
    fn tell_worm_owner(&mut self, i: usize, words: String) {
        if !self.on_paper {
            let owner = self.burrow(i).and_then(|home| home.owner);
            self.tell(owner, words);
        }
    }
}
