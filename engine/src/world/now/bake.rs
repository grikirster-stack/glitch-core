//! Пироги на карточке «Сейчас»: где поставить печку, что в неё положить и когда забрать готовое. В Godot о них говорила одна
//! строка — «Испеки в печке: мука, яйцо, вишни и уголь», — и новичок, который слушается карточки, дальше не знал, что делать.

use super::{
    make::{Deed, Step},
    middle, Card,
};
use crate::{
    catalog::{Item, Machine as Kind},
    world::{
        kitchen::{Bake, Baking},
        GameWorld,
    },
};
use alloc::{format, string::String};

impl GameWorld {
    /// Ближнее дело ради выпечки. `None` — это не она.
    pub(super) fn bake_card(&self, card: &Card, tail: &[String]) -> Option<Card> {
        let item = card.icon;
        let mut bakes = Bake::ALL.into_iter();
        let bake = bakes.find(|bake| !self.bell_only && bake.item() == item)?;
        let card = card.clone();
        let oven = self.near_oven();
        // Готовое уже испеклось: лежит под лапами, у печки или в сундуке.
        let beside = oven.map(|i| middle(self.buildings[i].cell));
        let mut places = beside.into_iter().chain([self.hero.position]);
        let baked = places.find_map(|place| self.lost_by(place, &[item]));
        if let Some(baked) = baked.or_else(|| self.ready_in_chest(item)) {
            return Some(card.after(baked));
        }
        let Some(i) = oven else {
            return Some(self.oven_card(card, tail));
        };
        let at = Some(middle(self.buildings[i].cell));
        let left = card.need.saturating_sub(card.have);
        let act = |text: &str, icon, detail: &str| Card::new(text, icon, at).told(detail);
        Some(match self.baking(i, bake, left) {
            Baking::Broken => {
                card.after(act("Почини печку", Item::OVEN, "Почини камнем или хламом"))
            }
            Baking::Waits => card.after(act(
                "Печка печёт — подожди",
                item,
                "Готовое ляжет в сундук у печки или рядом",
            )),
            Baking::Load(pick) => card.after(Card {
                paw: Some(pick),
                ..act(
                    "Положи припасы в печку",
                    pick,
                    "Всё нужное само уйдёт из рюкзака",
                )
            }),
            Baking::Lacks { item, have, need } => {
                let step = self.make_step(item, need - have, 0, false);
                let step = step.unwrap_or_else(|| self.fetch(item, have, need));
                self.take_step(card, step, tail)
            }
        })
    }

    /// Печки нет: сделать её и поставить. Пока котик не видел ни колоска, рецепт закрыт — с колоска и начинают.
    fn oven_card(&self, card: Card, tail: &[String]) -> Card {
        let oven = Item::OVEN;
        if self.bag.count_of(oven) > 0 {
            let at = Some(middle(self.base_mark()));
            let put = Card::new("Поставь печку у базы", oven, at);
            return card.after(put.told(self.catalog.about(oven)));
        }
        if let Some(lost) = self.lost(oven).or_else(|| self.ready_in_chest(oven)) {
            return card.after(lost);
        }
        let recipe = self.catalog.recipe_for(oven);
        let is_open = recipe.is_some_and(|recipe| self.catalog.unlocked(recipe, &self.known()));
        let step = self.make_step(oven, 1, 0, false).filter(|_| is_open);
        let wheat = Item::WHEAT;
        let step = step.unwrap_or_else(|| self.fetch(wheat, self.bag.count_of(wheat), 3));
        let aim = Some(oven);
        self.take_step(card, Step { aim, ..step }, tail)
    }

    fn fetch(&self, item: Item, have: u32, need: u32) -> Step {
        Step {
            deed: Deed::Fetch {
                item,
                have,
                need,
                chest: self.own_chest(item, need.saturating_sub(have)),
            },
            aim: None,
            dark: false,
        }
    }

    /// Взять из ближнего своего сундука, сколько бы там ни лежало.
    fn ready_in_chest(&self, item: Item) -> Option<Card> {
        let cell = self.buildings[self.chest_with(item, self.hero.position)?].cell;
        let text = format!("Возьми из сундука · {}", self.catalog.item_name(item));
        Some(Card::new(text, item, Some(middle(cell))))
    }

    /// Ближняя печка, как бы далеко она ни стояла: вторую ради пирога не ставят. Соседскую во дворе ярмарки не трогаем.
    fn near_oven(&self) -> Option<usize> {
        let here = self.here();
        let ovens = (0..self.buildings.len()).filter(|&i| {
            let building = &self.buildings[i];
            building.kind == Kind::Oven && self.yard_at(building.cell).is_none()
        });
        ovens.min_by_key(|&i| super::apart(self.buildings[i].cell, here))
    }
}
