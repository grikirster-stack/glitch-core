//! Что случилось в мире с прошлого шага: гибель, находка, налёт, этап главы, рассвет.

use super::{
    super::{Bot, GameWorld, Port, RaidStage},
    clock,
    path::Mark,
    words::hurt,
    Busy, Chore, Record, Sum, CRAMMED,
};
use crate::{
    catalog::{ItemSet, Machine as Kind},
    fair::Phase,
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use core::mem::replace;

/// Каким мир был на прошлом шаге.
#[derive(Clone, Debug)]
pub(super) struct Past {
    day: i64,
    hp: f64,
    deaths: i64,
    seen: ItemSet,
    /// Налёты в каждом краю свои.
    raid: (Port, RaidStage, i64),
    /// Этап главы и идёт ли она ещё.
    stage: Option<(usize, bool)>,
    /// Что помял налёт: в каком краю, где и какую постройку.
    dent: Option<(Port, Cell, Kind)>,
}

impl Past {
    pub fn of(world: &GameWorld) -> Self {
        let mission = world.mission.as_ref();
        let mission = mission.filter(|mission| !mission.is_running());
        Self {
            day: world.clock.day,
            hp: world.hero.hp,
            deaths: world.deaths,
            seen: world.bag.seen,
            raid: world.raid_mark(),
            stage: mission.map(|mission| (mission.stage, false)),
            dent: None,
        }
    }
}

/// Рыбки за один день.
#[derive(Clone, Debug)]
pub(super) struct Day {
    pub number: i64,
    pub came: Sum,
    pub gone: Sum,
    pub purse: i64,
    /// Что за день заработало хозяйство и сколько в копилках. `None` — хозяйства нет.
    pub farm: Option<String>,
}

impl Day {
    /// «**день 5 кончился**, рыбки: пришло 5 (рассвет 3, птицы 2) · ушло 3 (прокат 3) · в кошельке 18».
    fn words(&self) -> String {
        let Self { number, purse, .. } = self;
        let mut parts = Vec::new();
        if !self.came.is_empty() {
            parts.push(format!("пришло {}", self.came.paid()));
        }
        if !self.gone.is_empty() {
            parts.push(format!("ушло {}", self.gone.paid()));
        }
        if parts.is_empty() {
            parts.push("не приходили и не тратились".into());
        }
        parts.push(format!("в кошельке {purse}"));
        if let Some(farm) = &self.farm {
            parts.push(format!("хозяйство: {farm}"));
        }
        format!("**день {number} кончился**, рыбки: {}", parts.join(" · "))
    }
}

impl GameWorld {
    /// Где, который и как далеко зашёл налёт.
    fn raid_mark(&self) -> (Port, RaidStage, i64) {
        (self.harbour(), self.raid.stage, self.raid.number)
    }

    /// Ярмарка на рассвете: сколько очков у двора и который он. `None` — ему туда ещё рано.
    fn fair_line(&self) -> Option<String> {
        if !self.has_fair() {
            return None;
        }
        let Some(yard) = self.my_yard() else {
            let farm = self.household(self.uid);
            return farm.map(|_| "ярмарка: двор в неё ещё не вошёл".into());
        };
        let Some(last) = yard.last() else {
            return Some("ярмарка: полных смен ещё не было".into());
        };
        let (rating, all) = (yard.rating(), self.fair.yards().count());
        let above = self.fair.yards().filter(|other| other.rating() > rating);
        let place = above.count() + 1;
        let (score, flags, feud) = (last.score, yard.flags, &yard.feud);
        let mut words = format!(
            "ярмарка: очков за последнюю смену {score}, место {place} из {all}, флажков {flags}"
        );
        if feud.phase == Phase::Play {
            // Двор живого соперника зовётся его ником, а ников в записи нет.
            let rival = Bot::of(feud.rival).map(|bot| format!("с «{}»", bot.name()));
            let rival = rival.unwrap_or_else(|| "с другим игроком".into());
            words += &format!("; вражда {rival}: {}:{}", feud.wins, feud.losses);
        }
        Some(words)
    }
}

impl Record {
    pub(super) fn watch_world(&mut self, world: &GameWorld) {
        if world.clock.day != self.past.day {
            self.close_day(world);
        }
        self.watch_flight(world);
        self.watch_cat(world);
        self.watch_raid(world);
        self.watch_chapter(world);
    }

    /// Рыбки за этот день. В мастерской и в главе их не считают.
    pub(super) fn day(&self, world: &GameWorld, number: i64) -> Option<Day> {
        let purse = world.purse.fish.filter(|_| !world.is_story())?;
        let [came, gone] = self.today.clone();
        Some(Day {
            number,
            came,
            gone,
            purse,
            farm: world.farm_words(number),
        })
    }

    fn close_day(&mut self, world: &GameWorld) {
        self.steps.clear();
        let day = self.day(world, self.past.day);
        self.past.day = world.clock.day;
        self.today = Default::default();
        let Some(day) = day else {
            return;
        };
        self.say(&day.words());
        self.days.push(day);
        if let Some(words) = world.fair_line() {
            self.say(&words);
        }
    }

    fn watch_cat(&mut self, world: &GameWorld) {
        if world.hero.hp < self.past.hp {
            self.be(Busy::Fought);
        }
        self.past.hp = world.hero.hp;
        if world.deaths > self.past.deaths {
            let (why, aim) = (hurt(world.hero.hurt), self.aim());
            self.say(&format!("**гибель**{aim} — {why}"));
            let words = format!("{}{aim} — {why}", clock(self.now));
            self.deaths.push((world.hero.hurt, words));
            self.mark(world, Mark::Died);
        }
        self.past.deaths = world.deaths;
        let (seen, known) = (world.bag.seen, self.past.seen);
        if seen != known && !world.is_workshop() {
            for item in seen.iter().filter(|&item| !known.contains(item)) {
                let name = world.catalog.item_name(item);
                self.say(&format!("впервые в лапах: {name}"));
                self.finds.push((self.now, name.into()));
            }
        }
        self.past.seen = seen;
        if world.is_crammed() && self.now >= self.full_till {
            self.full_till = self.now + CRAMMED;
            self.minute.deeds.add(Chore::Full, "рюкзак", 1);
            self.total.add(Chore::Full, "рюкзак", 1);
            self.say("рюкзак полон");
        }
    }

    fn watch_raid(&mut self, world: &GameWorld) {
        let mark = world.raid_mark();
        let old = replace(&mut self.past.raid, mark);
        let (port, stage, number) = mark;
        // Прилетели — и видно налёт, который здесь отбили раньше: это не новость.
        if old == mark || old.0 != port {
            return;
        }
        let words = match stage {
            _ if world.is_story() || world.is_workshop() => return,
            RaidStage::Quiet => return,
            RaidStage::Warned => ": предупреждение".into(),
            RaidStage::On => ": идёт".into(),
            RaidStage::Over => {
                let broke = world.raid.broke;
                self.past.dent = broke.map(|(cell, kind)| (port, cell, kind));
                match broke.and_then(|(_, kind)| world.name_of(kind)) {
                    Some(name) => format!(" — помято: {name}"),
                    None => world.raid_outcome().replacen("Налёт", "", 1),
                }
            }
        };
        self.say(&format!("налёт {number}{words}"));
    }

    /// Дошли ли у него лапы до того, что помял налёт.
    pub(super) fn watch_dent(&mut self, world: &GameWorld) {
        let Some((port, cell, kind)) = self.past.dent else {
            return;
        };
        if port != world.harbour() {
            return;
        }
        let ruin = world.building_at(cell).map(|i| &world.buildings[i]);
        let what = match ruin.filter(|ruin| ruin.kind == kind) {
            Some(ruin) if ruin.broken => return,
            Some(_) => "починено после налёта",
            None => "помятое налётом убрано",
        };
        self.past.dent = None;
        let name = world.name_of(kind).unwrap_or_else(|| "постройка".into());
        self.say(&format!("— {what}: {name}"));
    }

    fn watch_chapter(&mut self, world: &GameWorld) {
        let Some(mission) = &world.mission else {
            return;
        };
        let stage = Some((mission.stage, mission.is_running()));
        if stage == self.past.stage {
            return;
        }
        self.past.stage = stage;
        let words = match (mission.took, mission.episode()) {
            (Some(took), _) if world.is_letter() => {
                let title = mission.chapter.book().title;
                format!("**письмо прожито:** {title}, за {took:.0} с")
            }
            (Some(took), _) => {
                let stars = world.star_marks().into_iter().filter(|&mark| mark);
                let (stars, deaths) = (stars.count(), world.deaths);
                format!("**глава пройдена** за {took:.0} с, звёзд {stars} из 3, гибелей {deaths}")
            }
            (None, Some(episode)) => {
                let stage = mission.stage + 1;
                let (title, began) = (episode.title, world.clock.seconds - mission.began);
                let head = match mission.chapter.letter() {
                    Some(_) => mission.chapter.head(),
                    None => format!("глава {}", mission.chapter.number()),
                };
                format!("{head}, эпизод {stage}. {title} ({began:.0} с от начала)")
            }
            (None, None) => return,
        };
        self.say(&words);
    }
}
