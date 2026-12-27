//! Слова о червях: что он делает, чего ждёт и что с этим делать хозяину (`WormBurrow.status_pack`,
//! `gear_help_packs`, `logic_hint`).

use super::{gear_item, Lack, Mood, Worm};
use crate::{
    catalog::{
        balance::{
            PET_DECOR_MAX, PET_FEEDER_CAP, PET_GEAR_LEVEL, PET_LEVEL_TRIPS, PET_SCALE_EVERY,
            PET_TRIPS,
        },
        Catalog, Item, Machine as Kind,
    },
    math::ceil,
    world::{request::cargo, work::words::plural, GameWorld, RequestBox},
};
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};

/// Украшения норы по порядку.
pub(super) const DECOR: [&str; PET_DECOR_MAX as usize] = [
    "цветы у входа",
    "фонарик",
    "флажок",
    "табличка с сердечком",
];

fn lower(catalog: &Catalog, item: Item) -> String {
    catalog.item_name(item).to_lowercase()
}

/// Что червь носит из этого слоя.
pub(super) fn unlocked(catalog: &Catalog, layer: u8) -> String {
    let goods = RequestBox::CARGO.into_iter();
    let goods = goods.filter(|&item| cargo(item).is_some_and(|(from, _)| from == layer));
    let names: Vec<_> = goods.map(|item| lower(catalog, item)).collect();
    names.join(", ")
}

impl Worm {
    /// Груз ему не по зубам: почему, что делать сейчас и откуда взять снаряжение.
    pub(in crate::world) fn gear_help(&self, catalog: &Catalog, layer: u8) -> [String; 2] {
        let goods = unlocked(catalog, layer);
        let tool = lower(catalog, gear_item(layer));
        let why = format!("Груз «{goods}» — для червя, у которого есть {tool}. Пока выбери в ящике червя другой груз.");
        [why, self.gear_advice(catalog, layer)]
    }

    /// Сколько ему расти до снаряжения или из чего его сделать.
    pub(in crate::world) fn gear_advice(&self, catalog: &Catalog, layer: u8) -> String {
        let item = gear_item(layer);
        let gear = catalog.item_name(item);
        let need = PET_GEAR_LEVEL[usize::from(layer)] as usize;
        let name = self.nick();
        if usize::from(self.level()) < need {
            let left = i64::from(PET_LEVEL_TRIPS[need - 2]) - self.trips;
            let unit = plural(left, ["рейс", "рейса", "рейсов"]);
            return format!(
                "{gear} впору червю {need}-го уровня: {name} подрастёт через {left} {unit}."
            );
        }
        let recipe = catalog.recipe_for(item).into_iter();
        let parts = recipe.flat_map(|recipe| recipe.inputs());
        let parts: Vec<_> = parts
            .map(|&(part, count)| {
                let part = lower(catalog, part);
                if count > 1 {
                    format!("{part} ×{count}")
                } else {
                    part
                }
            })
            .collect();
        let parts = parts.join(", ");
        format!("{name} уже дорос. {gear} делают лапками: {parts}. Чешуйку червь приносит каждый {PET_SCALE_EVERY}-й рейс. Надеть — E у норы.")
    }
}

impl GameWorld {
    /// Какого снаряжения не хватает для всего, что просит ящик. Ящика нет — нужен зуб.
    pub(super) fn worm_needs(&self, i: usize) -> u8 {
        let target = self.worm_box(i).map(|n| self.buildings[n].cell);
        let request = target.and_then(|cell| self.request_box(cell));
        request.map_or(1, |request| request.missing_gear())
    }

    /// Снаряжение посреди фразы. Нулевое — пусто.
    fn gear_name(&self, layer: u8) -> String {
        if layer == 0 {
            String::new()
        } else {
            lower(&self.catalog, gear_item(layer))
        }
    }

    /// Почему червь ждёт (`WormBurrow._why_word`).
    pub(in crate::world) fn worm_lack(&self, i: usize) -> String {
        let worm = self.burrow(i).and_then(|home| home.worm.as_ref());
        match worm.and_then(|worm| worm.lack) {
            Some(Lack::Feeder) => "рядом нет кормушки".into(),
            Some(Lack::Box) => "рядом нет ящика червя".into(),
            Some(Lack::Room) => "ящик червя полон".into(),
            Some(Lack::Nothing) => "груза в ящике хватает".into(),
            Some(Lack::Gear) => {
                let gear = self.gear_name(self.worm_needs(i));
                format!("для этого образца нужен {gear}")
            }
            Some(Lack::Food) | None => "кормушка пуста".into(),
        }
    }

    /// Что червь делает сейчас, одной фразой. `None` — в норе пусто.
    pub(in crate::world) fn worm_status(&self, i: usize) -> Option<String> {
        let worm = self.burrow(i)?.worm.as_ref()?;
        let nick = worm.nick();
        Some(match worm.mood {
            Mood::Away => {
                let cargo = lower(&self.catalog, worm.cargo);
                let left = ceil(worm.returns_in());
                format!("{nick} в рейсе: несёт {cargo}. Вернётся через {left} с.")
            }
            Mood::Sleeps => match self.worm_feeder(i).and_then(|n| self.bypass_words(n)) {
                Some(miss) => {
                    format!("{nick} голоден и спит: {miss}. Поставь кормушку ближе к тележке.")
                }
                None => format!("{nick} голоден и спит. Положи лакомство в кормушку у норы."),
            },
            Mood::Waits => format!("{nick} ждёт: {}.", self.worm_lack(i)),
            Mood::Home => {
                let trips = worm.trips;
                let grows = worm.grows_in();
                let grows = grows.map_or("".into(), |left| format!(", до роста: {left}"));
                format!("Мур! {nick} доволен. Рейсов: {trips}{grows}.")
            }
        })
    }

    /// Как назвать постройку, которая забирает плоды раньше кормушки.
    pub(super) fn taker_name(&self, chest: usize) -> String {
        let item = match self.buildings[chest].kind {
            Kind::RequestBox => Item::REQUEST_BOX,
            _ => Item::CHEST,
        };
        lower(&self.catalog, item)
    }

    /// Почему пуста кормушка, мимо которой ездит тележка. `None` — мимо не ездит никто.
    pub fn bypass_words(&self, feeder: usize) -> Option<String> {
        let taker = self.taker_name(self.cart_bypass(feeder)?);
        Some(format!(
            "плоды тележки забирает {taker} перед кормушкой"
        ))
    }

    /// Как дела у норы и кормушки, если смотреть издалека.
    pub fn pet_status(&self, i: usize) -> Option<String> {
        if let Some(feeder) = self.feeder(i) {
            let count = feeder.stock.len();
            return Some(format!("В кормушке {count} из {PET_FEEDER_CAP}"));
        }
        let status = self.worm_status(i);
        status.or_else(|| self.burrow(i).map(|_| "Нора пуста".into()))
    }

    /// Подсказка у норы и кормушки: что сделает E.
    pub fn pet_hint(&self, i: usize) -> Option<String> {
        self.burrow_hint(i).or_else(|| self.feeder_hint(i))
    }

    fn feeder_hint(&self, i: usize) -> Option<String> {
        let feeder = self.feeder(i)?;
        let count = feeder.stock.len();
        Some(if feeder.is_full() {
            format!("Кормушка полна: {count} из {PET_FEEDER_CAP}")
        } else {
            format!("[E] — положить лакомство в кормушку: {count} из {PET_FEEDER_CAP}")
        })
    }

    fn burrow_hint(&self, i: usize) -> Option<String> {
        let home = self.burrow(i)?;
        let is_own = home.owner.is_none() || home.is_of(self.uid);
        let Some(worm) = &home.worm else {
            return Some(if is_own {
                "[E] — нора пуста: приручи или позови червя".into()
            } else {
                "Нора другого котика".into()
            });
        };
        let nick = worm.nick();
        if !is_own {
            return Some(format!("Здесь живёт {nick} — червь другого котика"));
        }
        // У снаряжения и чешуйки в лапе своё дело.
        let held = self.bag.selected_stack().item;
        let layer = (1..=2).find(|&layer| gear_item(layer) == held);
        if layer.is_some_and(|layer| layer > worm.gear) {
            let gear = lower(&self.catalog, held);
            return Some(format!("[E] — надеть на червя: {gear}"));
        }
        if held == Item::WORM_SCALE {
            if let Some(next) = DECOR.get(usize::from(home.decor)) {
                return Some(format!("[E] — украсить нору: {next}"));
            }
        }
        Some(match worm.mood {
            Mood::Away => {
                let share = 1.0 - self.buildings[i].progress;
                let left = ceil(share * PET_TRIPS[usize::from(home.layer)]);
                format!("[E] — {nick} в рейсе, ещё {left} с")
            }
            Mood::Sleeps => format!("[E] — {nick} спит: кормушка пуста"),
            Mood::Waits => format!("[E] — {nick} ждёт: {}", self.lack_hint(i, worm.lack)),
            Mood::Home => format!("[E] — погладить: {nick} · рейсов: {}", worm.trips),
        })
    }

    /// То же, что [`GameWorld::worm_lack`], но короче: плашка узкая.
    fn lack_hint(&self, i: usize, lack: Option<Lack>) -> String {
        match lack {
            Some(Lack::Feeder) => "рядом нет кормушки".to_string(),
            Some(Lack::Box) => "нет ящика червя".into(),
            Some(Lack::Room) => "ящик червя полон".into(),
            Some(Lack::Nothing) => "груза хватает".into(),
            Some(Lack::Gear) => format!("нужен {}", self.gear_name(self.worm_needs(i))),
            Some(Lack::Food) | None => "кормушка пуста".into(),
        }
    }
}
