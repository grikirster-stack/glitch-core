//! Поручения жителей: они открывают следующий край (`Voyage._village_card`, `_village_ask` из
//! scripts/world/voyage.gd).

use super::Card;
use crate::{
    catalog::Item,
    terrain::Biome,
    world::{
        quests::{quest, NPCS},
        voyage::{words::land, TASKS},
        Favor, GameWorld,
    },
};
use alloc::{format, string::String};

/// Чьё поручение на карточке.
struct Errand {
    npc: usize,
    item: Item,
    /// Сколько ещё принести и сколько из этого уже в рюкзаке.
    left: u32,
    have: u32,
}

impl GameWorld {
    /// Первым идёт житель, для которого уже всё собрано, потом тот, кому помогали меньше. Из
    /// равных — кто просит то, что растёт здесь же, а не лежит в шахте.
    fn next_errand(&self) -> Option<Errand> {
        let errands = (0..NPCS.len()).map(|npc| {
            let Favor { level, brought } = self.favors[npc];
            let (item, need) = quest(npc, level, self.land.biome);
            let left = (need - brought).max(0) as u32;
            let have = self.bag.count_of(item);
            let order = (have < left, level, !self.grows_here(item));
            let errand = Errand {
                npc,
                item,
                left,
                have,
            };
            (order, errand)
        });
        let first = errands.min_by_key(|(order, _)| *order);
        first.map(|(_, errand)| errand)
    }

    /// Отнести жителю собранное, а если нечего — собрать, что он просит: поручения откроют
    /// дорогу в край `to`.
    pub(super) fn errand_card(&self, to: Biome) -> Option<Card> {
        let Errand {
            npc,
            item,
            left,
            have,
        } = self.next_errand()?;
        let [land, _] = land(to);
        let title = format!("Маршрут в «{land}»");
        let (who, name) = (NPCS[npc].name, self.catalog.item_name(item));
        let done = self.voyage.helped;
        if have >= left {
            let home = self.villagers.get(npc).map(|villager| villager.home);
            let text = format!("Отнеси жителям · {name} ×{left}");
            let card = Card::new(text, item, home).told(format!("Поручение · {who}"));
            return Some(Card {
                counter: "Поручения",
                ..card.titled(&title).counted(done as u32, TASKS as u32)
            });
        }
        let tail = [String::from(who), format!("Поручения {done}/{TASKS}")];
        if let Some(stored) = self.chest_card(item, left - have) {
            let detail = format!("{} · {}", stored.detail, tail.join(" · "));
            return Some(stored.told(detail).titled(&title).counted(have, left));
        }
        let card = Card::new(format!("Собери припасы · {name}"), item, None);
        let card = card.titled(&title).counted(have, left);
        Some(self.find(card, &tail, false))
    }
}
