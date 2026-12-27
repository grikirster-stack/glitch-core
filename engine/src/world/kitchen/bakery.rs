//! Печь пекарни в Городе котиков (`HouseInterior.bake`, `Oven.lack_pack`): печёт то же, что своя, но
//! сразу — она всегда горячая.

use super::{plan, Bake, Part};
use crate::{catalog::Item, inventory::Stack, world::GameWorld};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

/// Что говорит печь, когда готово, по порядку [`Bake::ALL`].
const READY: [&str; Bake::ALL.len()] = [
    "Пирог готов! Вишнёвый, с хрустящей корочкой. Ешь (ПКМ) или неси на праздник.",
    "Пирог готов! Яблочный, румяный. Ешь (ПКМ) или неси на праздник.",
    "Хлеб готов! Тёплый, с хрустящей корочкой. Ешь (ПКМ) или угости друзей.",
    "Печенье готово! Целая горсть, с кокосовой стружкой. Ешь (ПКМ) или угости друзей.",
    "Блинчики готовы! Горячие, прямо со сковородки. Ешь (ПКМ) или угости друзей.",
];

/// Где взять то, чего не хватило.
fn source(item: Item) -> Option<&'static str> {
    Some(match item {
        Item::FLOUR => "мука — из колосков, лапками",
        Item::EGG => "яйца — в гнёздах пыхтунов",
        Item::CHERRY => "вишни — на сакурах",
        Item::APPLE => "яблоки — на яблонях",
        Item::COCONUT => "кокосы — на пальмах",
        Item::MILK => "молоко — у коровки-котика на лугу",
        Item::COAL => "уголь — в земле",
        _ => return None,
    })
}

fn capital(words: &str) -> String {
    let mut letters = words.chars();
    let first = letters.next().into_iter().flat_map(char::to_uppercase);
    first.chain(letters).collect()
}

impl GameWorld {
    /// Испечь одну закладку. Что именно, выбирает вещь в лапе. Возвращает, что скажет печь.
    pub(in crate::world) fn bake_in_bakery(&mut self) -> String {
        let biome = self.land.biome;
        let held = self.bag.selected_stack().item;
        let bake = Bake::chosen_by(held, biome).unwrap_or_default();
        let parts = bake.parts(biome);
        match plan(&self.bag, &[], &parts, 1) {
            Ok(taken) => {
                for stack in taken {
                    self.bag.remove(stack.item, stack.count);
                }
                self.hand_over(Stack::new(bake.item(), bake.pieces() as u32));
                READY[bake as usize].to_owned()
            }
            Err(lack) => self.bakery_lacks(bake, &parts, &lack),
        }
    }

    fn bakery_lacks(&self, bake: Bake, parts: &[Part], lack: &[Stack]) -> String {
        let what = match bake {
            Bake::Pie | Bake::ApplePie => "пирога",
            Bake::Bread => "хлеба",
            Bake::Cookies => "печенья",
            Bake::Pancakes => "блинчиков",
        };
        let needs = parts.iter().map(|part| Stack::new(part.any[0], part.count));
        let needs = self.enumerate(&needs.collect::<Vec<_>>());
        let tips = lack.iter().filter_map(|stack| source(stack.item));
        let tips = tips.collect::<Vec<_>>().join("; ");
        let tips = if tips.is_empty() {
            tips
        } else {
            format!(" {}.", capital(&tips))
        };
        let lack = self.enumerate(lack);
        format!("Для {what} нужно: {needs}. Не хватает: {lack}.{tips}")
    }

    /// «мука, вишня × 2 и уголь».
    fn enumerate(&self, stacks: &[Stack]) -> String {
        let word = |stack: &Stack| {
            let name = self.catalog.item_name(stack.item).to_lowercase();
            match stack.count {
                1 => name,
                count => format!("{name} × {count}"),
            }
        };
        let mut words: Vec<String> = stacks.iter().map(word).collect();
        match words.pop() {
            Some(last) if words.is_empty() => last,
            Some(last) => format!("{} и {last}", words.join(", ")),
            None => String::new(),
        }
    }
}
