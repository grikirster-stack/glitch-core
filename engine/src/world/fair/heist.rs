//! Ночная вылазка (scripts/world/fair_heist.gd): ответ лазутчику соседа. Во вражде со Снежком или Ириской копилка
//! соседа ночью стоит под мигающим красным лучом. Замок погас — E снимает рыбку с крючка. Снял все, по одной на
//! каждую тёмную паузу, — рыбки твои. Нажал при красном — сосед проснулся, и котик откупается рыбкой.
//!
//! Сосед учится: удалась вылазка — на замке крючком больше и рыбкой больше, попался котик — крючком меньше. Снять
//! рыбку может и заводной котик: команда «возьми» у копилки соседа — то же нажатие, а «жди» — пауза. Железный
//! рыбкой не откупается, и спугнуть замок ему можно не один раз за ночь.

use super::{words, Bot, GameWorld};
use crate::{
    body::{cell_of, center, TILE},
    catalog::balance::{
        HEIST_CALL_FROM, HEIST_CALL_TILL, HEIST_FINE, HEIST_GAP, HEIST_GRACE, HEIST_IDLE,
        HEIST_LEASH, HEIST_TOY_REACH, HEIST_TOY_TRIES, HEIST_WISE,
    },
    fair::{Id, Mark, Phase},
    hero::Hero,
    sort::sort_custom,
    sound::Sound,
    state::State,
    world::STEP,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Раз в столько секунд смотрим, кого позвать на вылазку.
const LOOK: f64 = 1.0;

/// Вылазка, которая уже идёт.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Heist {
    owner: i64,
    rival: Bot,
    /// Столько рыбок уже снято с крючков.
    count: i32,
    /// Сколько секунд прошло с прошлого нажатия.
    since: f64,
    /// Замок с тех пор горел: тёмная пауза новая.
    is_fresh: bool,
    /// Снимает заводной котик. Своими лапами счёт другой.
    by_toy: bool,
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Heists {
    runs: Vec<Heist>,
    /// Сколько секунд подряд горит замок Снежка и Ириски.
    red: [f64; 2],
    look: f64,
}

/// Чем кончилось «возьми» заводного котика у копилки соседа.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(in crate::world) enum Pick {
    /// Снимать сейчас нечего.
    NotNow,
    /// Замок горел.
    Red,
    Hooked,
    /// Рыбки у хозяина, остаток ленты не нужен.
    Won,
}

impl Heists {
    fn is_red(&self, rival: Bot) -> bool {
        // Первые доли секунды не в счёт: нажатие в темноте не должно обернуться тревогой.
        self.red[rival as usize] >= HEIST_GRACE
    }

    fn drop_run(&mut self, owner: i64) {
        self.runs.retain(|run| run.owner != owner);
    }

    /// Вылазки в числах: по ним их сверяют с игрой.
    pub fn numbers(&self) -> Vec<f64> {
        let runs = self.runs.iter().flat_map(|run| {
            [
                run.owner as f64,
                run.rival.id().into(),
                run.count.into(),
                run.since,
                u8::from(run.is_fresh).into(),
                u8::from(run.by_toy).into(),
            ]
        });
        runs.chain(self.red).collect()
    }
}

impl GameWorld {
    /// Шаг вылазок (`tick`).
    pub(super) fn run_heists(&mut self) {
        for bot in Bot::ALL {
            let bank = self.rival_bank(bot);
            let is_locked = bank.is_some_and(|bank| self.is_pail_locked(bank));
            let red = &mut self.fair.heists.red[bot as usize];
            *red = if is_locked { *red + STEP } else { 0.0 };
        }
        let mut runs = core::mem::take(&mut self.fair.heists.runs);
        runs.retain_mut(|run| {
            run.since += STEP;
            run.is_fresh |= self.fair.heists.is_red(run.rival);
            let leash = if run.by_toy {
                HEIST_TOY_REACH
            } else {
                HEIST_LEASH
            };
            let hero = self.seat_of(run.owner).map(|who| self.cat(who));
            let hero = hero.filter(|hero| !hero.is_dead());
            let bank = self
                .yard_cell(run.rival)
                .filter(|&bank| self.can_heist(run.owner, bank));
            hero.zip(bank).is_some_and(|(hero, Cell { x, y })| {
                let far = hero.position.distance_to(center((x, y)));
                run.since <= HEIST_IDLE && far <= leash * TILE
            })
        });
        self.fair.heists.runs = runs;
        let heists = &mut self.fair.heists;
        heists.look -= STEP;
        if heists.look > 0.0 {
            return;
        }
        heists.look = LOOK;
        let hour = self.clock.night_share().unwrap_or(-1.0);
        if !(HEIST_CALL_FROM..=HEIST_CALL_TILL).contains(&hour) {
            return;
        }
        let owners: Vec<i64> = self.fair.members.iter().map(|&(owner, _)| owner).collect();
        for owner in owners {
            self.call_to_heist(owner);
        }
    }

    /// Может ли котик сейчас снять рыбку с этой копилки: ночь вражды с её хозяином, замок стоит, и вылазки этой ночью
    /// ещё не было (`open_for`).
    pub fn can_heist(&self, owner: i64, bank: Cell) -> bool {
        let Some(rival) = Bot::ALL
            .into_iter()
            .find(|&bot| self.yard_cell(bot) == Some(bank))
        else {
            return false;
        };
        let yard = self.fair.id_of(owner).and_then(|id| self.fair.yard(id));
        let is_due = yard.is_some_and(|yard| {
            let feud = &yard.feud;
            feud.phase == Phase::Play
                && feud.rival == rival.id()
                && yard.night.heist_day != self.clock.day
        });
        is_due
            && self.clock.is_night()
            && self.has_fair()
            && self.danger() > 0.0
            && self.rival_bank(rival).is_some()
            && self.has_lock(rival)
    }

    /// Горит ли сейчас замок на этой копилке: снимать рыбку нельзя.
    pub fn is_heist_red(&self, bank: Cell) -> bool {
        let bank = self.building_at(bank);
        bank.is_some_and(|bank| self.is_pail_locked(bank))
    }

    /// Раз за вражду, в начале ночи: где копилка соседа и как с ней быть. Мирным не говорят ничего (`_call`).
    fn call_to_heist(&mut self, owner: i64) {
        let Some((id, rival)) = self.neighbor_feud(owner) else {
            return;
        };
        let is_told = self.fair.yard(id).is_none_or(|yard| yard.night.is_told);
        let hero = self.seat_of(owner).map(|who| self.cat(who));
        let hero = hero.filter(|hero| !is_told && !hero.is_dead());
        let bank = self
            .yard_cell(rival)
            .filter(|&bank| self.can_heist(owner, bank));
        let (Some(hero), Some(bank)) = (hero, bank) else {
            return;
        };
        let steps = bank.x - cell_of(hero.position).0;
        if self.spare_fish(rival.owner()) > 0 {
            self.fair.yard_mut(id).night.is_told = true;
            self.tell_yard(id, words::heist_calls(rival, steps));
        }
    }

    /// E у копилки соседа (`press`).
    pub(in crate::world) fn press_heist(&mut self, bank: usize) {
        let (owner, cell) = (self.uid, self.buildings[bank].cell);
        if self.hero.is_dead() || !self.can_heist(owner, cell) {
            return;
        }
        let Some((id, rival)) = self.neighbor_feud(owner) else {
            return;
        };
        if self.fair.heists.is_red(rival) {
            return self.raise_alarm(id, rival);
        } else if self.spare_fish(rival.owner()) <= 0 {
            return self.said.push(words::only_wages(rival));
        }
        let run = self.heist_of(owner, rival, false);
        // Одна тёмная пауза — одно нажатие. Огонёк погас совсем — хватит и времени.
        if !run.is_fresh && run.since < HEIST_GAP {
            return self.said.push(words::HEIST_HUSH.into());
        }
        self.unhook(run, id, bank);
    }

    /// Вылазка этого котика. Лапами и заводным котиком счёт разный: сменил — начинай заново (`_run_of`).
    fn heist_of(&mut self, owner: i64, rival: Bot, by_toy: bool) -> Heist {
        let runs = &mut self.fair.heists.runs;
        let known = runs.iter().find(|run| run.owner == owner);
        let known = known.filter(|run| run.by_toy == by_toy).copied();
        known.unwrap_or_else(|| {
            let run = Heist {
                owner,
                rival,
                count: 0,
                since: 0.0,
                is_fresh: true,
                by_toy,
            };
            match runs.iter_mut().find(|run| run.owner == owner) {
                Some(old) => *old = run,
                None => runs.push(run),
            }
            run
        })
    }

    /// Рыбка снята с крючка. Крючки кончились — вылазка удалась (`_hook`).
    fn unhook(&mut self, mut run: Heist, id: Id, bank: usize) -> bool {
        let Some(night) = self.fair.yard(id).map(|yard| yard.night) else {
            return false;
        };
        let hooks = night.hooks();
        (run.count, run.since, run.is_fresh) = (run.count + 1, 0.0, false);
        let mut runs = self.fair.heists.runs.iter_mut();
        if let Some(known) = runs.find(|known| known.owner == run.owner) {
            *known = run;
        }
        let cell = self.buildings[bank].cell;
        if run.count < hooks {
            let pitch = 1.0 + 0.2 * f64::from(run.count);
            self.hear_at(cell, Sound::Pickup, -10.0, pitch);
            let words = words::hooked(run.count, hooks, run.by_toy);
            self.tell(Some(run.owner), words);
            return false;
        }
        let fish = self.take_ransom(run.owner, run.rival, night.prize());
        if fish == 0 {
            return false;
        }
        self.as_heister(run.owner, |world| {
            world.hear(Sound::Fanfare, -12.0, 1.3);
            world.hero.feats.cheered = true;
        });
        self.tell_yard(id, words::heist_won(run.rival, fish));
        if run.by_toy {
            self.give_mark(id, Mark::Toy);
        }
        if night.wise >= HEIST_WISE {
            self.give_mark(id, Mark::Paws);
        } else {
            let night = &mut self.fair.yard_mut(id).night;
            night.wise += 1;
            let words = words::grew_wise(night.hooks(), night.prize());
            self.tell_yard(id, words);
        }
        self.close_heist(run.owner, id, 0);
        true
    }

    pub(super) fn as_heister(&mut self, owner: i64, act: impl FnOnce(&mut Self)) {
        if let Some(who) = self.seat_of(owner) {
            self.as_cat(who, act);
        }
    }

    /// Нажал при красном: сосед проснулся. Откуп — рыбка из своей копилки сверх зарплат, нет её — даром (`_alarm`).
    fn raise_alarm(&mut self, id: Id, rival: Bot) {
        self.hear(Sound::CatMeow, -4.0, 0.7);
        let owner = self.uid;
        let mut banks: Vec<_> = self
            .own_pails(owner)
            .map(|(i, pail)| (pail.fish, i))
            .collect();
        sort_custom(&mut banks, |a, b| a.0 > b.0);
        let richest = banks.first().map(|&(_, i)| i);
        let home = self.rival_bank(rival);
        let has_room = home
            .and_then(|home| self.pail(home))
            .is_some_and(|home| home.room() > 0);
        let mut paid = 0;
        if let (Some(from), Some(home), true) = (richest, home, has_room) {
            let spares = self.spare_fish(owner) > 0;
            if spares
                && self
                    .pail_mut(from)
                    .is_some_and(|pail| pail.take(HEIST_FINE))
            {
                paid = self.pail_mut(home).map_or(0, |home| home.put(HEIST_FINE));
                self.note_theft(owner, paid);
            }
        }
        self.tell_yard(id, words::heist_failed(rival, paid));
        self.fool_neighbor(id);
        self.close_heist(owner, id, 1);
    }

    /// Котик попался — сосед успокоился: крючком на замке меньше.
    fn fool_neighbor(&mut self, id: Id) {
        let night = &mut self.fair.yard_mut(id).night;
        night.wise = (night.wise - 1).max(0);
    }

    /// Вылазка этой ночи кончилась: 0 — удалась, 1 — попался (`_close`).
    fn close_heist(&mut self, owner: i64, id: Id, what: usize) {
        const MOST: i32 = 9999;
        self.fair.heists.drop_run(owner);
        let day = self.clock.day;
        let night = &mut self.fair.yard_mut(id).night;
        let sum = night.heists.get_or_insert([0; 2]);
        sum[what] = (sum[what] + 1).min(MOST);
        night.heist_day = day;
    }

    // ------------------------------------------------------------------ ЗАВОДНОЙ КОТИК

    /// Это копилка Снежка или Ириски: котик встаёт перед ней, как у стены.
    pub(in crate::world) fn is_rival_bank(&self, cell: Cell) -> bool {
        let pail = self.building_at(cell).and_then(|i| self.pail(i));
        pail.is_some_and(|pail| pail.owner.and_then(Bot::of_owner).is_some())
    }

    /// Чья это вылазка: ближний к копилке котик, которому она сейчас открыта (`_boss`).
    fn heist_boss(&self, bank: Cell) -> Option<i64> {
        let at = center((bank.x, bank.y));
        let far = |hero: &Hero| hero.position.distance_to(at);
        let mut best = (HEIST_TOY_REACH * TILE, None);
        for (who, hero) in self.cats().enumerate() {
            let owner = self.uid_of(who);
            if !hero.is_dead() && far(hero) <= best.0 && self.can_heist(owner, bank) {
                best = (far(hero), Some(owner));
            }
        }
        best.1
    }

    /// «Возьми» у копилки соседа. Тревоги считают котику: третья за ночь — сосед проснулся, но рыбкой за железного не
    /// платят (`toy`).
    pub(in crate::world) fn pick_lock(&mut self, bank: Cell) -> Pick {
        let owner = self.heist_boss(bank);
        let feud = owner.and_then(|owner| Some((owner, self.neighbor_feud(owner)?)));
        let (Some((owner, (id, rival))), Some(pail)) = (feud, self.building_at(bank)) else {
            return Pick::NotNow;
        };
        if self.fair.heists.is_red(rival) {
            self.fair.heists.drop_run(owner);
            let day = self.clock.day;
            let reds = &mut self.fair.yard_mut(id).night.reds;
            *reds = match *reds {
                (night, count) if night == day => (day, count + 1),
                _ => (day, 1),
            };
            let left = HEIST_TOY_TRIES - reds.1;
            if left > 0 {
                self.tell(Some(owner), words::toy_scared(left));
            } else {
                self.tell_yard(id, words::toy_failed(rival));
                self.fool_neighbor(id);
                self.close_heist(owner, id, 1);
            }
            return Pick::Red;
        } else if self.spare_fish(rival.owner()) <= 0 {
            self.tell(Some(owner), words::only_wages(rival));
            return Pick::NotNow;
        }
        let run = self.heist_of(owner, rival, true);
        // Второе «возьми» в ту же тёмную паузу — вхолостую: лента идёт дальше.
        if !run.is_fresh && run.since < HEIST_GAP {
            return Pick::Hooked;
        }
        if self.unhook(run, id, pail) {
            Pick::Won
        } else {
            Pick::Hooked
        }
    }
}
