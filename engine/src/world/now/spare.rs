//! Рюкзак полон, а нужное лежит на земле: какую стопку не жаль бросить. В Godot карточка говорила «лишнее», а что лишнее —
//! молчала, и новичок выбрасывал то вишни для пирога, то руду для слитков.

use super::{apart, middle, Card};
use crate::{
    catalog::Item,
    inventory::Stack,
    world::{quests::NPCS, Favor, GameWorld},
};
use alloc::format;

/// Порода, которой под лапами сколько угодно, и сколько её оставляют себе на печку, горелку и стекло.
const PLAIN: [(Item, u32); 6] = [
    (Item::CLAY, 12),
    (Item::STONE, 12),
    (Item::SAND, 12),
    (Item::SCRAP, 24),
    (Item::SNOW, 0),
    (Item::MUSH_CAP, 0),
];
pub(super) const CRAMMED: &str = "Освободи место в рюкзаке";
pub(super) const UNLOADS: &str = "Рюкзак полон: сложи лишнее в сундук · кнопка «Сложить всё»";
/// Свой сундук не дальше стольких клеток — лишнее несут туда, а не бросают. А понёс — не дальше вдвое большего: дорога к
/// сундуку сперва бывает и прочь от него, и карточка на краю круга менялась с каждым шагом.
const UNLOAD: i32 = 32;

/// Такой породы под лапами сколько угодно.
pub(super) fn is_plain(item: Item) -> bool {
    PLAIN.iter().any(|(plain, _)| *plain == item)
}

impl GameWorld {
    /// Стопка, которую не жаль: её порода останется в рюкзаке, и хватит её на груз и поручения. Из таких — самая маленькая.
    /// Число — ячейка рюкзака.
    pub fn spare(&self) -> Option<(usize, Stack)> {
        let is_spare = |stack: &Stack| {
            let kept = PLAIN.iter().find(|(item, _)| *item == stack.item);
            let rest = self.bag.count_of(stack.item) - stack.count;
            kept.is_some_and(|(item, kept)| rest >= kept + self.asked(*item))
        };
        let slots = self.bag.slots.iter().copied().enumerate();
        let spare = slots.filter(|(_, stack)| !stack.is_empty() && is_spare(stack));
        spare.min_by_key(|(_, stack)| stack.count)
    }

    /// Сколько такой вещи ждут склад и жители.
    fn asked(&self, item: Item) -> u32 {
        let cargo = self.voyage.cargo.iter().filter(|line| line.item == item);
        let cargo: u32 = cargo.map(|line| line.short()).sum();
        let asks = (0..NPCS.len()).map(|npc| {
            let Favor { level, brought } = self.favors[npc];
            let (asked, need) = self.quest(npc, level);
            if asked == item {
                (need - brought).max(0) as u32
            } else {
                0
            }
        });
        cargo + asks.sum::<u32>()
    }

    /// Такой вещи в рюкзаке места нет, а свой сундук недалеко: «Сложить всё» разом освобождает всё, кроме быстрого ряда.
    /// В записи первого часа новичок бросал по стопке, через минуту рюкзак был снова полон, и так до вечера.
    pub(super) fn unload_card(&self, item: Item) -> Option<Card> {
        if self.bell_only || !self.lacks_room(item) {
            return None;
        }
        let mut packed = self.bag.slots[self.bag.hotbar()..].iter();
        if !packed.any(|stack| !stack.is_empty() && !stack.item.is_rented()) {
            return None;
        }
        let here = self.here();
        let reach = if self.focus.unloads {
            2 * UNLOAD
        } else {
            UNLOAD
        };
        let chests = self.buildings.iter().enumerate().filter(|&(i, building)| {
            let chest = self
                .calls_to(i)
                .filter(|_| apart(building.cell, here) <= reach);
            chest.is_some_and(|chest| chest.slots.iter().any(Stack::is_empty))
        });
        let (_, chest) = chests.min_by_key(|(_, building)| apart(building.cell, here))?;
        let card = Card::new(CRAMMED, item, Some(middle(chest.cell)));
        Some(card.told(UNLOADS))
    }

    /// Нажатие на карточку «Освободи место» бросит лишнее само. А рядом сундук — зовёт к нему.
    pub(super) fn offer_spare(&self, card: Card) -> Card {
        let is_crammed = card.text == CRAMMED && !card.detail.starts_with("Рюкзак полон");
        if let Some(unload) = self.unload_card(card.icon).filter(|_| is_crammed) {
            return card.after(unload);
        }
        let spare = self.spare().filter(|_| is_crammed && !self.bell_only);
        let Some((_, stack)) = spare.filter(|(_, stack)| stack.item != card.icon) else {
            return card;
        };
        let (name, count) = (self.catalog.item_name(stack.item), stack.count);
        Card {
            spare: Some(stack),
            ..card.told(format!(
                "Нажми на карточку — котик бросит лишнее: {name} ×{count}"
            ))
        }
    }
}
