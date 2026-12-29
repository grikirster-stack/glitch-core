//! Детали к призраку схемы за рыбки (`SchemeKit.hand_out`, `Player.scheme_kit_buy`, кнопка «Детали за …» в тетради).
//! Рыбки — из своего кошелька, детали — в рюкзак, а что не влезло — к лапам. На ярмарке кузнец шлёт их раз за смену.

use super::super::{Cause, GameWorld};
use crate::{
    catalog::Item,
    inventory::Stack,
    scheme::{kit, Block, Scheme},
    sound::Sound,
};
use alloc::{format, string::String, vec::Vec};

impl GameWorld {
    /// Можно ли здесь заказывать (`open_here`): в мастерской блоки и так даром, в главе схему собирают сами.
    fn is_kit_open(&self) -> bool {
        !self.is_workshop() && !self.is_story()
    }

    /// Стоит ли уже недостроенный призрак этой схемы (`placed`).
    fn is_ghost_of(&self, scheme: &Scheme) -> bool {
        let ghost = self.ghost.as_ref();
        ghost.is_some_and(|ghost| ghost.done.is_none() && ghost.title == scheme.title)
    }

    /// Каких блоков ещё не хватает своему призраку (`SchemeGoal._lack`): те, что не встали, без тех, что в рюкзаке.
    pub(in crate::world) fn ghost_lack(&self) -> Vec<(Item, u32)> {
        let mut need: Vec<(Item, u32)> = Vec::new();
        let cells = self.ghost.iter().flat_map(|ghost| &ghost.cells);
        for spot in cells.filter(|spot| !spot.is_done && !self.is_fitted(spot)) {
            match need.iter_mut().find(|(item, _)| *item == spot.item) {
                Some((_, count)) => *count += 1,
                None => need.push((spot.item, 1)),
            }
        }
        self.short_of(need)
    }

    /// Чего из нужного нет в рюкзаке.
    fn short_of(&self, need: Vec<(Item, u32)>) -> Vec<(Item, u32)> {
        let lack = need
            .into_iter()
            .map(|(item, count)| (item, count.saturating_sub(self.bag.count_of(item))));
        lack.filter(|&(_, count)| count > 0).collect()
    }

    /// Каких деталей схеме не хватает. Её призрак уже стоит — считают по нему, а то, что в нём встало, не в счёт.
    fn kit_parts(&self, scheme: &Scheme) -> Vec<(Item, u32)> {
        let lack = if self.is_ghost_of(scheme) {
            self.ghost_lack()
        } else {
            // Постройка, к которой схема встанет по совету тетради, уже стоит: второй такой не нужно.
            let has = self
                .advice_for(scheme)
                .and_then(|advice| self.standing(&advice));
            let needs = scheme.needs(&self.catalog).into_iter();
            let needs = needs.filter(|&(item, _)| Block::of(&self.catalog, item).is_some());
            let needs = needs.map(|(item, count)| (item, count - u32::from(Some(item) == has)));
            self.short_of(needs.collect())
        };
        kit::parts(&lack)
    }

    /// Сколько рыбок стоят детали, которых не хватает этой схеме (`SchemeBook._kit_cost`). 0 — заказать нечего или здесь
    /// не заказывают: тогда и кнопки нет.
    pub fn kit_cost(&self, scheme: &Scheme) -> u32 {
        let sum = kit::sum(&self.kit_parts(scheme));
        if self.is_kit_open() && sum <= kit::MOST {
            sum
        } else {
            0
        }
    }

    /// Заказать у кузнеца, чего не хватает схеме: призрака ещё нет — сначала он встаёт рядом с котиком. Возвращает,
    /// что сказать. Рыбок мало или на ярмарке заказ уже был — ничего не списано и не выдано, а призрак стоит.
    pub(in crate::world) fn order_kit(&mut self, scheme: &Scheme) -> Vec<String> {
        if self.kit_cost(scheme) == 0 {
            return Vec::new();
        }
        let mut said = Vec::new();
        if !self.is_ghost_of(scheme) {
            said = self.put_ghost(scheme, false);
        }
        let parts = kit::parts(&self.ghost_lack());
        let cost = kit::sum(&parts);
        if !self.is_ghost_of(scheme) || cost == 0 || cost > kit::MOST {
            return said;
        }
        let have = self.purse.fish.unwrap_or(0);
        if have < i64::from(cost) {
            said.push(format!(
                "Не хватает рыбок: нужно {cost}, а у тебя {have}. Рыбки дают котики за задания, рыбалка и рассветы"
            ));
            return said;
        }
        if !self.take_kit() {
            said.push(
                "На ярмарке кузнец шлёт детали раз в смену: следующий заказ — после рассвета"
                    .into(),
            );
            return said;
        }
        self.purse.spend_up_to(cost as i32, Cause::Kit);
        let mut is_all_in = true;
        let mut names = Vec::new();
        for (item, count) in parts {
            names.push(self.ware_word(item, count));
            is_all_in &= self.hand_over(Stack::new(item, count));
        }
        self.hear(Sound::Coin, -6.0, 1.0);
        let list = names.join(", ");
        said.push(if is_all_in {
            format!("Рыжик-кузнец прислал детали: {list}")
        } else {
            format!("Рыжик-кузнец прислал детали: {list}. В рюкзак влезло не всё — остальное у твоих лап")
        });
        said
    }

    /// «датчик», «огонёк ×2» (`CityShop.ware_word`).
    fn ware_word(&self, item: Item, count: u32) -> String {
        let name = self.catalog.item_name(item).to_lowercase();
        match count {
            0 | 1 => name,
            _ => format!("{name} ×{count}"),
        }
    }
}
