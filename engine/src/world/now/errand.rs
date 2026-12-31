//! Поручения жителей: они открывают следующий край и рецепт прилавка (`Voyage._village_card`, `meet_card`,
//! `_village_ask` из scripts/world/voyage.gd).

use super::Card;
use crate::{
    catalog::Item,
    terrain::Biome,
    world::{
        quests::NPCS,
        voyage::{words::land, TASKS},
        Favor, GameWorld,
    },
};
use alloc::{format, string::String};

/// Чьё поручение на карточке.
pub(super) struct Errand {
    npc: usize,
    item: Item,
    /// Сколько ещё принести и сколько из этого уже в рюкзаке.
    left: u32,
    pub have: u32,
}

impl Errand {
    /// Осталось отнести.
    pub fn is_ready(&self) -> bool {
        self.have >= self.left
    }
}

impl GameWorld {
    /// Первым идёт житель, для которого уже всё собрано, потом тот, кому помогали меньше. Из
    /// равных — кто просит то, что растёт здесь же, а не лежит в шахте.
    pub(super) fn next_errand(&self) -> Option<Errand> {
        let errands = (0..NPCS.len()).map(|npc| {
            let Favor { level, brought } = self.favors[npc];
            let (item, need) = self.quest(npc, level);
            let errand = Errand {
                npc,
                item,
                left: (need - brought).max(0) as u32,
                have: self.bag.count_of(item),
            };
            let order = (!errand.is_ready(), level, !self.grows_here(item));
            (order, errand)
        });
        let first = errands.min_by_key(|(order, _)| *order);
        first.map(|(_, errand)| errand)
    }

    /// Поручения откроют дорогу в край `to`.
    pub(super) fn errand_card(&self, errand: &Errand, to: Biome) -> Card {
        let ([land, _], done) = (land(to), self.voyage.helped);
        let title = format!("Маршрут в «{land}»");
        let card = self.help_card(errand, &title, &format!("Поручения {done}/{TASKS}"));
        if !errand.is_ready() {
            return card;
        }
        Card {
            counter: "Поручения",
            ..card.counted(done as u32, TASKS as u32)
        }
    }

    /// Первое поручение в этом краю: от него откроется рецепт прилавка. Число — сколько сделано: у самого
    /// прилавка счёт дальше, поэтому здесь оно меньше нуля. `None` — жителей тут нет.
    pub(super) fn meet_card(&self) -> Option<(Card, i32)> {
        const WHY: &str = "Откроет рецепт прилавка";
        let errand = self.next_errand()?;
        self.villagers.get(errand.npc)?;
        let card = self.help_card(&errand, "Жители ждут помощи", WHY);
        Some(if errand.is_ready() {
            let detail = format!("{} · {WHY}", card.detail);
            (card.told(detail), -1)
        } else {
            (card, errand.have.min(998) as i32 - 1000)
        })
    }

    /// Первое поручение жителя само по себе, без края и рецепта, которые оно откроет. `None` — жителей тут нет.
    pub(super) fn favor_card(&self, title: &str) -> Option<Card> {
        let errand = self.next_errand()?;
        self.villagers.get(errand.npc)?;
        Some(self.help_card(&errand, title, "Отнеси ему — и готово"))
    }

    /// Отнести жителю собранное, а если нечего — собрать, что он просит. Строка о том, где это взять,
    /// кончается словами `end`.
    fn help_card(&self, errand: &Errand, title: &str, end: &str) -> Card {
        let &Errand {
            npc,
            item,
            left,
            have,
        } = errand;
        let (who, name) = (self.npc_name(npc), self.catalog.item_name(item));
        if errand.is_ready() {
            let home = self.villagers.get(npc).map(|villager| villager.home);
            let text = format!("Отнеси жителям · {name} ×{left}");
            let card = Card::new(text, item, home).told(format!("Поручение · {who}"));
            return card.titled(title);
        }
        if let Some(stored) = self.chest_card(item, left - have) {
            let detail = format!("{} · {who} · {end}", stored.detail);
            return stored.told(detail).titled(title).counted(have, left);
        }
        let card = Card::new(format!("Собери припасы · {name}"), item, None);
        let card = card.titled(title).counted(have, left);
        self.find(card, &[String::from(who), end.into()], false)
    }
}
