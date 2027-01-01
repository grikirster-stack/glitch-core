//! Подарки рассвета (scripts/core/perks.gd, docs/adr/0021-dawn-gift.md) и навыки за рыбки
//! (scripts/core/skills.gd). Котик пережил ночь — и берёт один подарок из трёх, на девять рассветов.
//! Навыки учат насовсем, они у игрока одни на все миры, поэтому лежат в его профиле, а не здесь.

use super::{clock::STEP, GameWorld};
use crate::{
    godot::Variant,
    hero::{Traits, MAX_AIR},
    rng::Rng,
    skills::{Perk, Perks, Skill, Skills},
    state::State,
};
use alloc::vec::Vec;

/// Больше стольких подарков котик не носит: новый встаёт на место самого давнего.
const HOLD: usize = 3;
/// На столько рассветов приходит подарок.
pub const LIFE: i64 = 9;
/// Между подарками не меньше стольких секунд игры в этом мире.
const GAP: f64 = 600.0;
const CARDS: usize = 3;
/// До этого часа тот, кому рассвет принёс подарок, его ещё выбирает: окно закрыло ему весь мир.
const PICKS: f64 = 0.15;

/// Подарки котика в этом мире.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Gifts {
    pub worn: Perks,
    /// Подарок ждёт, пока котик выберет карточку.
    pub waits: bool,
    /// На каком рассвете котика подарок уйдёт. Ноль — срок неизвестен.
    until: [i64; Perk::ALL.len()],
    /// Рассветы, которые котик встретил на лапах: по ним идут сроки.
    dawns: i64,
    /// Секунды игры в этом мире и когда на этих часах взят прошлый подарок.
    clock: f64,
    taken: f64,
}

impl Default for Gifts {
    fn default() -> Self {
        Self {
            worn: Perks::default(),
            waits: false,
            until: [0; Perk::ALL.len()],
            dawns: 0,
            clock: 0.0,
            // До первого подарка ждать не нужно.
            taken: -GAP,
        }
    }
}

/// Что на рассвете стало с подарками. Слова — дело клиента.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum GiftNews {
    /// Пришёл новый.
    Came,
    /// Вчерашний так и ждёт.
    Waits,
    /// Этот с котиком до следующего рассвета.
    Last(Perk),
    /// Срок вышел.
    Gone(Perk),
}

/// Почему навык сейчас не выучить.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Unready {
    /// Мастерская рыбок и навыков не трогает.
    Workshop,
    /// Выучен до конца.
    Known,
    /// Сначала свои черви должны сделать столько рейсов.
    Trips {
        need: u32,
        done: i64,
    },
    Poor {
        need: u32,
        have: i64,
    },
}

/// Такой карточки нет: подарок ещё не пришёл или выпали другие.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct NoCard;

impl Gifts {
    /// Раздел `player` из файла мира.
    pub fn read(hero: &Variant) -> Self {
        const MASK: i64 = 0x7fff;
        let worn = Perks(hero.int("perks", 0) & MASK);
        let terms = hero.get("perk_until").and_then(Variant::as_array);
        let mut until = [0; Perk::ALL.len()];
        for (term, perk) in until.iter_mut().zip(Perk::ALL) {
            let saved = terms.and_then(|terms| terms.get(perk as usize)?.as_int());
            *term = saved.filter(|_| worn.has(perk)).unwrap_or(0).max(0);
        }
        Self {
            worn,
            waits: hero.flag("gift", false),
            until,
            dawns: hero.int("gift_dawns", 0).max(0),
            clock: hero.float("gift_clock", 0.0).max(0.0),
            taken: hero.float("gift_at", -GAP),
        }
    }

    pub fn save(&self, hero: &mut Variant) {
        hero.set("perks", self.worn.0);
        hero.set("gift", self.waits);
        hero.set("perk_until", Variant::from_iter(self.until));
        hero.set("gift_dawns", self.dawns);
        hero.set("gift_clock", self.clock);
        hero.set("gift_at", self.taken);
    }

    /// Прошёл шаг игры.
    pub(super) fn step(&mut self) {
        self.clock += STEP;
    }

    /// Сколько рассветов подарок ещё пробудет с котиком. `None` — срок назначит рассвет.
    pub fn left(&self, perk: Perk) -> Option<i64> {
        let until = self.until[perk as usize];
        (self.worn.has(perk) && until > 0).then(|| (until - self.dawns).max(1))
    }

    /// Какой подарок уступит место новому. `None` — места хватает.
    pub fn leaves(&self) -> Option<Perk> {
        let worn = || self.worn.worn();
        let full = worn().count() >= HOLD;
        let oldest = worn().min_by_key(|&perk| self.until[perk as usize]);
        oldest.filter(|_| full)
    }

    /// Сколько секунд игры рассвет ещё не принесёт нового подарка.
    pub fn wait(&self) -> f64 {
        (GAP - (self.clock - self.taken)).clamp(0.0, GAP)
    }
}

/// На каком по счёту рассвете придёт следующий подарок (`Perks.dawns_until`): ждать `wait` секунд,
/// до ближайшего рассвета `dawn`, в сутках `day`.
fn dawns_until(wait: f64, dawn: f64, day: f64) -> i64 {
    if wait <= dawn {
        return 1;
    }
    let nights = (wait - dawn) / day;
    let whole = nights as i64;
    1 + whole + i64::from(whole as f64 != nights)
}

impl GameWorld {
    /// Дарит ли этот мир подарки рассвета: в мастерской всё есть и так, у главы свои правила, а автор мира может их
    /// выключить.
    pub fn has_gifts(&self) -> bool {
        !self.is_workshop() && !self.is_story() && self.rules.gifts
    }

    /// Выбирает ли этот котик подарок рассвета. Отложил на потом — сколько-то ждём, а дальше он уже гуляет.
    pub(super) fn is_picking_gift(&self, who: usize) -> bool {
        let gifts = if who == self.seated() {
            &self.gifts
        } else {
            &self.mates[who].gifts
        };
        gifts.waits && self.clock.time < PICKS
    }

    /// Карточки подарка, по порядку. Их задают сид края и то, что уже на котике: перезагрузка
    /// других не даст (`Perks.offer`).
    pub fn gift_cards(&self) -> Vec<Perk> {
        const SALT: i64 = 0x4749_4654;
        let worn = self.gifts.worn;
        let mix = self.land.seed.wrapping_mul(73_856_093)
            ^ self.uid.wrapping_mul(19_349_663)
            ^ (worn.0 + 1).wrapping_mul(83_492_791)
            ^ SALT;
        let mut free = Perk::ALL.to_vec();
        free.retain(|&perk| !worn.has(perk));
        Rng::new(mix & i64::MAX).shuffle(&mut free);
        free.truncate(CARDS);
        free.sort_by_key(|&perk| perk as usize);
        free
    }

    /// На каком по счёту рассвете придёт следующий подарок, если этот уже взят.
    pub fn next_gift(&self) -> i64 {
        let clock = &self.clock;
        dawns_until(self.gifts.wait(), clock.until_dawn(), clock.cycle())
    }

    /// Живой котик встретил рассвет: подарки, чей срок вышел, уходят, а если с прошлого прошло
    /// десять минут, приходит новый.
    pub(super) fn dawn_gift(&mut self) {
        if !self.has_gifts() {
            return;
        }
        let gifts = &mut self.gifts;
        gifts.dawns += 1;
        let mut worn = gifts.worn;
        // Подаркам из старых миров срок назначает первый рассвет: уйдут они по одному.
        let mut ageless = 0;
        for perk in gifts.worn.worn() {
            let until = &mut gifts.until[perk as usize];
            if *until <= 0 {
                *until = gifts.dawns + (LIFE - 2 * ageless).max(2);
                ageless += 1;
            } else if gifts.dawns >= *until {
                *until = 0;
                worn.set(perk, false);
                self.gift_news.push(GiftNews::Gone(perk));
            }
        }
        for perk in worn.worn() {
            if gifts.until[perk as usize] - gifts.dawns == 1 {
                self.gift_news.push(GiftNews::Last(perk));
            }
        }
        if gifts.waits {
            self.gift_news.push(GiftNews::Waits);
        } else if gifts.clock - gifts.taken >= GAP {
            gifts.waits = true;
            self.gift_news.push(GiftNews::Came);
        }
        if worn != gifts.worn {
            self.wear(worn);
        }
    }

    /// Взять подарок с карточки. Ответ — какой уступил ему место.
    pub fn take_gift(&mut self, perk: Perk) -> Result<Option<Perk>, NoCard> {
        if !self.gifts.waits || !self.gift_cards().contains(&perk) {
            return Err(NoCard);
        }
        let gone = self.gifts.leaves();
        let gifts = &mut self.gifts;
        let mut worn = gifts.worn;
        if let Some(gone) = gone {
            worn.set(gone, false);
            gifts.until[gone as usize] = 0;
        }
        worn.set(perk, true);
        gifts.until[perk as usize] = gifts.dawns + LIFE;
        gifts.waits = false;
        gifts.taken = gifts.clock;
        self.wear(worn);
        Ok(gone)
    }

    /// Подарки сменились. Полный запас воздуха полным и остаётся.
    fn wear(&mut self, worn: Perks) {
        let full = self.hero.air >= MAX_AIR * self.traits.air - 0.01;
        self.gifts.worn = worn;
        self.tune();
        let air = MAX_AIR * self.traits.air;
        self.hero.air = if full { air } else { self.hero.air.min(air) };
    }

    /// Навыки, подарки и причуда звезды меняют котика.
    pub(super) fn tune(&mut self) {
        self.traits = Traits {
            auto_step: self.traits.auto_step,
            exhausted: self.traits.exhausted,
            ..self.quirky(Traits::of(self.skills, self.gifts.worn))
        };
    }

    /// Котик попал в этот мир: его меняет причуда места, а рюкзак в новом мире открыт весь — семь поющих кубиков не
    /// должны спорить с тем, что котик привёз.
    pub(super) fn settle_in(&mut self) {
        self.tune();
        self.bag.set_open(self.open_slots());
    }

    fn open_slots(&self) -> usize {
        if self.builds_freely() {
            crate::inventory::Inventory::SIZE
        } else {
            self.skills.bag_slots()
        }
    }

    /// Можно ли выучить следующий уровень навыка (`Skills.buy`). Ответ — сколько рыбок он стоит.
    pub fn can_learn(&self, skill: Skill) -> Result<u32, Unready> {
        if self.is_workshop() {
            return Err(Unready::Workshop);
        }
        let have = self.purse.skill_fish().ok_or(Unready::Workshop)?;
        let price = self.skills.price(skill).ok_or(Unready::Known)?;
        let need = skill.trips(self.skills.level(skill));
        let done = self.worm_trips();
        if done < i64::from(need) {
            return Err(Unready::Trips { need, done });
        }
        if have < i64::from(price) {
            return Err(Unready::Poor { need: price, have });
        }
        Ok(price)
    }

    /// Выучить его (`Player.apply_skills`). Полное здоровье полным и остаётся.
    pub fn learn(&mut self, skill: Skill) -> Result<(), Unready> {
        let price = self.can_learn(skill)?;
        self.purse.pay_skill(price);
        let mut skills = self.skills;
        skills.set(skill, skills.level(skill) + 1);
        self.know(skills);
        Ok(())
    }

    fn know(&mut self, skills: Skills) {
        let full = self.hero.hp >= self.traits.max_hp - 0.01;
        self.skills = skills;
        self.settle_in();
        let most = self.traits.max_hp;
        self.hero.hp = if full { most } else { self.hero.hp.min(most) };
    }
}
