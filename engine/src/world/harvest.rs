//! Плашка у растения и ответ на сбор (`HUD._compute_hint`, `Game.plant_pick`).

use super::{GameWorld, Picked};
use crate::{math::round, terrain::Biome, worldgen::PlantKind};
use alloc::{format, string::String};
use PlantKind::*;

fn name(kind: PlantKind) -> &'static str {
    match kind {
        Sakura => "Сакура",
        Apple => "Яблоня",
        Bush => "Цветочный куст",
        Palm => "Пальма",
        Spruce => "Ёлочка",
        Mushroom => "Гигантский гриб",
        Rubber => "Каучуковое дерево",
        Wheat => "Колоски",
        Nest => "Гнездо пыхтунов",
        Cow => "Коровка-котик",
        Boletus => "Боровики",
    }
}

/// Почему плодов пока нет.
pub(super) fn waiting(kind: PlantKind) -> &'static str {
    match kind {
        Wheat => "колоски ещё зреют",
        Nest => "пыхтуны ещё не снесли яйцо",
        Cow => "коровка ещё не нагуляла молока",
        Boletus => "грибы ещё не выросли",
        Rubber => "сок ещё набегает",
        _ => "плоды ещё зреют",
    }
}

impl GameWorld {
    /// Как на плашке (`Plant.plant_name`): лесная ель выше снежной ёлочки.
    pub fn plant_name(&self, kind: PlantKind) -> &'static str {
        if kind == Spruce && self.land.biome == Biome::Forest {
            "Ель"
        } else {
            name(kind)
        }
    }

    /// На телефоне остаётся только первое действие (`HUD._touch_hint`).
    pub fn plant_hint(&self, number: usize, touch: bool) -> String {
        let Some(plant) = self.plants.get(number).filter(|p| p.alive) else {
            return String::new();
        };
        let kind = plant.kind;
        let name = self.plant_name(kind);
        let growth = plant.growth(self.clock.seconds);
        if growth < 1.0 {
            return format!("{name} растёт: {} %", round(growth * 100.0));
        }

        let squirrel = self.has_squirrel(number);
        if squirrel && self.offers_cone() {
            return "[E] — угостить белку шишкой".into();
        }
        let mut hint = match kind {
            _ if plant.fruit == 0 => format!("{name}: {}", waiting(kind)),
            Spruce if squirrel && touch => "[E] — потрясти ель".into(),
            Spruce if squirrel => "[E] — потрясти ель · белка ждёт шишку".into(),
            Bush => "[E] — сорвать цветы".into(),
            Rubber => format!("[E] — собрать сок: {name}"),
            Wheat => "[E] — срезать колоски".into(),
            Nest => "[E] — взять яйца".into(),
            Cow => "[E] — подоить коровку".into(),
            Boletus => "[E] — собрать грибы".into(),
            _ => format!("[E] — потрясти: {name}"),
        };
        if !touch && !plant.anchor && !kind.is_fixed() {
            hint.push_str(" · ЛКМ — срубить");
        }
        hint
    }

    /// Ответ использует имя из таблицы видов даже у лесной ели.
    pub fn harvest_words(&self, kind: PlantKind, picked: Picked) -> String {
        let fruit = match picked {
            Picked::Unripe => {
                let bowl = if kind == Rubber { " в плошку" } else { "" };
                return format!("{}: {}{bowl}", name(kind), waiting(kind));
            }
            Picked::Treat(_) => return "Белка взяла шишку и сбросила тебе гриб из своих запасов — белки сушат грибы на ветках!".into(),
            Picked::Busy => return "Белка ещё грызёт прошлую шишку — загляни попозже".into(),
            Picked::Foreign => return "Это сад соседей по ярмарке.".into(),
            Picked::Fruit(fruit) => fruit,
        };
        let item = self.catalog.item_name(fruit.item);
        let tip = match kind {
            Wheat => "Из трёх колосков выйдет мука",
            Nest => "С мукой, вишнями и углём — в печку: выйдет пирог",
            Cow => "С мукой и яйцом — в печку: выйдут блинчики",
            Boletus => "Грибы просят в деревне, а Корневой червь их любит",
            Rubber => "С серой из него выйдет резина",
            _ => return format!("Собрано: {item}"),
        };
        format!("Собрано: {} × {}. {tip}", item.to_lowercase(), fruit.count)
    }
}
