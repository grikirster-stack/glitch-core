//! Лазутчик соседа (scripts/world/fair_spy.gd): раз за ночь, пока идёт вражда со Снежком или Ириской, сосед
//! подсылает к копилке игрока тень. Она крадётся, возится у копилки и уносит одну рыбку — в копилку соседа. Коснулся
//! её или прогнал чем угодно — рыбка вернулась, а сосед откупается. Замок на копилке оставляет её ни с чем, а тот, что
//! захлопнулся уже у неё за спиной, — световой капкан — ловит сам.
//!
//! Очки ярмарки от этого не меняются, рыбки только переходят от двора к двору. Ходит лазутчик, как тень
//! (`phantom/sneak.rs`), а здесь — куда ему и когда.

use super::{words, Bot, GameWorld};
use crate::{
    body::{cell_of, center},
    catalog::balance::{
        MAX_PHANTOMS, SPY_CALM, SPY_FROM, SPY_LEAVE, SPY_PATIENCE, SPY_RANSOM, SPY_RUN, SPY_SCARED,
        SPY_TILL, SPY_TOUCH, SPY_TRAP_RANSOM, SPY_WORK,
    },
    fair::{Id, Mark, Phase},
    hero::Hero,
    math::Vec2,
    night::is_quiet,
    sort::sort_custom,
    sound::Sound,
    state::State,
    world::{guests::moving::change, Cause, Phantom, STEP},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::take;

/// Раз в столько секунд соседи смотрят, не пора ли послать лазутчика. Теней в мире слишком много — смотрят снова
/// через [`CROWDED`].
const LOOK: f64 = 0.5;
const CROWDED: f64 = 5.0;
/// Ушедший тает столько секунд.
const FADE: f64 = 1.0;
/// С такого расстояния он достаёт до копилки.
const REACH: f64 = 28.0;
/// До стольких копилок он ищет дорогу за ночь.
const TRIES: usize = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Stage {
    /// Крадётся к копилке.
    Sneaks,
    /// Возится у неё.
    Works,
    /// Бежит с рыбкой.
    Runs,
    /// Уходит ни с чем.
    Leaves,
    /// Пойман или скрылся и теперь тает.
    Fades,
}

/// Одна вылазка.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Job {
    /// Чью копилку обчищают и двор этого котика.
    owner: i64,
    yard: Id,
    rival: Bot,
    /// Номер тени.
    shade: i64,
    bank: Cell,
    has_fish: bool,
    stage: Stage,
    left: f64,
    /// Сколько секунд подряд копилка стоит без замка.
    calm: f64,
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Spies {
    jobs: Vec<Job>,
    /// Чью рыбку лазутчик держал, когда мир записали. Её возвращают на первом шаге.
    owed: Vec<i64>,
    /// Через сколько секунд соседи посмотрят снова.
    look: f64,
    /// Скольких уже послали: номера у них меньше нуля и с ночными тенями не спорят.
    sent: i64,
}

/// На чём лазутчика поймали.
#[derive(Clone, Copy, Eq, PartialEq)]
enum Trap {
    /// Котик дотянулся, или его прогнали: импульс, сирена, сторож, взрыв, плюх, звёздочка, маяк.
    Paws,
    /// На него наехал заводной котик.
    Toy,
    /// Замок захлопнулся сам.
    Light,
}

impl Spies {
    /// Мир записали, пока лазутчик держал рыбку этого котика.
    pub fn owe(&mut self, owner: i64) {
        if !self.owed.contains(&owner) {
            self.owed.push(owner);
        }
    }

    /// Чьи рыбки сейчас в лапах у лазутчиков. Самих вылазок в файле мира нет (`held`).
    pub fn held(&self) -> Vec<i64> {
        let jobs = self.jobs.iter().filter(|job| job.has_fish);
        jobs.map(|job| job.owner)
            .chain(self.owed.iter().copied())
            .collect()
    }

    /// Копилка котика `from` теперь у котика `to`.
    pub fn make_over(&mut self, from: i64, to: i64) {
        let jobs = self.jobs.iter_mut().map(|job| &mut job.owner);
        let owners = jobs.chain(&mut self.owed);
        owners.for_each(|uid| change(uid, from, to));
    }

    fn is_busy(&self, owner: i64) -> bool {
        self.jobs.iter().any(|job| job.owner == owner)
    }

    /// Вылазки в числах: по ним их сверяют с игрой.
    pub fn numbers(&self) -> Vec<f64> {
        let jobs = self.jobs.iter().flat_map(|job| {
            [
                job.owner as f64,
                job.rival.id().into(),
                u8::from(job.has_fish).into(),
                f64::from(job.stage as u8),
                job.left,
                job.calm,
            ]
        });
        jobs.collect()
    }
}

impl GameWorld {
    /// Двор котика, которому сосед сейчас вредит, и кто этот сосед (`_feud`).
    pub(super) fn neighbor_feud(&self, owner: i64) -> Option<(Id, Bot)> {
        let id = self.fair.id_of(owner)?;
        let feud = &self.fair.yard(id)?.feud;
        let rival = Bot::of(feud.rival).filter(|_| feud.phase == Phase::Play)?;
        let is_on = self.has_fair() && self.danger() > 0.0 && !self.is_yard_deserted(id);
        is_on.then_some((id, rival))
    }

    /// Копилка под вывеской соседа (`rival_bank`).
    pub(super) fn rival_bank(&self, bot: Bot) -> Option<usize> {
        let bank = self.building_at(self.yard_cell(bot)?)?;
        self.pail(bank).map(|_| bank)
    }

    /// Шаг лазутчиков и тех, кто их посылает (`tick`).
    pub(super) fn run_spies(&mut self) {
        for owner in take(&mut self.fair.spies.owed) {
            self.return_loot(owner, None);
        }
        let mut pack = take(&mut self.phantoms);
        let jobs = take(&mut self.fair.spies.jobs);
        for mut job in jobs {
            let shade = pack.iter_mut().find(|shade| shade.number() == job.shade);
            let goes_on = match shade {
                Some(shade) => self.run_job(&mut job, shade),
                None => {
                    self.drop_loot(&mut job);
                    false
                }
            };
            if goes_on {
                self.fair.spies.jobs.push(job);
            } else {
                pack.retain(|shade| shade.number() != job.shade);
            }
        }
        self.phantoms = pack;
        let spies = &mut self.fair.spies;
        spies.look -= STEP;
        if spies.look > 0.0 {
            return;
        }
        spies.look = LOOK;
        let hour = self.clock.night_share().unwrap_or(-1.0);
        if !(SPY_FROM..=SPY_TILL).contains(&hour) {
            return;
        }
        let owners: Vec<i64> = self.fair.members.iter().map(|&(owner, _)| owner).collect();
        for owner in owners {
            if !self.fair.spies.is_busy(owner) {
                self.send_spy(owner);
            }
        }
    }

    // ------------------------------------------------------------------ КОГДА ПРИХОДИТ

    /// Послать лазутчика к самой полной копилке, до которой есть дорога с улицы. Все за стенами — этой ночью он не
    /// придёт (`_send`).
    fn send_spy(&mut self, owner: i64) {
        let Some((id, rival)) = self.neighbor_feud(owner) else {
            return;
        };
        let day = self.clock.day;
        let came = self.fair.yard(id).map(|yard| yard.night.spy_day);
        let hero = self.seat_of(owner).map(|who| self.cat(who));
        if came == Some(day)
            || is_quiet(day as i32, self.rainbow.hold.is_some())
            || hero.is_none_or(Hero::is_dead)
            || self.spare_fish(owner) <= 0
        {
            return;
        }
        let banks = self.own_pails(owner);
        let mut banks: Vec<_> = banks
            .map(|(i, pail)| (pail.fish, self.buildings[i].cell))
            .collect();
        sort_custom(&mut banks, |a, b| a.0 > b.0);
        let home = self.yard_cell(rival);
        let outside = self.cats().filter(|hero| !hero.indoors);
        let busy: Vec<Cell> = outside
            .map(|hero| {
                let (x, y) = cell_of(hero.position);
                Cell { x, y }
            })
            .collect();
        let mut ground = self.raid_ground();
        let mut banks = banks.into_iter().take(TRIES).filter(|(fish, _)| *fish > 0);
        let way = banks.find_map(|(_, bank)| {
            let toward = home.map_or(0, |home| (home.x - bank.x).signum());
            Some((bank, ground.outpost(bank, toward, &busy)?))
        });
        if let Some((bank, from)) = way {
            if self.phantoms.len() as i32 >= MAX_PHANTOMS {
                self.fair.spies.look = CROWDED;
                return;
            }
            self.launch_spy(owner, id, rival, bank, from);
        }
        self.fair.yard_mut(id).night.spy_day = day;
        if way.is_some() {
            self.tell_yard(id, words::spy_comes(rival));
            self.as_heister(owner, |world| world.hero.feats.startled = true);
        }
    }

    fn launch_spy(&mut self, owner: i64, yard: Id, rival: Bot, bank: Cell, from: Cell) {
        self.fair.spies.sent += 1;
        let shade = -self.fair.spies.sent;
        let at = center((from.x, from.y));
        let spy = Phantom::spy(rival, at, bank, shade, &mut self.threat.dice);
        self.phantoms.push(spy);
        self.fair.spies.jobs.push(Job {
            owner,
            yard,
            rival,
            shade,
            bank,
            has_fish: false,
            stage: Stage::Sneaks,
            left: SPY_PATIENCE,
            calm: 0.0,
        });
    }

    // ------------------------------------------------------------------ ШАГ ВЫЛАЗКИ

    /// `false` — вылазка кончилась (`_step`).
    fn run_job(&mut self, job: &mut Job, shade: &mut Phantom) -> bool {
        job.left -= STEP;
        if job.stage == Stage::Fades {
            shade.melt(job.left / FADE);
            return job.left > 0.0;
        }
        let rival = self.neighbor_feud(job.owner).map(|(_, rival)| rival);
        if rival != Some(job.rival) {
            // Мир, выход или другой соперник: счёт этой ночи закрыт, рыбка — хозяину.
            self.drop_loot(job);
            fade(job, shade);
            return true;
        } else if !self.clock.is_night() {
            self.let_slip(job, shade);
            return true;
        }
        let at = shade.position;
        let touches = |hero: &&Hero| {
            let is_out = !hero.is_dead() && !hero.indoors;
            is_out && hero.position.distance_to(at) <= SPY_TOUCH
        };
        let hand = self.cats().find(touches).map(|hero| hero.position);
        if let Some(hand) = hand {
            self.seize_spy(job, shade, hand, Trap::Paws);
            return true;
        } else if self.is_patrolled(at) {
            self.seize_spy(job, shade, at, Trap::Toy);
            return true;
        }
        let bank = self.building_at(job.bank);
        let bank = bank.filter(|&i| self.pail(i).is_some());
        let is_locked = bank.is_some_and(|i| self.is_pail_locked(i));
        // Замок горел раньше или мигает — это не капкан: лазутчик просто уйдёт.
        if is_locked {
            let is_trap = job.stage == Stage::Works && job.calm >= SPY_CALM;
            job.calm = 0.0;
            if is_trap {
                let Cell { x, y } = job.bank;
                self.seize_spy(job, shade, center((x, y)), Trap::Light);
                return true;
            }
        } else {
            job.calm += STEP;
        }
        match (job.stage, bank) {
            (Stage::Sneaks | Stage::Works, None) => self.send_away(job, shade, words::SPY_FAILED),
            (Stage::Sneaks, _) if job.left <= 0.0 => self.send_away(job, shade, words::SPY_FAILED),
            (Stage::Sneaks, _) => {
                let Cell { x, y } = job.bank;
                if at.distance_to(center((x, y))) <= REACH {
                    (job.stage, job.left) = (Stage::Works, SPY_WORK);
                }
            }
            // Под синим маяком лапы не слушаются.
            (Stage::Works, _) if shade.stun > 0.0 => job.left += STEP,
            (Stage::Works, Some(bank)) if job.left <= 0.0 => self.steal(job, shade, bank),
            (Stage::Runs | Stage::Leaves, _) if job.left <= 0.0 => self.let_slip(job, shade),
            _ => {}
        }
        true
    }

    /// Заводной котик на ходу наехал на лазутчика, всё равно чей и кто его пустил (`_patrolled`).
    fn is_patrolled(&self, at: Vec2) -> bool {
        (0..self.buildings.len()).any(|i| {
            let cat = self.riding_cat(i);
            cat.is_some_and(|cat| cat.distance_to(at) <= SPY_TOUCH)
        })
    }

    /// Рыбка — в лапы (`_grab`).
    fn steal(&mut self, job: &mut Job, shade: &mut Phantom, bank: usize) {
        if self.is_pail_locked(bank) {
            return self.send_away(job, shade, words::SPY_LOCKED_OUT);
        }
        let has_spare = self.spare_fish(job.owner) > 0;
        let bank = self.pail_mut(bank).filter(|_| has_spare);
        if !bank.is_some_and(|bank| bank.take(1)) {
            return self.send_away(job, shade, words::SPY_FAILED);
        }
        job.has_fish = true;
        (job.stage, job.left) = (Stage::Runs, SPY_RUN);
        shade.slip_away(1);
        self.note_theft(job.owner, 1);
        self.hear_at(job.bank, Sound::Pickup, -8.0, 0.6);
        self.tell_yard(job.yard, words::SPY_STOLE.into());
    }

    /// Уходит ни с чем (`_leave`).
    fn send_away(&mut self, job: &mut Job, shade: &mut Phantom, why: &str) {
        (job.stage, job.left) = (Stage::Leaves, SPY_LEAVE);
        shade.slip_away(0);
        self.tell_yard(job.yard, words::spy_left(why, job.rival));
    }

    /// Лазутчик скрылся. Рыбка из его лап теперь соседова (`_slip`).
    fn let_slip(&mut self, job: &mut Job, shade: &mut Phantom) {
        if take(&mut job.has_fish) {
            let bank = self.rival_bank(job.rival);
            if let Some(bank) = bank.and_then(|bank| self.pail_mut(bank)) {
                bank.put(1);
            }
            self.score_spy(job.yard, 1);
            self.tell_yard(job.yard, words::spy_escaped(job.rival));
        }
        fade(job, shade);
    }

    // ------------------------------------------------------------------ ПОЙМАЛИ

    /// Лазутчика ударили, прогнали или забрызгали: из лап у него всё валится.
    pub(in crate::world) fn catch_spy(&mut self, shade: &mut Phantom, from: Vec2) {
        let number = shade.number();
        let job = self
            .fair
            .spies
            .jobs
            .iter()
            .position(|job| job.shade == number);
        if let Some(i) = job {
            let mut job = self.fair.spies.jobs[i];
            self.seize_spy(&mut job, shade, from, Trap::Paws);
            self.fair.spies.jobs[i] = job;
        }
    }

    /// Рыбка — назад, а сосед откупается тем, что у него сверх зарплат. Второй раз за ту же вылазку не откупается
    /// (`caught`).
    fn seize_spy(&mut self, job: &mut Job, shade: &mut Phantom, from: Vec2, trap: Trap) {
        if job.stage == Stage::Fades {
            return;
        }
        (job.stage, job.left) = (Stage::Fades, SPY_SCARED);
        shade.slip_away(0);
        shade.scare(SPY_SCARED, from);
        self.drop_loot(job);
        self.score_spy(job.yard, 0);
        let most = if trap == Trap::Light {
            SPY_TRAP_RANSOM
        } else {
            SPY_RANSOM
        };
        let paid = self.take_ransom(job.owner, job.rival, most);
        let words = match trap {
            Trap::Light => {
                self.hear_from(from, Sound::Power, -6.0, 0.7);
                words::spy_trapped(job.rival, paid)
            }
            Trap::Toy => {
                self.hear_from(from, Sound::Power, -8.0, 1.3);
                words::spy_run_over(job.rival, paid)
            }
            Trap::Paws => words::spy_caught(job.rival, paid),
        };
        self.tell_yard(job.yard, words);
        self.give_mark(job.yard, Mark::Catch);
        if trap == Trap::Light {
            self.give_mark(job.yard, Mark::Light);
        }
    }

    /// Рыбки соседа — котику в кошелёк (`_ransom`).
    pub(super) fn take_ransom(&mut self, owner: i64, rival: Bot, most: i32) -> i32 {
        let (Some(bank), Some(who)) = (self.rival_bank(rival), self.seat_of(owner)) else {
            return 0;
        };
        let spare = self.spare_fish(rival.owner());
        let paid = self
            .pail(bank)
            .map_or(0, |bank| most.min(bank.fish).min(spare));
        if !self.pail_mut(bank).is_some_and(|bank| bank.take(paid)) {
            return 0;
        }
        self.as_cat(who, |world| world.purse.earn(paid, Cause::Ransom));
        paid
    }

    /// Рыбка, которую он нёс, — хозяину.
    fn drop_loot(&mut self, job: &mut Job) {
        if take(&mut job.has_fish) {
            self.return_loot(job.owner, Some(job.bank));
        }
    }

    /// Рыбка — в ту же копилку, а нет в ней места — в любую другую или хозяину в кошелёк (`_give_back`).
    fn return_loot(&mut self, owner: i64, bank: Option<Cell>) {
        self.note_theft(owner, -1);
        let homes: Vec<usize> = self.own_pails(owner).map(|(i, _)| i).collect();
        let first = homes
            .iter()
            .copied()
            .find(|&i| Some(self.buildings[i].cell) == bank);
        for i in first.into_iter().chain(homes) {
            if self.pail_mut(i).is_some_and(|pail| pail.put(1) > 0) {
                return self.hear_at(self.buildings[i].cell, Sound::Coin, -8.0, 1.2);
            }
        }
        if let Some(who) = self.seat_of(owner) {
            self.as_cat(who, |world| world.purse.earn(1, Cause::Back));
        }
    }

    /// Счёт вылазок этой вражды: поймано и ушло с рыбкой.
    fn score_spy(&mut self, yard: Id, what: usize) {
        const MOST: i32 = 9999;
        let spies = self.fair.yard_mut(yard).night.spies.get_or_insert([0; 2]);
        spies[what] = (spies[what] + 1).min(MOST);
    }

    /// Выдать значок. Второй раз — молча (`FairMarks.give`).
    pub(super) fn give_mark(&mut self, yard: Id, mark: Mark) {
        if self.fair.yard_mut(yard).marks.add(mark) {
            self.tell_yard(yard, words::new_mark(mark));
        }
    }
}

/// Он тает и больше ничего не делает.
fn fade(job: &mut Job, shade: &mut Phantom) {
    (job.stage, job.left) = (Stage::Fades, FADE);
    shade.slip_away(shade.stolen());
}
