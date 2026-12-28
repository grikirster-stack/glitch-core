//! Ловушка у копилки (`NeighborFair._spring`, `_watch`, `trap_fired`; ADR-034, «Ловушка»). Хозяин ставит у копилки
//! заряд и датчик «ЧУЖОЙ»: луч поджигает фитиль, волна отбрасывает налётчика. Кого волна накрыла у копилки
//! отсутствующего хозяина, кого заметил датчик, пока горел фитиль, или чьи постройки стоят у чужой копилки на сервере,
//! тому двор до рассвета закрыт. Вражда от этого не начинается, а хозяин, вернувшись, узнаёт, кого спугнула ловушка.

use super::{raids::RANGE, Fair, GameWorld};
use crate::{
    body::{center, TILE},
    catalog::{
        balance::{BLAST_GUARD, BOMB_NET_RADIUS, SENSOR_RANGE},
        Machine as Kind,
    },
    fair::{Id, RaidMode, MOST_YARDS, NICK},
    godot::{Dictionary, Variant},
    state::State,
    world::STEP,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Ближе стольких клеток к копилке отсутствующего хозяина волна закрывает его двор, и не дальше их от копилки стоит
/// заряд, что срабатывает по датчику.
const REACH: i32 = 8;
/// Раз в столько секунд сервер смотрит, не стоят ли у чужих копилок свои постройки.
const CAMP_EVERY: f64 = 0.5;
/// Ближе стольких клеток к чужой копилке свои постройки закрывают её двор: на сервере взрыв не трогает клетки у чужих
/// построек, и запас бомбы там — её радиус, клетка и ограда, а заряд стоит не дальше радиуса налёта (`camp_reach`).
const CAMP_REACH: i32 = BOMB_NET_RADIUS + 1 + BLAST_GUARD + RANGE;
/// Режим датчика «ЧУЖОЙ».
pub(in crate::world) const STRANGER: u8 = 4;
/// Датчик замечает чужого раз в четверть секунды, а луч доходит до заряда позже: столько секунд до поджога тоже
/// считаем временем, пока горел фитиль (`SEEN_SLACK`).
pub(in crate::world) const SEEN_SLACK: f64 = 1.0;
/// Столько секунд датчик помнит, кого видел.
const SEEN_KEEP: f64 = 60.0;

/// Почему ловушка закрыла двор.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Trap {
    /// Волна сорвала налёт.
    Raid,
    /// Волна накрыла у копилки до налёта.
    Wave,
    /// Свои постройки у чужой копилки. Ловушка не срабатывала, хозяину записи нет.
    Camp,
    /// Заметил датчик, пока горел фитиль, а волна могла и не достать.
    Seen,
}

/// Ловушки этой ночи.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Traps {
    /// К каким дворам до рассвета ловушка его не пустит. Это пишут в файл.
    trapped: Vec<(i64, Vec<Id>)>,
    /// Сколько секунд мягкой посадки было у котика на прошлом шаге: выросло — его накрыла волна.
    soft: Vec<(i64, f64)>,
    /// Через сколько секунд сервер снова посмотрит на постройки у чужих копилок.
    camp: f64,
    /// Кого видели датчики «ЧУЖОЙ»: клетка датчика, номер котика и когда.
    seen: Vec<(Cell, i64, f64)>,
}

impl Traps {
    pub(super) fn has_trapped(&self, uid: i64, target: Id) -> bool {
        let mut trapped = self.trapped.iter();
        trapped.any(|(who, yards)| *who == uid && yards.contains(&target))
    }

    fn close(&mut self, uid: i64, target: Id) {
        match self.trapped.iter_mut().find(|(who, _)| *who == uid) {
            Some((_, yards)) if !yards.contains(&target) => yards.push(target),
            Some(_) => {}
            None => self.trapped.push((uid, Vec::from([target]))),
        }
    }

    /// Запомнить мягкую посадку котика. `true` — она выросла с прошлого шага: волна его накрыла только что.
    fn feel(&mut self, uid: i64, soft: f64) -> bool {
        match self.soft.iter_mut().find(|(who, _)| *who == uid) {
            Some((_, was)) => {
                let hit = soft > *was + 0.01;
                *was = soft;
                hit
            }
            None => {
                self.soft.push((uid, soft));
                false
            }
        }
    }

    fn see(&mut self, sensor: Cell, uid: i64, now: f64) {
        self.seen.retain(|&(_, _, at)| at >= now - SEEN_KEEP);
        match self
            .seen
            .iter_mut()
            .find(|(cell, who, _)| *cell == sensor && *who == uid)
        {
            Some((_, _, at)) => *at = now,
            None => self.seen.push((sensor, uid, now)),
        }
    }

    /// Рассвет: ловушки этой ночи забыты, а датчики помнят, кого видели.
    pub(super) fn dawn(&mut self) {
        self.trapped.clear();
        self.soft.clear();
    }
}

impl Fair {
    /// Ловушки этой ночи из книги (`_traps`): номер игрока — номера дворов. Кривое и чужие номера не берём.
    pub(super) fn read_traps(&mut self, marks: &Variant) {
        let Some(Variant::Dictionary(Dictionary(traps))) = marks.get("trapped") else {
            return;
        };
        for (uid, yards) in traps {
            let (Variant::Int(uid), Some(yards)) = (uid, yards.as_array()) else {
                continue;
            };
            if yards.len() > MOST_YARDS {
                continue;
            }
            let mut kept: Vec<Id> = Vec::new();
            for id in yards {
                let Variant::Int(id) = id else {
                    continue;
                };
                let id = Id::try_from(*id).ok().filter(|&id| self.yard(id).is_some());
                if let Some(id) = id.filter(|id| !kept.contains(id)) {
                    kept.push(id);
                }
            }
            if !kept.is_empty() && !self.traps.trapped.iter().any(|(who, _)| who == uid) {
                self.traps.trapped.push((*uid, kept));
            }
        }
    }

    pub(super) fn save_traps(&self, file: &mut Variant) {
        if self.traps.trapped.is_empty() {
            return;
        }
        let trapped = self.traps.trapped.iter().map(|(uid, yards)| {
            let yards: Variant = yards.iter().map(|&id| i64::from(id)).collect();
            (Variant::Int(*uid), yards)
        });
        file.set(
            "trapped",
            Variant::Dictionary(Dictionary(trapped.collect())),
        );
    }
}

impl GameWorld {
    /// Ловушка закрыла двор `target` налётчику до рассвета (`_spring`). Его налёт, если шёл, сорван.
    pub(super) fn spring(&mut self, uid: i64, id: Id, target: Id, why: Trap) {
        self.fair.raids.drop_run(uid);
        self.fair.traps.close(uid, target);
        let words = match why {
            Trap::Camp => {
                let words = "Свои постройки у чужой копилки мешают её защите. До рассвета этот двор для тебя закрыт.";
                return self.tell_yard(id, words.into());
            }
            Trap::Raid => {
                "Ловушка! Взрывная волна сорвала налёт. До рассвета этот двор для тебя закрыт."
            }
            Trap::Seen => {
                "Ловушка! Тебя заметил датчик у чужой копилки, и заряд сработал. До рассвета этот двор для тебя закрыт."
            }
            Trap::Wave => {
                "Ловушка! Тебя накрыла взрывная волна у чужой копилки. До рассвета этот двор для тебя закрыт."
            }
        };
        let day = self.clock.day;
        let nick = self
            .fair
            .yard(id)
            .map(|yard| yard.nick.chars().take(NICK).collect());
        let victim = &mut self.fair.yard_mut(target).raid;
        (victim.trapped, victim.trap_day) = (nick.unwrap_or_default(), day);
        victim.is_trap_news = true;
        self.tell_yard(id, words.into());
    }

    /// Ловушку не обойти (`_watch`). Сервер следит за каждым, у кого включены налёты, пока он в игре: волна накрыла его
    /// ближе [`REACH`] клеток к копилке отсутствующего хозяина — двор закрыт, шёл налёт или нет. На сервере у той же
    /// копилки стоят его постройки — двор закрыт так же: взрыв там не трогает клетки у чужих построек.
    pub(super) fn watch_traps(&mut self) {
        let absent: Vec<Id> = self
            .fair
            .players()
            .into_iter()
            .filter(|&id| self.is_yard_deserted(id))
            .collect();
        if !self.is_open_to_friends()
            || absent.is_empty()
            || self.fair.members.len() < 2
            || !self.has_fair()
        {
            // Следить не за кем: первая сверка после перерыва волной не считается.
            self.fair.traps.soft.clear();
            return;
        }
        let mut camp = false;
        if self.is_served() {
            let traps = &mut self.fair.traps;
            traps.camp -= STEP;
            if traps.camp <= 0.0 {
                traps.camp = CAMP_EVERY;
                camp = true;
            }
        }
        for who in 0..self.players() {
            let hero = self.cat(who);
            let (dead, at, soft) = (hero.is_dead(), hero.position, hero.cushion());
            let uid = self.uid_of(who);
            let id = self.fair.id_of(uid).filter(|id| !absent.contains(id));
            let Some(id) = id.filter(|_| !dead) else {
                continue;
            };
            let hit = self.fair.traps.feel(uid, soft);
            let is_on = self
                .fair
                .yard(id)
                .is_some_and(|yard| yard.raid.mode == RaidMode::On);
            if !is_on || !hit && !camp {
                continue;
            }
            for &target in &absent {
                let owner = self.fair.owner(target);
                let is_open = self
                    .fair
                    .yard(target)
                    .is_some_and(|yard| yard.raid.mode == RaidMode::On);
                let Some(owner) = owner.filter(|&owner| is_open && owner != uid) else {
                    continue;
                };
                if self.fair.traps.has_trapped(uid, target) {
                    continue;
                }
                let banks: Vec<usize> = self.own_pails(owner).map(|(i, _)| i).collect();
                let reach = f64::from(REACH) * TILE;
                for bank in banks {
                    if at.distance_to(self.bank_center(bank)) > reach {
                        continue;
                    }
                    if hit {
                        let why = if self.fair.raids.is_raiding(uid) {
                            Trap::Raid
                        } else {
                            Trap::Wave
                        };
                        self.spring(uid, id, target, why);
                        break;
                    }
                    if self.is_camped(uid, bank) {
                        self.spring(uid, id, target, Trap::Camp);
                        break;
                    }
                }
            }
        }
    }

    /// Свои постройки у чужой копилки (`_camped`). Только на сервере: там взрыв не трогает клетки у чужих построек, и
    /// постройка налётчика в запасе взрыва не дала бы фитилю хозяина загореться.
    pub(super) fn is_camped(&self, uid: i64, bank: usize) -> bool {
        if !self.is_served() {
            return false;
        }
        let Cell { x, y } = self.buildings[bank].cell;
        (0..self.buildings.len()).any(|i| {
            let cell = self.buildings[i].cell;
            let near = (cell.x - x).abs() <= CAMP_REACH && (cell.y - y).abs() <= CAMP_REACH;
            near && self.builder_of(i) == uid
        })
    }

    /// Кто поставил постройку (`NetLapse.builder_of`): хозяин, а у проката — тот, кто его ставил. Ноль — ничья.
    fn builder_of(&self, i: usize) -> i64 {
        let building = &self.buildings[i];
        match self.owner(i) {
            Some(owner) if building.kind != Kind::SkiRental => owner.max(0),
            _ => building.builder.max(0),
        }
    }

    /// Датчик «ЧУЖОЙ» (`stranger_near`): рядом живой котик, который не хозяин датчика. Кого он видел и когда, мир
    /// запоминает: по этому ловушка знает, кто её вызвал, даже если он успел отбежать.
    pub(in crate::world) fn sees_stranger(&mut self, i: usize) -> bool {
        if !self.is_open_to_friends() {
            return false;
        }
        let (cell, owner) = (self.buildings[i].cell, self.buildings[i].builder);
        let middle = center((cell.x, cell.y));
        let reach = SENSOR_RANGE * TILE;
        let near = |who: usize| {
            let hero = self.cat(who);
            !hero.is_dead() && hero.position.distance_to(middle) <= reach
        };
        let strangers: Vec<i64> = (0..self.players())
            .filter(|&who| self.uid_of(who) != owner && near(who))
            .map(|who| self.uid_of(who))
            .collect();
        let now = self.clock.seconds;
        for &uid in &strangers {
            self.fair.traps.see(cell, uid, now);
        }
        !strangers.is_empty()
    }

    /// Кого датчики «ЧУЖОЙ» хозяина рядом с клеткой видели с этой секунды (`seen_since`). Рядом — не дальше двух
    /// радиусов датчика: дальше луч схемы «Охрана двора» не ведут.
    fn seen_since(&self, owner: i64, cell: Cell, since: f64) -> Vec<i64> {
        let span = 2 * SENSOR_RANGE as i32;
        let is_watch = |sensor: Cell| {
            let near = (sensor.x - cell.x).abs() <= span && (sensor.y - cell.y).abs() <= span;
            let i = self.building_at(sensor).filter(|_| near);
            i.is_some_and(|i| {
                let building = &self.buildings[i];
                let is_mode = self.beams.placed()[i].dir == STRANGER;
                building.kind == Kind::Sensor && is_mode && building.builder == owner
            })
        };
        let mut seen = Vec::new();
        for &(sensor, uid, at) in &self.fair.traps.seen {
            if at >= since && !seen.contains(&uid) && is_watch(sensor) {
                seen.push(uid);
            }
        }
        seen
    }

    /// Заряд, зажжённый лучом, взорвался (`trap_fired`). Стоял он у копилки отсутствующего хозяина — каждому, кого
    /// его датчики «ЧУЖОЙ» видели, пока горел фитиль, двор закрыт до рассвета, достала его волна или нет: раньше
    /// налётчик слышал шипение и отбегал, ведь датчик видит на 8 клеток, а волна динамита достаёт на 5,6.
    pub(in crate::world) fn trap_fired(&mut self, owner: i64, cell: Cell, since: f64) {
        if !self.is_open_to_friends() || !self.has_fair() {
            return;
        }
        let seen = self.seen_since(owner, cell, since);
        let Some(target) = self.fair.id_of(owner).filter(|_| !seen.is_empty()) else {
            return;
        };
        let is_open = self
            .fair
            .yard(target)
            .is_some_and(|yard| yard.raid.mode == RaidMode::On);
        if !is_open || !self.is_yard_deserted(target) {
            return;
        }
        let near = self.own_pails(owner).any(|(i, _)| {
            let bank = self.buildings[i].cell;
            (bank.x - cell.x).abs() <= REACH && (bank.y - cell.y).abs() <= REACH
        });
        if !near {
            return;
        }
        for uid in seen {
            let id = self
                .fair
                .id_of(uid)
                .filter(|&id| id != target && uid != owner);
            let Some(id) = id.filter(|_| !self.fair.traps.has_trapped(uid, target)) else {
                continue;
            };
            if self
                .fair
                .yard(id)
                .is_some_and(|yard| yard.raid.mode == RaidMode::On)
            {
                let why = if self.fair.raids.is_raiding(uid) {
                    Trap::Raid
                } else {
                    Trap::Seen
                };
                self.spring(uid, id, target, why);
            }
        }
    }
}
