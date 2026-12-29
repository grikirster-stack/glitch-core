//! Фонтан желаний Мурграда: раз в день котик пьёт из чаши, а за цветок крылатая кошка исполняет
//! желание (`_fountain_interact` из scripts/entities/player.gd, `wish_gift` из
//! scripts/entities/village_fountain.gd). Рисунок — [`Fountain`](crate::street::Fountain).
//!
//! В игре на Godot желанию радуется житель ближе 220 точек от чаши, но до ближайшего всегда дальше,
//! и слов этих никто не слышал. Здесь радуется первый, к кому котик после желания подошёл.

use super::{folk::Villager, quests::local, Cause, GameWorld, Omen, Reply};
use crate::{
    catalog::{
        balance::{FOUNTAIN_DRINK_FATIGUE, FOUNTAIN_DRINK_HEAL},
        Item,
    },
    godot::Variant,
    hash,
    inventory::Stack,
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::Cell,
};
use alloc::borrow::ToOwned;

/// Больше цветов в чаше не плавает.
const MOST_FLOWERS: u8 = 6;
/// Докуда достаёт E, пиксели до середины чаши, и на сколько она выше земли.
const REACH: f64 = 34.0;
const POOL: f64 = 8.0;
/// Ближе этого житель видит котика и радуется его желанию.
const CHEER: f64 = 120.0;
/// С этого числа рыбок над кошкой встаёт большая радуга.
const RAINBOW: i32 = 5;
/// Подарки крылатой кошки и как часто она их выбирает.
const PRESENTS: [(Present, i32); 8] = [
    (Present::Thing(Item::CHERRY, 3), 24),
    (Present::Thing(Item::APPLE, 3), 14),
    (Present::Thing(Item::FIREWORK, 2), 14),
    (Present::Thing(Item::LAMP, 1), 10),
    (Present::Thing(Item::COAL, 4), 10),
    (Present::Thing(Item::SEED_SAKURA, 2), 10),
    (Present::Fish(2), 12),
    (Present::Fish(RAINBOW), 6),
];
/// Что говорит житель котику, который загадал желание.
const CHEERS: [&str; 3] = [
    "Мур! Желание обязательно сбудется!",
    "Ой, радуга! Крылатая кошка тебя любит!",
    "Желание загадано? Только никому не говори!",
];

/// Чем фонтан ответил котику. По этому клиент подбирает слова, а у чаши видно струю, брызги и радугу.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum FountainReply {
    /// Котик попил: он бодрее и здоровее.
    Drank,
    /// Сегодня он уже пил, поэтому только намочил лапку.
    Splashed,
    /// Сегодня он уже загадывал. Цветок остался в лапе.
    Waits,
    /// Цветок уплыл, а кошка подарила вот это.
    Granted(Present),
}

/// Подарок крылатой кошки.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Present {
    Fish(i32),
    Thing(Item, u32),
}

impl Present {
    /// Подарок зависит от мира, дня и котика: загадать то же самое заново ничего не даст.
    pub fn of(seed: i64, day: i64, who: i64, biome: Biome) -> Self {
        let parts = [seed, day, who].map(hash::int);
        let parts = parts.into_iter().chain([hash::text("wish")]);
        let mut rng = Rng::new(hash::list(parts).into());
        let total: i32 = PRESENTS.iter().map(|(_, often)| often).sum();
        let mut roll = rng.int(0, total - 1);
        let chosen = PRESENTS.into_iter().find(|(_, often)| {
            roll -= often;
            roll < 0
        });
        match chosen.unwrap_or(PRESENTS[0]).0 {
            // Плоды — здешние: в снегу шишки, в грибном лесу грибы.
            Self::Thing(item, count) => Self::Thing(local(item, biome), count),
            fish @ Self::Fish(_) => fish,
        }
    }

    /// Рыбок столько, что над кошкой встаёт большая радуга.
    pub fn is_big(self) -> bool {
        matches!(self, Self::Fish(count) if count >= RAINBOW)
    }
}

/// В какие дни котик пил из фонтана и загадывал желание. −1 — ещё ни разу.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub(super) struct Days {
    pub drank: i64,
    pub wished: i64,
    /// Желание загадано, а жители о нём ещё не знают. В файл это не пишется.
    pub is_news: bool,
}

impl Default for Days {
    fn default() -> Self {
        Self {
            drank: -1,
            wished: -1,
            is_news: false,
        }
    }
}

impl Days {
    /// Дни из записи котика. В старой записи их ещё нет.
    pub fn read(saved: &Variant) -> Self {
        Self {
            drank: saved.int("fountain_drink", -1),
            wished: saved.int("fountain_wish", -1),
            is_news: false,
        }
    }

    pub fn save(self, file: &mut Variant) {
        file.set("fountain_drink", self.drank);
        file.set("fountain_wish", self.wished);
    }
}

/// Сколько цветов плавает в чаше, по записи мира.
pub(super) fn read_flowers(file: &Variant) -> u8 {
    let count = file.int("fountain_flowers", 0);
    count.clamp(0, MOST_FLOWERS.into()) as u8
}

impl GameWorld {
    /// Середина чаши. `None` — Мурграда здесь нет.
    pub fn fountain(&self) -> Option<Vec2> {
        let Cell { x, y } = self.land.village.as_ref()?.fountain();
        let ground = Vec2::new((x * 16).into(), (y * 16).into());
        Some(ground.offset(0.0, -POOL))
    }

    /// Она же, если котик достаёт до воды.
    pub(super) fn fountain_at_hand(&self) -> Option<Vec2> {
        let pool = self.fountain()?;
        (pool.distance_to(self.hero.position) <= REACH).then_some(pool)
    }

    /// Клавиша E у фонтана: с цветком в лапе — загадать желание, без него — попить.
    pub(super) fn touch_fountain(&mut self) -> Reply {
        let wish = if self.bag.selected_stack().item == Item::FLOWER {
            self.make_wish()
        } else {
            self.sip()
        };
        self.omens.push(Omen::Fountain(wish));
        Reply::Fountain(wish)
    }

    fn sip(&mut self) -> FountainReply {
        let day = self.clock.day;
        if core::mem::replace(&mut self.fountain_days.drank, day) == day {
            self.hear(Sound::Pickup, -10.0, 1.6);
            return FountainReply::Splashed;
        }
        let hero = &mut self.hero;
        hero.fatigue = (hero.fatigue - FOUNTAIN_DRINK_FATIGUE).max(0.0);
        hero.hp = (hero.hp + FOUNTAIN_DRINK_HEAL).min(self.traits.max_hp);
        self.hear(Sound::Pickup, -8.0, 0.8);
        FountainReply::Drank
    }

    fn make_wish(&mut self) -> FountainReply {
        let day = self.clock.day;
        if core::mem::replace(&mut self.fountain_days.wished, day) == day {
            return FountainReply::Waits;
        }
        self.bag.slots[self.bag.selected].take(1);
        self.fountain_flowers = (self.fountain_flowers + 1).min(MOST_FLOWERS);
        // Без ника котика узнают по номеру, у хозяина мира он первый.
        let who = match self.sower.nick.as_str() {
            "" => self.uid.max(1),
            nick => hash::text(nick).into(),
        };
        let present = Present::of(self.land.seed, day, who, self.land.biome);
        self.hear(Sound::CatMeow, -4.0, 1.25);
        match present {
            Present::Fish(count) => self.purse.earn(count, Cause::Fountain),
            Present::Thing(item, count) => {
                self.hand_over(Stack::new(item, count));
            }
        }
        self.fountain_days.is_news = true;
        FountainReply::Granted(present)
    }

    /// Желанию радуется первый житель, к которому котик подошёл.
    pub(super) fn cheer_wish(&mut self, villager: &mut Villager) {
        let is_near = villager.body.at.distance_to(self.hero.position) < CHEER;
        if self.fountain_days.is_news && is_near && villager.is_silent() {
            self.fountain_days.is_news = false;
            villager.say(CHEERS[self.rng.pick(CHEERS.len())].to_owned());
        }
    }
}
