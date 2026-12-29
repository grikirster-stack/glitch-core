//! Памятник самому себе (`CatStatue`). Рыбки заперты на постаменте до переплавки.
use super::{index, work::words::fishes, Cause, GameWorld, Work};
use crate::state::State;
use crate::{catalog::balance::STATUE_COST, godot::Variant, sound::Sound, worldgen::Cell};
use alloc::{format, string::String};

const MAX_LEVEL: u8 = STATUE_COST.len() as u8;
const RUBS_MAX: i32 = 9999;
const COOL_SEC: f64 = 1.5;
const RUB_SEC: f64 = 3.0;
/// О чужих лапах хозяину говорят ещё реже.
const TELL_SEC: f64 = 20.0;
const LOOK_SEC: f64 = 1.0;
const CAST_HINTS: [&str; STATUE_COST.len()] = [
    "отлить себя из бронзы",
    "перелить в серебро",
    "перелить в золото",
    "сделать радужным",
];
const CAST_LINES: [&str; STATUE_COST.len()] = [
    "Памятник отлит из бронзы. Похож!",
    "Серебро! Памятник вырос вдвое",
    "Золото! Блестит на весь двор",
    "Радужный! Ночью он светится сам",
];
/// Каким памятник становится с каждой ступенью: об этом узнают друзья.
const METALS: [&str; STATUE_COST.len()] = [
    "бронзовый памятник",
    "серебряный памятник",
    "золотой памятник!",
    "радужный памятник!",
];
const RUB_LINES: [&str; 5] = [
    "Нос тёплый. К удаче!",
    "Памятник подмигнул. Или показалось?",
    "Нос блестит ещё ярче",
    "Говорят, теперь клюнет крупная рыбка",
    "Памятнику не щекотно. А тебе?",
];

#[derive(Clone, Debug, PartialEq, State)]
pub struct Statue {
    /// 0 — пустой постамент, 1…4 — бронза, серебро, золото, радуга.
    pub level: u8,
    pub look: u16,
    pub owner_uid: i64,
    pub owner_nick: String,
    /// Только то, что вложили за рыбки и ещё не получили обратно.
    pub paid: i32,
    pub rubs: i32,
    /// Сколько ещё летят искры от носа.
    pub flash: f64,
    cool: f64,
    rub_wait: f64,
    tell_wait: f64,
    look_wait: f64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum StatueReply {
    Cast(u8),
    Rubbed(u8),
    Empty,
    Cooling,
    Short { need: i32, have: i64 },
}

impl Statue {
    pub(super) fn read(record: &Variant) -> Self {
        Self {
            level: record.int("level", 0).clamp(0, MAX_LEVEL.into()) as u8,
            look: record.int("look", 0) as u16,
            owner_nick: record.text("owner_nick", "").chars().take(24).collect(),
            owner_uid: record.int("owner_uid", -1),
            paid: record
                .int("statue_paid", 0)
                .clamp(0, STATUE_COST.iter().copied().map(i64::from).sum())
                as i32,
            rubs: record.int("rubs", 0).clamp(0, RUBS_MAX.into()) as i32,
            flash: 0.,
            cool: 0.,
            rub_wait: 0.,
            tell_wait: 0.,
            look_wait: 0.,
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("level", self.level);
        file.set("look", self.look);
        file.set("owner_nick", self.owner_nick.as_str());
        file.set_or_drop("owner_uid", (self.owner_uid >= 0).then_some(self.owner_uid));
        file.set_or_drop("statue_paid", (self.paid > 0).then_some(self.paid));
        file.set_or_drop("rubs", (self.rubs > 0).then_some(self.rubs));
    }

    /// Памятник котика с этим номером.
    pub fn is_of(&self, uid: i64) -> bool {
        self.owner_uid == uid
    }

    pub fn name(&self) -> &str {
        if self.owner_nick.is_empty() {
            "другого игрока"
        } else {
            &self.owner_nick
        }
    }

    /// `look` — как сейчас выглядит его хозяин. `None` — его нет в игре.
    pub(super) fn tick(&mut self, dt: f64, look: Option<u16>) {
        self.cool = (self.cool - dt).max(0.);
        self.rub_wait = (self.rub_wait - dt).max(0.);
        self.tell_wait = (self.tell_wait - dt).max(0.);
        self.flash = (self.flash - dt).max(0.);
        self.look_wait -= dt;
        if self.look_wait <= 0. {
            self.look_wait = LOOK_SEC;
            if self.level > 0 {
                self.look = look.unwrap_or(self.look);
            }
        }
    }
}

impl GameWorld {
    pub fn statue(&self, i: usize) -> Option<&Statue> {
        match &self.buildings.get(i)?.work {
            Work::Statue(s) => Some(s),
            _ => None,
        }
    }

    /// Отдельный ход памятников без хода мира, как _process в сверке с Godot.
    pub fn tick_statues(&mut self, dt: f64) {
        for i in 0..self.buildings.len() {
            if let Work::Statue(_) = self.buildings[i].work {
                self.tick_statue(i, dt);
            }
        }
    }

    /// Ход одного памятника: на нём — нынешний вид хозяина.
    pub(super) fn tick_statue(&mut self, i: usize, dt: f64) {
        let owner = self.statue(i).map(|statue| statue.owner_uid);
        let who = owner.and_then(|uid| self.seat_of(uid));
        let look = who.and_then(|who| self.as_cat(who, |world| world.statue_look));
        if let Work::Statue(statue) = &mut self.buildings[i].work {
            statue.tick(dt, look);
        }
    }

    pub fn statue_hint(&self, i: usize) -> String {
        let Some(s) = self.statue(i) else {
            return String::new();
        };
        if !s.is_of(self.uid) {
            if s.level > 0 {
                return format!("Котик {} · [E] — потереть нос", s.name());
            }
            return if s.owner_uid < 0 {
                "Пустой постамент".into()
            } else {
                format!("Пустой постамент · {} ещё копит", s.name())
            };
        }
        let step = usize::from(s.level);
        if let Some(price) = STATUE_COST.get(step) {
            format!("[E] — {}: {}", CAST_HINTS[step], fishes(*price))
        } else {
            format!("[E] — потереть себе нос · гости тёрли: {}", s.rubs)
        }
    }

    pub fn statue_words(&self, i: usize, reply: StatueReply) -> String {
        match reply {
            StatueReply::Cast(n) => CAST_LINES
                .get(usize::from(n).wrapping_sub(1))
                .copied()
                .unwrap_or("")
                .into(),
            StatueReply::Rubbed(n) => RUB_LINES[usize::from(n) % RUB_LINES.len()].into(),
            StatueReply::Empty => {
                let owner = self.statue(i).map_or("другого игрока", Statue::name);
                format!("Пустой постамент: {owner} ещё копит рыбки на памятник")
            }
            StatueReply::Cooling => "Металл ещё остывает — подожди чуть-чуть".into(),
            StatueReply::Short { need, have } => format!(
                "Нужно {}, а у тебя {have}. Рыбки дают котики за задания, рыбалка и рассветы",
                fishes(need)
            ),
        }
    }

    pub(super) fn use_statue(&mut self, i: usize) -> StatueReply {
        let uid = self.uid;
        let Work::Statue(s) = &mut self.buildings[i].work else {
            unreachable!()
        };
        if !s.is_of(uid) || s.level == MAX_LEVEL {
            if s.level == 0 {
                return StatueReply::Empty;
            }
            let counts = !s.is_of(uid) && s.rub_wait <= 0.;
            if counts {
                s.rubs = (s.rubs + 1).min(RUBS_MAX);
                s.rub_wait = RUB_SEC;
            }
            s.flash = 0.4;
            self.hear(Sound::Coin, -12., 1.5);
            if counts {
                self.tell_of_rub(i);
            }
            return StatueReply::Rubbed(self.rng.pick(RUB_LINES.len()) as u8);
        }

        // Player._statue сначала проверяет кошелёк, потом металл. При отказе
        // оставляем кошелёк как был, чтобы не зачислять возврат как заработок.
        let need = STATUE_COST[usize::from(s.level)];
        if let Some(have) = self.purse.fish {
            if have < i64::from(need) {
                return StatueReply::Short { need, have };
            }
        }
        if s.cool > 0. {
            return StatueReply::Cooling;
        }
        if self.purse.fish.is_some() {
            self.purse.spend(need, Cause::Statue);
            s.paid += need;
        }
        s.level += 1;
        s.look = self.statue_look.unwrap_or(s.look);
        s.cool = COOL_SEC;
        s.flash = 0.4;
        let level = s.level;
        let news = format!(
            "У котика {} теперь {}",
            s.name(),
            METALS[usize::from(level) - 1]
        );
        self.hear(Sound::Coin, -5., 0.7);
        self.tell_friends(&news);
        StatueReply::Cast(level)
    }

    /// Друг потёр нос памятнику: хозяину приятно это знать.
    fn tell_of_rub(&mut self, i: usize) {
        let who = self.shown_nick();
        let statue = self.statue(i).filter(|statue| statue.tell_wait <= 0.);
        let Some(boss) = statue.and_then(|statue| self.seat_of(statue.owner_uid)) else {
            return;
        };
        if let Work::Statue(statue) = &mut self.buildings[i].work {
            statue.tell_wait = TELL_SEC;
            let rubs = statue.rubs;
            let words = format!("{who} трёт нос твоему памятнику — на удачу. Уже {rubs}!");
            self.as_cat(boss, |world| world.said.push(words));
        }
    }

    /// Чужой памятник не забрать. За ничей при снятии платят тому, кто его снял.
    pub(super) fn melt_statue(&mut self, i: usize) {
        let cell = self.buildings[i].cell;
        let Work::Statue(s) = &mut self.buildings[i].work else {
            return;
        };
        let paid = core::mem::take(&mut s.paid);
        if paid > 0 && self.cash_out(&format!("statue_{}", index(cell)), paid) {
            self.said.push(format!(
                "Памятник переплавлен: {} — снова в кошельке",
                fishes(paid)
            ));
        }
    }

    /// Из старой записи мира вычитаем уже возвращённые в профиль рыбки.
    pub(super) fn drain_statue(&mut self, cell: Cell, count: i32) {
        let Some(i) = self.building_at(cell) else {
            return;
        };
        if let Work::Statue(s) = &mut self.buildings[i].work {
            s.paid = (s.paid - count).max(0);
        }
    }
}
