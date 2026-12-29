//! Копилка — казна хозяйства (scripts/machines/fish_pail.gd). На рассвете каждый работник, чьё место
//! стоит в её зоне, берёт рыбку за смену. Копилки одного хозяина — общая казна. Зона течёт по
//! клеткам: шаг за шагом от копилки, сквозь двери, но не сквозь твёрдое.

use super::{household, nick_of, owner_of, save_owner, Cell, GameWorld, Variant, RED};
use crate::{
    catalog::{
        balance::{PAIL_CAP, PAIL_LOCK_LOSS, PAIL_NIGHT_LOSS, PAIL_REACH, PAIL_STEP, WORKER_PAY},
        Item, Tile,
    },
    sound::Sound,
    state::State,
    world::{building::is_fair_neighbor, phantom::Catch, purse::pail_source, Cause, Work},
};
use alloc::{borrow::ToOwned, collections::VecDeque, format, string::String, vec, vec::Vec};
use core::mem::take;

const LEVELS: u8 = PAIL_REACH.len() as u8;
/// Столько рыбок ярмарка не трогает, даже когда работников нет.
const RESERVE: i32 = 3;
/// Пустая копилка хуже полной, где бы та ни стояла.
const EMPTY: i32 = 100_000;
const OUTSIDE: u8 = u8::MAX;

#[derive(Clone, Debug, PartialEq, State)]
pub struct Pail {
    pub fish: i32,
    /// Часть остатка пришла с почты: выдачи из неё считают отдельно.
    mail: i32,
    /// Чем выше уровень, тем шире зона.
    pub level: u8,
    pub owner: Option<i64>,
    pub nick: String,
    /// Сколько рыбок тени вытащили за ночь и в какую смену.
    robbed: (i32, i64),
    /// В какую смену тень таскала рыбок из-под замка: утром игра скажет, что он помог.
    held: i64,
    /// В какую смену птичке сказали о «Плюхе».
    told: i64,
}

/// Клетки, до которых от копилки можно дойти за столько шагов.
pub struct Zone {
    middle: Cell,
    reach: i32,
    /// Шагов до клетки. [`OUTSIDE`] — в зону она не входит.
    steps: Vec<u8>,
}

impl Zone {
    fn place(&self, Cell { x, y }: Cell) -> Option<usize> {
        let (dx, dy) = (x - self.middle.x, y - self.middle.y);
        let side = self.reach * 2 + 1;
        let inside = dx.abs() <= self.reach && dy.abs() <= self.reach;
        inside.then(|| ((dy + self.reach) * side + dx + self.reach) as usize)
    }

    /// Сколько шагов до клетки. `None` — она вне зоны.
    pub fn steps(&self, cell: Cell) -> Option<i32> {
        let steps = self.steps[self.place(cell)?];
        (steps != OUTSIDE).then_some(steps.into())
    }

    /// Все клетки зоны, ряд за рядом.
    pub fn cells(&self) -> impl Iterator<Item = Cell> + '_ {
        let side = self.reach * 2 + 1;
        let corner = (self.middle.x - self.reach, self.middle.y - self.reach);
        let known = self.steps.iter().enumerate();
        known
            .filter(|(_, &steps)| steps != OUTSIDE)
            .map(move |(i, _)| Cell {
                x: corner.0 + i as i32 % side,
                y: corner.1 + i as i32 / side,
            })
    }
}

impl Pail {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let number = |key, from, to: i32| saved.int(key, from).clamp(from, to.into()) as i32;
        let fish = number("fish", 0, PAIL_CAP);
        let robbed = match saved.list("robbed") {
            [count, day, ..] => {
                let count = count.as_int().unwrap_or(0).clamp(0, PAIL_NIGHT_LOSS.into());
                (count as i32, day.as_int().unwrap_or(-1))
            }
            _ => (0, -1),
        };
        Self {
            fish,
            mail: number("mail_fish", 0, fish),
            level: number("level", 1, LEVELS.into()) as u8,
            owner: owner_of(saved),
            nick: nick_of(saved),
            robbed,
            held: -1,
            told: -1,
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        file.set("fish", self.fish);
        file.set_or_drop("mail_fish", Some(self.mail).filter(|&mail| mail > 0));
        file.set_or_drop("level", Some(self.level).filter(|&level| level > 1));
        save_owner(file, self.owner, &self.nick);
        let (count, day) = self.robbed;
        let robbed = (count > 0).then(|| Variant::from_iter([i64::from(count), day]));
        file.set_or_drop("robbed", robbed);
    }

    /// Копилка в числах: по ним её сверяют с игрой.
    pub fn numbers(&self) -> [i64; 6] {
        let (robbed, day) = self.robbed;
        let [fish, mail, level, robbed] =
            [self.fish, self.mail, self.level.into(), robbed].map(i64::from);
        [fish, mail, level, robbed, day, self.held]
    }

    /// Сколько рыбок ещё влезет.
    pub fn room(&self) -> i32 {
        (PAIL_CAP - self.fish).max(0)
    }

    /// На столько шагов тянется её зона.
    pub fn reach(&self) -> i32 {
        PAIL_REACH[usize::from(self.level) - 1]
    }

    /// Кладёт ли в неё рыбок игрок с этим номером: своя или ничья.
    pub fn is_ours(&self, uid: i64) -> bool {
        self.owner.is_none_or(|owner| owner == uid)
    }

    pub fn is_grown(&self) -> bool {
        self.level >= LEVELS
    }

    /// Сколько рыбок уже вытащили этой ночью.
    pub(in crate::world) fn robbed_tonight(&self, day: i64) -> i32 {
        match self.robbed {
            (count, night) if night == day => count,
            _ => 0,
        }
    }

    pub(in crate::world) fn take(&mut self, count: i32) -> bool {
        let has = count > 0 && self.fish >= count;
        if has {
            self.fish -= count;
            self.mail = self.mail.min(self.fish);
        }
        has
    }

    /// Положить рыбок. Возвращает, сколько влезло.
    pub(in crate::world) fn put(&mut self, count: i32) -> i32 {
        let put = count.clamp(0, self.room());
        self.fish += put;
        put
    }
}

/// Течёт ли зона сквозь такую клетку. Закрытая дверь её не режет.
fn flows(tile: u8, solid: bool) -> bool {
    !solid || matches!(Tile(tile), Tile::DOOR | Tile::LIGHT_DOOR | Tile::AIRLOCK)
}

impl GameWorld {
    pub fn pail(&self, i: usize) -> Option<&Pail> {
        match &self.buildings.get(i)?.work {
            Work::Pail(pail) => Some(pail),
            _ => None,
        }
    }

    pub(in crate::world) fn pail_mut(&mut self, i: usize) -> Option<&mut Pail> {
        match &mut self.buildings.get_mut(i)?.work {
            Work::Pail(pail) => Some(pail),
            _ => None,
        }
    }

    /// Копилки хозяина. Ничья — общая, но не для соседей по ярмарке, а ничьё место кормится из любой.
    pub(super) fn pails(&self, owner: Option<i64>) -> impl Iterator<Item = (usize, &Pail)> {
        let built = self.buildings.iter().enumerate();
        let pails = built.filter_map(|(i, building)| match &building.work {
            Work::Pail(pail) => Some((i, pail)),
            _ => None,
        });
        let shares = !owner.is_some_and(is_fair_neighbor);
        pails.filter(move |(_, pail)| {
            pail.owner.is_none() && shares || owner.is_none() || pail.owner == owner
        })
    }

    /// Копилки, которые поставил он сам: ничьи не в счёт.
    pub(in crate::world) fn own_pails(&self, owner: i64) -> impl Iterator<Item = (usize, &Pail)> {
        let pails = self.pails(Some(owner));
        pails.filter(move |(_, pail)| pail.owner == Some(owner))
    }

    /// Сколько рыбок лежит у него сверх зарплат. Только на них зарятся лазутчик и вылазка
    /// (`NeighborFair._raid_surplus`).
    pub(in crate::world) fn spare_fish(&self, owner: i64) -> i32 {
        let total: i32 = self.own_pails(owner).map(|(_, pail)| pail.fish).sum();
        if total <= RESERVE {
            return 0;
        }
        let wages = self.mouths(Some(owner)) * WORKER_PAY;
        (total - wages.max(RESERVE)).max(0)
    }

    /// Сколько рыбок во всех копилках хозяина.
    pub fn treasury(&self, owner: Option<i64>) -> i32 {
        self.pails(owner).map(|(_, pail)| pail.fish).sum()
    }

    /// Сколько рыбок влезет во все копилки хозяина.
    pub(super) fn pail_room(&self, owner: Option<i64>) -> i32 {
        self.pails(owner).map(|(_, pail)| pail.room()).sum()
    }

    /// Втекает ли зона в эту клетку. Твёрдое её держит, а закрытая дверь — нет.
    pub fn lets_zone_in(&self, Cell { x, y }: Cell) -> bool {
        let tile = self.cells.tile(x, y);
        flows(tile, self.cells.solid(tile))
    }

    /// Зона, которая потекла бы из этой клетки.
    pub fn zone(&self, middle: Cell, reach: i32) -> Zone {
        let side = reach * 2 + 1;
        let steps = vec![OUTSIDE; (side * side) as usize];
        let mut zone = Zone {
            middle,
            reach,
            steps,
        };
        let mut queue = VecDeque::from([(middle, 0)]);
        if let Some(place) = zone.place(middle) {
            zone.steps[place] = 0;
        }
        while let Some((Cell { x, y }, steps)) = queue.pop_front() {
            if i32::from(steps) >= reach {
                continue;
            }
            for (dx, dy) in [(1, 0), (-1, 0), (0, -1), (0, 1)] {
                let next = Cell {
                    x: x + dx,
                    y: y + dy,
                };
                let Some(place) = zone.place(next) else {
                    continue;
                };
                if zone.steps[place] == OUTSIDE && self.lets_zone_in(next) {
                    zone.steps[place] = steps + 1;
                    queue.push_back((next, steps + 1));
                }
            }
        }
        zone
    }

    /// Зона этой копилки.
    pub(super) fn pail_zone(&self, n: usize) -> Zone {
        let reach = self.pail(n).map_or(0, Pail::reach);
        self.zone(self.buildings[n].cell, reach)
    }

    /// Копилка, из которой кормится место.
    pub(in crate::world) fn linked_pail(&self, i: usize) -> Option<usize> {
        self.pail_over(self.buildings[i].cell, self.place(i).owner)
    }

    /// Копилка, в чьей зоне лежит клетка: ближняя с рыбкой, а пусты все — ближняя пустая.
    pub(super) fn pail_over(&self, cell: Cell, owner: Option<i64>) -> Option<usize> {
        let near = self.pails(owner).filter_map(|(n, pail)| {
            let middle = self.buildings[n].cell;
            let straight = (middle.x - cell.x).abs() + (middle.y - cell.y).abs();
            let zone = (straight <= pail.reach()).then(|| self.zone(middle, pail.reach()));
            let steps = zone?.steps(cell)?;
            let empty = if pail.fish >= WORKER_PAY { 0 } else { EMPTY };
            Some((steps + empty, n))
        });
        near.min_by_key(|&(far, _)| far).map(|(_, n)| n)
    }

    /// Стоит ли место вне зон копилок, хотя копилки у хозяина есть.
    pub(super) fn is_zoneless(&self, i: usize) -> bool {
        let owner = self.place(i).owner;
        self.pails(owner).next().is_some() && self.linked_pail(i).is_none()
    }

    /// Взять рыбок из этой копилки, а если их там мало — из самой полной.
    pub(super) fn pay(&mut self, near: usize, owner: Option<i64>, count: i32) -> bool {
        if self.pail_mut(near).is_some_and(|pail| pail.take(count)) {
            return true;
        }
        let rich = self.pails(owner).filter(|(_, pail)| pail.fish >= count);
        // Из равных — первая.
        let rich = rich.fold(None, |best: Option<(i32, usize)>, (n, pail)| match best {
            Some((most, _)) if pail.fish <= most => best,
            _ => Some((pail.fish, n)),
        });
        let rich = rich.map(|(_, n)| n);
        rich.and_then(|n| self.pail_mut(n))
            .is_some_and(|pail| pail.take(count))
    }

    /// Положить рыбок в эту копилку, а чему нет места — в остальные копилки хозяина: сначала туда, где
    /// рыбок меньше. Рыбок с почты копилка считает отдельно. Возвращает, сколько не влезло никуда.
    pub(super) fn bank(
        &mut self,
        near: Option<usize>,
        owner: Option<i64>,
        count: i32,
        is_mail: bool,
    ) -> i32 {
        let Some(near) = near else { return count };
        let mut rest: Vec<_> = self
            .pails(owner)
            .filter(|&(n, _)| n != near)
            .map(|(n, pail)| (pail.fish, self.buildings[n].cell, n))
            .collect();
        rest.sort_unstable();
        let order = [near].into_iter().chain(rest.into_iter().map(|(.., n)| n));
        order.fold(count, |left, n| {
            let pail = self.pail_mut(n);
            pail.map_or(left, |pail| {
                let put = left.min(pail.room());
                pail.fish += put;
                pail.mail += if is_mail { put } else { 0 };
                left - put
            })
        })
    }

    /// Сколько работников хозяина кормится из его казны: чьи места стоят в зонах копилок.
    fn mouths(&self, owner: Option<i64>) -> i32 {
        let fed = |(i, place): &(usize, &super::Workplace)| {
            let ours = owner.is_none() || place.owner.is_none() || place.owner == owner;
            place.worker.is_some() && ours && self.is_covered(self.buildings[*i].cell, owner)
        };
        self.places().filter(fed).count() as i32
    }

    fn is_covered(&self, cell: Cell, owner: Option<i64>) -> bool {
        self.pails(owner).any(|(n, pail)| {
            let zone = self.zone(self.buildings[n].cell, pail.reach());
            zone.steps(cell).is_some()
        })
    }

    /// На сколько смен хватит казны. `None` — работников в зонах копилок нет.
    pub fn shifts_left(&self, i: usize) -> Option<i32> {
        let owner = self.pail(i)?.owner;
        let mouths = self.mouths(owner);
        (mouths > 0).then(|| self.treasury(owner) / (mouths * WORKER_PAY))
    }

    /// Датчику рядом: полна ли копилка и хватит ли в казне рыбок на смену всем.
    pub(in crate::world) fn is_pail_low(&self, i: usize) -> bool {
        self.shifts_left(i) == Some(0)
    }

    /// Клавиша E: положить рыбок из кошелька, а с копилкой в лапе — вырастить эту.
    pub(in crate::world) fn feed_pail(&mut self, i: usize) {
        let words = if self.bag.selected_stack().item == Item::FISH_PAIL {
            self.grow_pail(i)
        } else {
            self.fill_pail(i)
        };
        self.said
            .extend(Some(words).filter(|words| !words.is_empty()));
    }

    fn fill_pail(&mut self, i: usize) -> String {
        let Some(pail) = self.pail(i) else {
            return String::new();
        };
        if !pail.is_ours(self.uid) {
            let nick = super::words::stranger(&pail.nick);
            return format!("Это копилка котика {nick} — свою поставь рядом со своими работниками");
        } else if pail.room() == 0 {
            return format!("Копилка полна: {}", super::words::fishes(pail.fish));
        }
        let (count, owner) = (PAIL_STEP.min(pail.room()), pail.owner);
        let count = self.purse.spend_up_to(count, Cause::PailIn);
        if count == 0 {
            return "Рыбок нет. Их дают котики за задания, рыбалка, рассветы и расколдованные ниндзя"
                .to_owned();
        }
        if let Some(pail) = self.pail_mut(i) {
            pail.fish += count;
        }
        self.hear(Sound::Coin, -8., 1.);
        let several = self.pails(owner).nth(1).is_some();
        let pool = if several {
            let all = super::words::fishes(self.treasury(owner));
            format!("В казне {all}: копилки общие. ")
        } else {
            String::new()
        };
        let lasts = match self.shifts_left(i) {
            None => "Работников в зоне копилок пока нет.".to_owned(),
            Some(0) => "Работникам на смену пока мало.".to_owned(),
            Some(shifts) => format!("Работникам хватит на {}.", super::words::shifts(shifts)),
        };
        let put = super::words::fishes(count);
        format!("В копилку: {put}. {pool}{lasts}")
    }

    fn grow_pail(&mut self, i: usize) -> String {
        let Some(pail) = self.pail(i) else {
            return String::new();
        };
        let steps = |reach| super::words::steps(reach);
        if !pail.is_ours(self.uid) {
            let nick = super::words::stranger(&pail.nick);
            return format!("Это копилка котика {nick} — вырастить можно только свою");
        } else if pail.is_grown() {
            return format!("Копилка уже самая большая: зона — {}.", steps(pail.reach()));
        } else if pail.owner.is_none() {
            return String::new(); // Ничья не растёт, и игра об этом молчит.
        }
        self.bag.remove(Item::FISH_PAIL, 1);
        let cell = self.buildings[i].cell;
        let Some(pail) = self.pail_mut(i) else {
            return String::new();
        };
        pail.level += 1;
        let (level, reach) = (pail.level, pail.reach());
        self.hear_at(cell, Sound::Coin, -6., 1.3);
        format!(
            "Копилка выросла: уровень {level} из {LEVELS}, зона — {}.",
            steps(reach)
        )
    }

    // ------------------------------------------------------------------ ТЕНИ-ВОРОВКИ

    /// Светит ли на копилку чистый красный луч. Под этим замком тени вытащат за ночь меньше.
    pub fn is_pail_locked(&self, i: usize) -> bool {
        self.order(i) & RED != 0
    }

    /// Есть ли тени что тащить: ночь, рыбки лежат и ночной предел ещё не выбран. Ничью копилку и ту, чей
    /// хозяин не в игре, она не трогает: защитить их некому.
    pub(in crate::world) fn can_rob(&self, i: usize) -> bool {
        let Some(pail) = self.pail(i) else {
            return false;
        };
        let most = if self.is_pail_locked(i) {
            PAIL_LOCK_LOSS
        } else {
            PAIL_NIGHT_LOSS
        };
        pail.fish > 0
            && self.clock.is_night()
            && pail.robbed_tonight(self.clock.day) < most
            && pail.owner.is_some_and(|uid| self.seat_of(uid).is_some())
    }

    /// Тень вытащила рыбку. `false` — тащить нечего.
    pub(in crate::world) fn rob_pail(&mut self, i: usize) -> bool {
        self.can_rob(i) && self.as_owner(i, |world| world.lose_fish(i))
    }

    /// Рыбку вытащили у котика, чей ход.
    fn lose_fish(&mut self, i: usize) -> bool {
        let (day, locked) = (self.clock.day, self.is_pail_locked(i));
        let (cell, is_bird) = (self.buildings[i].cell, self.hero.is_bird());
        let Some(pail) = self.pail_mut(i) else {
            return false;
        };
        let robbed = pail.robbed_tonight(day);
        pail.robbed = (robbed + 1, day);
        if locked {
            pail.held = day;
        }
        // Птичкой хозяин мог стать и после первой кражи: ей говорим своё, раз за ночь.
        let is_news = robbed == 0 || is_bird && pail.told != day;
        if is_bird && is_news {
            pail.told = day;
        }
        pail.take(1);
        self.note_fish(Some(self.uid), household::LOST, 1);
        self.hear_at(cell, Sound::Pickup, -10., 0.6);
        if is_news {
            let words = if is_bird {
                "Тень таскает рыбки из копилки! Плюхни на неё сверху — и она их бросит."
            } else {
                "Тень таскает рыбки из копилки! Прогони её — импульсом, сиреной, взрывом или звоном \
                 сторожа, — и она их бросит."
            };
            self.said.push(words.to_owned());
        }
        true
    }

    /// Тень бросила рыбок. Они возвращаются в копилку, а чему там нет места — в кошелёк хозяина.
    pub(in crate::world) fn give_back(&mut self, catch: Catch) {
        match catch.owner.and_then(|uid| self.seat_of(uid)) {
            Some(who) => self.as_cat(who, |world| world.take_back(catch)),
            None => self.take_back(catch),
        }
    }

    fn take_back(&mut self, catch: Catch) {
        let Catch { fish, pail, owner } = catch;
        let day = self.clock.day;
        let cell = pail;
        let pail = cell.and_then(|cell| self.building_at(cell));
        let Some(pail) = pail.and_then(|i| self.pail_mut(i)) else {
            if owner == Some(self.uid) {
                self.purse.earn(fish, Cause::Back);
                self.note_fish(owner, household::LOST, -fish);
                self.tell_returned(fish, "тебе в кошелёк");
            }
            return;
        };
        let back = fish.min(pail.room());
        pail.fish += back;
        pail.robbed.0 = (pail.robbed_tonight(day) - fish).max(0);
        self.purse.earn(fish - back, Cause::Back);
        self.note_fish(owner, household::LOST, -fish);
        if let Some(cell) = cell {
            self.hear_at(cell, Sound::Coin, -8., 1.2);
        }
        let place = if back == fish {
            "снова в копилке"
        } else {
            "тебе в кошелёк"
        };
        self.tell_returned(fish, place);
    }

    fn tell_returned(&mut self, fish: i32, place: &str) {
        let fish = super::words::fishes(fish);
        self.said
            .push(format!("Тень бросила рыбки: {fish} — {place}."));
    }

    /// Утро после кражи: сколько унесли и как это остановить.
    pub(in crate::world) fn run_pail(&mut self, pail: &mut Pail) {
        let (count, night) = pail.robbed;
        if count == 0 || !(0..self.clock.day).contains(&night) {
            return;
        }
        pail.robbed.0 = 0;
        let advice = if pail.held == night && count == PAIL_LOCK_LOSS {
            "Замок не дал взять больше."
        } else {
            "Поможет пост сторожа или красный луч на копилку."
        };
        let fish = super::words::fishes(count);
        let words = format!("Ночью тени унесли из копилки {fish}. {advice}");
        self.tell(pail.owner, words);
    }

    /// Котик снимает ничью копилку: рыбки из неё — ему.
    pub(in crate::world) fn loot_pail(&mut self, i: usize) {
        if self.pail(i).is_some_and(|pail| pail.owner.is_none()) {
            self.return_fish(i);
        }
    }

    /// Копилки больше нет: рыбки — хозяину в кошелёк.
    pub(in crate::world) fn empty_pail(&mut self, i: usize) {
        if self
            .pail(i)
            .is_some_and(|pail| pail.owner == Some(self.uid))
        {
            self.return_fish(i);
        }
    }

    fn return_fish(&mut self, i: usize) {
        let cell = self.buildings[i].cell;
        let Some(pail) = self.pail_mut(i) else { return };
        let owner = pail.owner.unwrap_or(-1);
        let (fish, mail) = (take(&mut pail.fish), take(&mut pail.mail));
        self.cash_out(&format!("mail_{owner}"), mail);
        self.cash_out(&pail_source(cell), fish - mail);
    }

    /// Кошелёк уже получил из копилки столько рыбок, а в этой записи мира они ещё лежат.
    pub(in crate::world) fn drain_pail(&mut self, cell: Cell, count: i32) {
        let pail = self.building_at(cell).and_then(|i| self.pail_mut(i));
        if let Some(pail) = pail {
            pail.fish = pail.mail.max(pail.fish - count);
        }
    }

    /// То же о рыбках с почты: они могли остаться в копилках или на площадке ракеты.
    pub(in crate::world) fn drain_mail(&mut self, owner: i64, mut count: i32) {
        for building in &mut self.buildings {
            let Work::Pail(pail) = &mut building.work else {
                continue;
            };
            if pail.owner == Some(owner) {
                let paid = count.min(pail.mail);
                pail.fish -= paid;
                pail.mail -= paid;
                count -= paid;
            }
        }
        if count > 0 && self.household(owner).is_some() {
            self.household_mut(owner).mail.drain(count);
        }
    }
}
