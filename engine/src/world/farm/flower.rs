//! Росток света и фонарик-цветок (docs/light-flower.md): scripts/machines/light_bud.gd,
//! flower_lamp.gd и гербарий из scripts/core/herbarium.gd.

mod harvest;
mod thread;
pub use harvest::PickedFlower;
pub use thread::{Answer as ThreadAnswer, LightThread, Sewing};

use super::super::{power::tick, Building, GameWorld, Reply, Work, STEP};
use crate::{
    body::{cell_of, center},
    catalog::{
        balance::{
            LIGHT_BUD_FIRST_K, LIGHT_BUD_PETALS, LIGHT_BUD_RAINBOW_COLORS, LIGHT_BUD_RAINBOW_SHARE,
            LIGHT_BUD_SECONDS, LIGHT_BUD_SEEN_CELLS,
        },
        Item,
    },
    godot::Variant,
    inventory::{Inventory, Stack},
    light::LightId,
    math::{floor, Vec2},
    sound::Sound,
    state::State,
    worldgen::Cell,
};

/// Радужный цветок: номер следом за семью цветами луча.
pub const RAINBOW: u8 = 8;
/// Какой цветок и под каким лучом он вырос, по номеру цвета. Радужного луча нет.
pub const COLORS: [[&str; 2]; 9] = [
    ["", ""],
    ["красный", "красным"],
    ["зелёный", "зелёным"],
    ["жёлтый", "жёлтым"],
    ["синий", "синим"],
    ["пурпурный", "пурпурным"],
    ["голубой", "голубым"],
    ["белый", "белым"],
    ["радужный", ""],
];
/// Салют в честь собранного гербария.
const FIREWORKS: u32 = 7;
/// Раз в столько секунд раскрытый цветок смотрит, не подошёл ли хозяин.
const GUEST_PERIOD: f64 = 0.5;
/// Доли роста сравнивают с таким запасом.
const SLACK: f64 = 0.00001;

/// Росток растёт под лучом и берёт его цвет.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Bud {
    pub grow: f64,
    /// Сколько он вырос под каждым цветом луча.
    share: [f32; 8],
    /// Цвет раскрытого цветка. 0 — ещё не раскрылся.
    pub bloom: u8,
    /// Цвет луча, который светит на него сейчас.
    pub lit: u8,
    /// Сколько раз с него срывали лепестки.
    pub harvests: i64,
    /// Хозяин уже видел цветок.
    pub seen: bool,
    wait: f64,
    pub(in crate::world) light: Option<LightId>,
}

/// Фонарик светит цветом лепестка внутри.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct FlowerLamp {
    /// Как `bloom` у ростка. 0 — фонарик пуст.
    pub petal: u8,
    pub(in crate::world) light: Option<LightId>,
}

/// Лепесток цветка такого цвета.
pub fn petal(color: u8) -> Item {
    match color {
        RAINBOW => Item::PETAL_RAINBOW,
        color => Item(Item::PETAL_R.0 + u16::from(color.clamp(1, 7)) - 1),
    }
}

/// Чей это лепесток. 0 — не лепесток.
pub(in crate::world) fn color_of(item: Item) -> u8 {
    let mut colors = 1..=RAINBOW;
    colors.find(|&color| petal(color) == item).unwrap_or(0)
}

/// Сколько из восьми цветков света уже вырастил хозяин рюкзака.
pub fn herbarium(bag: &Inventory) -> usize {
    let grown = (1..=RAINBOW).filter(|&color| bag.seen.contains(petal(color)));
    grown.count()
}

impl Bud {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let mut share = [0.0; 8];
        for (share, saved) in share.iter_mut().zip(saved.list("share")).skip(1) {
            *share = saved.as_float().unwrap_or(0.0).clamp(0.0, 1.0) as f32;
        }
        Self {
            grow: saved.float("grow", 0.0).clamp(0.0, 1.0),
            share,
            bloom: saved.int("bloom", 0).clamp(0, RAINBOW.into()) as u8,
            harvests: saved.int("harvests", 0).max(0),
            seen: saved.flag("seen", false),
            ..Self::default()
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        let share = self.share.iter().map(|&share| f64::from(share));
        file.set("grow", self.grow);
        file.set("share", share.collect::<Variant>());
        file.set("bloom", self.bloom);
        file.set("harvests", self.harvests);
        file.set("seen", self.seen);
    }

    /// Сколько процентов он вырос.
    pub fn percent(&self) -> i32 {
        floor(self.grow * 100. + 0.0001).clamp(0, 100)
    }

    /// Цвет, под которым росток вырос больше. При равенстве — тот, что светит сейчас.
    pub fn lead(&self) -> u8 {
        let mut best = (0, 0.0);
        for (color, &share) in (0..).zip(&self.share).skip(1) {
            let share = f64::from(share);
            let tie = share > 0.0 && (share - best.1).abs() <= SLACK && color == self.lit;
            if share > best.1 + SLACK || tie {
                best = (color, share);
            }
        }
        best.0
    }

    /// Сколько цветов уже в бутоне: каждый дал не меньше четверти роста.
    pub fn colors(&self) -> i32 {
        let enough = |share: &&f32| f64::from(**share) >= LIGHT_BUD_RAINBOW_SHARE - 0.0005;
        self.share.iter().filter(enough).count() as i32
    }

    /// Сколько секунд такого луча нужно ростку, чтобы раскрыться. `None` — темно.
    fn needs(&self) -> Option<f64> {
        let parts = (self.lit.count_ones() as usize).checked_sub(1)?;
        Some(LIGHT_BUD_SECONDS[parts])
    }

    /// Прожить столько секунд под лучом, `haste` — во сколько раз быстрее обычного. `true` — раскрылся.
    fn shine(&mut self, seconds: f64, haste: f64) -> bool {
        let Some(needs) = self.needs() else {
            return false;
        };
        let add = (seconds * haste / needs).min(1.0 - self.grow);
        let share = &mut self.share[usize::from(self.lit)];
        *share = (f64::from(*share) + add) as f32;
        self.grow += add;
        if self.grow < 1.0 - SLACK {
            return false;
        }
        self.grow = 1.0;
        self.bloom = match self.lead() {
            _ if self.colors() >= LIGHT_BUD_RAINBOW_COLORS => RAINBOW,
            0 => self.lit,
            color => color,
        };
        (self.seen, self.wait) = (false, 0.0);
        true
    }
}

impl FlowerLamp {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        Self {
            petal: saved.int("petal", 0).clamp(0, RAINBOW.into()) as u8,
            light: None,
        }
    }
}

impl GameWorld {
    pub(super) fn run_bud(&mut self, i: usize, bud: &mut Bud) {
        let Building { cell, broken, .. } = self.buildings[i];
        if broken {
            return;
        }
        if bud.bloom == 0 {
            let is_new = bud.grow <= 0.0;
            if self.shine_on(i, bud, STEP) {
                self.hear_at(cell, Sound::Pickup, -8.0, 1.5);
            }
            if is_new && bud.grow > 0.0 {
                self.greet_sprout(i);
            }
        } else if !bud.seen && tick(&mut bud.wait, GUEST_PERIOD) {
            let owner = self.owner(i);
            bud.seen = (0..self.players()).any(|who| {
                let (x, y) = cell_of(self.cat(who).position);
                let away = (x - cell.x).abs().max((y - cell.y).abs());
                let is_mine = owner.is_none_or(|uid| uid == self.uid_of(who));
                is_mine && away <= LIGHT_BUD_SEEN_CELLS
            });
        }
    }

    /// Первый цветок мира растёт вдвое быстрее.
    fn bud_haste(&self) -> f64 {
        if self.blooms > 0 {
            1.0
        } else {
            LIGHT_BUD_FIRST_K
        }
    }

    /// Росток прожил столько секунд под нынешним лучом. `true` — раскрылся.
    fn shine_on(&mut self, i: usize, bud: &mut Bud, seconds: f64) -> bool {
        let is_open = bud.shine(seconds, self.bud_haste());
        self.blooms += i64::from(is_open);
        self.buildings[i].progress = bud.grow;
        if is_open {
            let Cell { x, y } = self.buildings[i].cell;
            self.hear_bloom(bud.bloom, center((x, y)));
        }
        is_open
    }

    /// То же без хозяина: луч светил столько секунд подряд.
    pub(in crate::world) fn grow_bud(&mut self, i: usize, seconds: f64) -> bool {
        let mut work = core::mem::take(&mut self.buildings[i].work);
        let is_open = match &mut work {
            Work::Bud(bud) => self.shine_on(i, bud, seconds),
            _ => false,
        };
        self.buildings[i].work = work;
        if is_open {
            self.relight(i);
        }
        is_open
    }

    /// Сколько секунд нынешнего луча осталось ростку до цветка. `None` — темно, или он уже раскрылся.
    pub(in crate::world) fn bud_needs(&self, i: usize) -> Option<f64> {
        let Work::Bud(bud) = &self.buildings[i].work else {
            return None;
        };
        let needs = bud.needs().filter(|_| bud.bloom == 0)?;
        Some((1.0 - bud.grow) * needs / self.bud_haste())
    }

    /// Сколько секунд красного луча нужно ростку до цветка, хоть сейчас и темно (`LightBud.seconds_under`).
    pub(in crate::world) fn red_needs(&self, bud: &Bud) -> f64 {
        (1.0 - bud.grow) * LIGHT_BUD_SECONDS[0] / self.bud_haste()
    }

    /// Сорвать лепестки раскрытого цветка, он снова станет бутоном. Росток расскажет о себе.
    pub(in crate::world) fn pluck(&mut self, i: usize, at: Vec2) -> Reply {
        let building = &mut self.buildings[i];
        let cell = building.cell;
        let item = match &mut building.work {
            Work::Bud(bud) if bud.bloom != 0 => {
                let item = petal(bud.bloom);
                *bud = Bud {
                    harvests: bud.harvests + 1,
                    lit: bud.lit,
                    light: bud.light.take(),
                    ..Bud::default()
                };
                item
            }
            _ => return Reply::Status(cell),
        };
        building.progress = 0.0;
        self.relight(i);
        let known = herbarium(&self.bag);
        self.hand_over_at(Stack::new(item, LIGHT_BUD_PETALS as u32), at);
        let found = Some(herbarium(&self.bag)).filter(|&now| now > known);
        let knew_rocket = self.bag.seen.contains(Item::FIREWORK);
        if found == Some(RAINBOW.into()) {
            self.hand_over_at(Stack::new(Item::FIREWORK, FIREWORKS), at);
        }
        self.hear_at(cell, Sound::Pickup, -8.0, 1.2);
        Reply::Plucked(PickedFlower {
            item,
            found,
            have: self.bag.count_of(item),
            first_rocket: !knew_rocket && self.bag.seen.contains(Item::FIREWORK),
        })
    }

    /// Вложить в фонарик лепесток из лапы. Прежний вернётся в рюкзак.
    pub(in crate::world) fn light_lamp(&mut self, i: usize) -> Reply {
        let color = color_of(self.bag.selected_stack().item);
        let building = &mut self.buildings[i];
        let cell = building.cell;
        let old = match &mut building.work {
            Work::FlowerLamp(lamp) if color != 0 && color != lamp.petal => {
                core::mem::replace(&mut lamp.petal, color)
            }
            _ => return Reply::Status(cell),
        };
        self.spend(1);
        if old != 0 {
            self.hand_over(Stack::new(petal(old), 1));
        }
        self.hear_at(cell, Sound::Pickup, -8.0, 1.3);
        self.relight(i);
        Reply::Switched(cell)
    }
}
