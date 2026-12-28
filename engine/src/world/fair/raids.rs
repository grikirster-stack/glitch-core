//! Налёт игрока на двор другого игрока (`NeighborFair`, `Act.RAID`; ADR-034, «Налёт»). Оба двора разрешили налёты,
//! хозяина копилки нет в игре, на дворе ночь. Семь секунд у его копилки — и до трёх рыбок, из-под замка одна, уходят
//! в свою копилку. Запас на зарплаты не трогают, оплаченный сторож копилку не отдаёт. У ограбленного потом передышка
//! до конца полной смены, а дворы начинают вражду. Ловушки, что срывают налёт, — в `traps`.

use super::{traps::Trap, Fair, GameWorld, CHANGED};
use crate::{
    body::{center, TILE},
    catalog::balance::GUARD_RADIUS,
    fair::{Id, Phase, RaidMode, RAID_MOST},
    math::Vec2,
    state::State,
    world::{work::Job, STEP},
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

/// Столько секунд налётчик стоит у копилки.
const SECONDS: f64 = 7.0;
/// Так близко, в клетках, к копилке надо подойти и стоять, пока идёт налёт.
pub(super) const RANGE: i32 = 3;
/// Из-под замка уносят одну рыбку.
const LOCKED_MOST: i32 = 1;
const FAILED: &str = "Налёт сорвался.";

/// Налёт, который идёт.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Raid {
    raider: i64,
    /// На чей двор и к какой копилке.
    target: Id,
    bank: Cell,
    /// Сколько секунд ещё стоять.
    left: f64,
}

/// Налёты этой ночи. Их не записывают: игру закрыли — налёт сорвался.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Raids {
    runs: Vec<Raid>,
}

impl Raids {
    pub(super) fn is_raiding(&self, uid: i64) -> bool {
        self.runs.iter().any(|run| run.raider == uid)
    }

    pub(super) fn drop_run(&mut self, uid: i64) {
        self.runs.retain(|run| run.raider != uid);
    }
}

impl Fair {
    /// Двор ушёл из игры, из ярмарки или из вражды: его налёт и налёты на него кончаются молча (`_cancel_raids`).
    pub(super) fn cancel_raids(&mut self, id: Id) {
        let members = &self.members;
        self.raids.runs.retain(|run| {
            let is_own = members.contains(&(run.raider, id));
            !is_own && run.target != id
        });
    }
}

impl GameWorld {
    /// Разрешить налёты — со следующего сыгранного рассвета, запретить — сразу (`Act.RAID_MODE`). Кто сам ходил в
    /// налёт, тот запретит их только через рассвет: у ограбленного должна быть ночь на ответ.
    pub(super) fn allow_raids(&mut self, id: Id, allow: bool) -> Result<(), &'static str> {
        if !self.is_open_to_friends() {
            return Err(CHANGED);
        }
        let day = self.clock.day;
        let raid = &mut self.fair.yard_mut(id).raid;
        match (allow, raid.mode) {
            (true, RaidMode::Safe) => raid.mode = RaidMode::Queued,
            (false, RaidMode::Queued | RaidMode::On) => {
                if raid.is_bound(day) {
                    return Err(
                        "Был налёт — теперь очередь соседа. Запретить налёты можно через рассвет.",
                    );
                }
                raid.mode = RaidMode::Safe;
                self.fair.cancel_raids(id);
            }
            _ => return Err(CHANGED),
        }
        Ok(())
    }

    /// Может ли игрок со своего двора пойти в налёт на этот (`_can_raid`): оба разрешили налёты, хозяина цели нет в
    /// игре, у неё не передышка, этой смены оба ещё не были в налёте, ловушка его не спугнула. Свободный идёт на
    /// свободного и не после своего вызова, а кто враждует — только на соперника.
    pub(super) fn can_raid(&self, uid: i64, id: Id, target: Id) -> bool {
        let (Some(yard), Some(other)) = (self.fair.yard(id), self.fair.yard(target)) else {
            return false;
        };
        let Some(owner) = self.fair.owner(target) else {
            return false;
        };
        let raided = &self.fair.raided;
        let is_open = self.is_open_to_friends()
            && self.is_yard_deserted(target)
            && !self.is_yard_deserted(id)
            && yard.raid.mode == RaidMode::On
            && other.raid.mode == RaidMode::On
            && !other.raid.rests
            && !raided.contains(&uid)
            && !raided.contains(&owner)
            && owner != uid
            && !self.fair.traps.has_trapped(uid, target);
        if !is_open {
            return false;
        }
        if yard.feud.is_free() {
            return other.feud.is_free() && !self.fair.invited.contains(&uid);
        }
        yard.feud.rival == target
    }

    /// Начать налёт котика, чей ход (`Act.RAID`). Отказ — словами, а у ловушки он без слов: она сказала сама.
    pub(super) fn start_raid(&mut self, id: Id, target: Id) -> Result<&'static str, &'static str> {
        let uid = self.uid;
        if self.fair.traps.has_trapped(uid, target) {
            return Err("Ловушка тебя спугнула: к этому двору до рассвета не подойти.");
        }
        if self.fair.raids.is_raiding(uid) || !self.can_raid(uid, id, target) {
            return Err(CHANGED);
        }
        if !self.clock.is_night() {
            return Err("Для налёта дождись ночи.");
        }
        let owner = self.fair.owner(target).ok_or(CHANGED)?;
        let at = self.hero.position;
        let bank = self.raid_bank(owner, at);
        if bank.is_none() {
            let closest = self.nearest_pail(owner, at, false);
            if let Some(closest) = closest.filter(|&i| self.is_near_bank(at, i)) {
                if self.is_guarded(closest) {
                    return Err("Копилку охраняет сторож.");
                }
                return Err("Свободных рыбок нет. Запас на зарплаты защищён.");
            }
        }
        let Some(bank) = bank.filter(|&i| self.is_near_bank(at, i)) else {
            return Err("Подойди к чужой копилке на три клетки.");
        };
        if self.nearest_pail(uid, at, true).is_none() {
            return Err("Нужна своя копилка со свободным местом.");
        }
        // Свои постройки у чужой копилки глушили бы заряд хозяина: ждать, пока их заметят, не будем.
        if self.is_camped(uid, bank) {
            self.spring(uid, id, target, Trap::Camp);
            return Err("");
        }
        let bank_cell = self.buildings[bank].cell;
        self.fair.raids.runs.push(Raid {
            raider: uid,
            target,
            bank: bank_cell,
            left: SECONDS,
        });
        if self.is_pail_locked(bank) {
            return Ok(
                "Копилка под замком: унесёшь не больше одной рыбки. Оставайся рядом 7 секунд.",
            );
        }
        Ok("Налёт! Оставайся у копилки 7 секунд.")
    }

    /// Шаг налётов (`tick`). Котик ушёл от копилки — в том числе от толчка волной, — не стало его, ярмарки, ночи
    /// или права на налёт: налёт сорвался, рыбки на месте. Выстоял — рыбки в своей копилке.
    pub(super) fn run_raids(&mut self) {
        let runs = core::mem::take(&mut self.fair.raids.runs);
        let mut kept = Vec::new();
        for mut run in runs {
            let Some(id) = self.fair.id_of(run.raider) else {
                continue;
            };
            let Some((at, bank)) = self.raid_holds(&run, id) else {
                self.tell_yard(id, FAILED.into());
                continue;
            };
            run.left -= STEP;
            if run.left > 0.0 {
                kept.push(run);
                continue;
            }
            self.carry_loot(run, id, at, bank);
        }
        kept.append(&mut self.fair.raids.runs);
        self.fair.raids.runs = kept;
    }

    /// Налёт ещё идёт: где налётчик и чья копилка у него перед носом.
    fn raid_holds(&self, run: &Raid, id: Id) -> Option<(Vec2, usize)> {
        let hero = self.seat_of(run.raider).map(|who| self.cat(who));
        let at = hero.filter(|hero| !hero.is_dead())?.position;
        let bank = self.building_at(run.bank)?;
        let owner = self.fair.owner(run.target);
        let is_targets = self.pail(bank).is_some_and(|pail| pail.owner == owner);
        let holds = owner.is_some()
            && is_targets
            && self.has_fair()
            && self.clock.is_night()
            && self.is_near_bank(at, bank)
            && self.can_raid(run.raider, id, run.target);
        holds.then_some((at, bank))
    }

    /// Семь секунд выстояны: рыбки — в ближнюю свою копилку, у ограбленного передышка, дворы враждуют.
    fn carry_loot(&mut self, run: Raid, id: Id, at: Vec2, bank: usize) {
        let Raid { raider, target, .. } = run;
        let Some(owner) = self.fair.owner(target) else {
            return;
        };
        let dest = self.nearest_pail(raider, at, true);
        let most = if self.is_pail_locked(bank) {
            LOCKED_MOST
        } else {
            RAID_MOST
        };
        let fish = self.pail(bank).map_or(0, |pail| pail.fish);
        let mut amount = most.min(fish.min(self.spare_fish(owner)));
        if let Some(room) = dest
            .and_then(|dest| self.pail(dest))
            .map(|pail| pail.room())
        {
            amount = amount.min(room);
        }
        let is_guarded = self.is_guarded(bank);
        let took = dest.is_some()
            && !is_guarded
            && self.pail_mut(bank).is_some_and(|pail| pail.take(amount));
        let Some(dest) = dest.filter(|_| took) else {
            return self.tell_yard(id, FAILED.into());
        };
        if let Some(pail) = self.pail_mut(dest) {
            pail.put(amount);
        }
        self.note_raid(owner, amount);
        let fair = &mut self.fair;
        for uid in [raider, owner] {
            if !fair.raided.contains(&uid) {
                fair.raided.push(uid);
            }
        }
        let day = self.clock.day;
        let nick = fair
            .yard(id)
            .map(|yard| yard.nick.clone())
            .unwrap_or_default();
        let victim = &mut fair.yard_mut(target).raid;
        (victim.taken, victim.raider, victim.day) = (amount, nick, day);
        (victim.rests, victim.is_news) = (true, true);
        let yard = fair.yard_mut(id);
        yard.raid.own = day;
        if yard.feud.phase < Phase::Ready {
            yard.offer(target, Phase::Ready);
            fair.yard_mut(target).offer(id, Phase::Ready);
            if !fair.invited.contains(&raider) {
                fair.invited.push(raider);
            }
        }
        self.tell_yard(id, format!("Налёт удался! В твоей копилке +{amount}."));
    }

    /// Копилка, к которой можно сейчас пойти в налёт на этот двор: строка таблицы ярмарки ведёт к ней. `None` — налёт
    /// невозможен.
    pub(in crate::world) fn raid_target(&self, target: Id) -> Option<Cell> {
        let (uid, at) = (self.uid, self.hero.position);
        let id = self.fair.id_of(uid)?;
        let is_on = self.fair.yard(id)?.raid.mode == RaidMode::On;
        let has_room = is_on && self.nearest_pail(uid, at, true).is_some();
        if !self.is_open_to_friends() || !has_room || !self.can_raid(uid, id, target) {
            return None;
        }
        let bank = self.raid_bank(self.fair.owner(target)?, at)?;
        Some(self.buildings[bank].cell)
    }

    // ------------------------------------------------------------------ КОПИЛКИ

    /// Ближняя своя копилка игрока, если надо — со свободным местом (`_nearest`). Общие не в счёт.
    pub(super) fn nearest_pail(&self, owner: i64, at: Vec2, need_room: bool) -> Option<usize> {
        let pails = self
            .own_pails(owner)
            .filter(|(_, pail)| !need_room || pail.room() > 0);
        let far = |i: usize| self.bank_center(i).distance_squared_to(at);
        let pails = pails.map(|(i, _)| (i, far(i)));
        pails.min_by(|a, b| a.1.total_cmp(&b.1)).map(|(i, _)| i)
    }

    /// Ближняя копилка хозяина, из которой налёт унесёт рыбок: есть рыбки сверх зарплат, и сторожа рядом нет
    /// (`_nearest_raid_bank`).
    fn raid_bank(&self, owner: i64, at: Vec2) -> Option<usize> {
        if self.spare_fish(owner) <= 0 {
            return None;
        }
        let pails = self.own_pails(owner).filter(|(_, pail)| pail.fish > 0);
        let pails = pails.map(|(i, _)| (i, self.bank_center(i).distance_squared_to(at)));
        let mut best: Option<(usize, f64)> = None;
        for (i, far) in pails {
            if best.is_none_or(|(_, best)| far < best) && !self.is_guarded(i) {
                best = Some((i, far));
            }
        }
        best.map(|(i, _)| i)
    }

    /// Копилку стережёт сторож её хозяина: смена оплачена, он на дежурстве и пост рядом (`_guarded`).
    pub(super) fn is_guarded(&self, bank: usize) -> bool {
        let owner = self.pail(bank).and_then(|pail| pail.owner);
        let middle = self.bank_center(bank);
        let reach = f64::from(GUARD_RADIUS) * TILE;
        (0..self.buildings.len()).any(|i| {
            let Some(place) = self.workplace(i) else {
                return false;
            };
            matches!(place.job, Job::Guard(_))
                && place.owner == owner
                && self.is_paid(i)
                && place.is_on_duty()
                && self.bank_center(i).distance_to(middle) <= reach
        })
    }

    /// Котик стоит у копилки: не дальше [`RANGE`] клеток (`_in_range`).
    fn is_near_bank(&self, at: Vec2, bank: usize) -> bool {
        at.distance_to(self.bank_center(bank)) <= f64::from(RANGE) * TILE
    }

    /// Середина клетки постройки.
    pub(super) fn bank_center(&self, i: usize) -> Vec2 {
        let Cell { x, y } = self.buildings[i].cell;
        center((x, y))
    }
}
