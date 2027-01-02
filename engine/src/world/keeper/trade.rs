//! Торговля соседа с другими мирами (ADR-009 § 7): чего он ждёт, чем расплатится и что делает с посылкой (`world_orders`,
//! `world_gives`, `receive_parcel` и `send_back` из scripts/machines/keeper_post.gd).

use super::{count_of, rules::Print, Counts, Keeper, Post};
use crate::{
    catalog::Item,
    inventory::Stack,
    world::{
        voyage::post::{lot, Barter, Load, Pay, Trade, ASKS, GIVES, GOODS},
        GameWorld, WorldId,
    },
};
use core::cmp::Reverse;

/// Больше стольких вещей одной строкой не просят и не предлагают.
const MOST: u32 = 255;
/// Посылка меняет дело: через столько секунд он оглядится заново.
const SOON: f64 = 0.5;

/// Сначала то, чего больше.
fn sort(goods: &mut Counts) {
    goods.sort_by_key(|&(item, count)| (Reverse(count), item.0));
}

impl GameWorld {
    /// Чего сосед ждёт от других миров и чего у него в избытке. `None` — соседа нет, или сейчас этого не сказать: эталон
    /// построек при гостях он сложит сам, своим ходом. Никого нет (`alone`) — складываем сразу.
    pub fn keeper_trade(&mut self, alone: bool) -> Option<Trade> {
        let i = self.keeper_post()?;
        self.with_keeper(i, |world, keeper, post| {
            if alone {
                world.keeper_print(keeper, post);
            }
            let print = world.print.clone()?;
            let stock = world.own_stock(keeper, post.cell);
            Some(Trade {
                keeper: post.charter.name.clone(),
                asks: world.trade_asks(keeper, post, &print, &stock),
                gives: gives(keeper, post, &stock),
            })
        })?
    }

    /// То, что можно прислать почтой и чего ему самому не добыть. Сперва — что нужно сейчас, потом — чего в сундуке меньше,
    /// чем было в его запасе.
    fn trade_asks(&self, keeper: &Keeper, post: &Post, print: &Print, stock: &Counts) -> Counts {
        let mut short = Counts::new();
        for &Stack { item, count, .. } in &post.charter.stock {
            let need = count.saturating_sub(count_of(stock, item)).min(MOST);
            if need > 0 && lot(item).is_some() && !self.can_gather(print, post, item) {
                short.retain(|&(known, _)| known != item);
                short.push((item, need));
            }
        }
        let mut asks = Counts::new();
        for &(item, count) in &keeper.asks {
            let is_known = asks.iter().any(|&(known, _)| known == item);
            if lot(item).is_some() && !is_known {
                asks.push((item, count.max(count_of(&short, item)).clamp(1, MOST)));
            }
        }
        short.retain(|&(item, _)| asks.iter().all(|&(known, _)| known != item));
        sort(&mut short);
        asks.extend(short);
        asks.truncate(ASKS);
        asks
    }

    /// Посылка из другого мира. Нужное — в сундук, как подарок, остальное — к табличке: бери кто хочет. Потом сосед
    /// доплачивает за неё излишком, а нет его больше — рыбками.
    pub(in crate::world) fn take_parcel(
        &mut self,
        from: WorldId,
        [title, nick]: [&str; 2],
        goods: (Item, u32),
        back: Option<(i64, Barter)>,
    ) {
        let surplus = self.keeper_post().and_then(|i| {
            self.with_keeper(i, |world, keeper, post| {
                world.unpack_parcel(keeper, post, [title, nick], goods);
                back.and_then(|(_, barter)| world.take_surplus(keeper, post, barter))
            })?
        });
        if let Some((uid, barter)) = back {
            let pay = surplus.unwrap_or(Pay::Fish(barter.fish));
            self.outbox.push((from, Load::Payment(uid, pay)));
        }
    }

    fn unpack_parcel(
        &mut self,
        keeper: &mut Keeper,
        post: &Post,
        [title, nick]: [&str; 2],
        (item, count): (Item, u32),
    ) {
        if count == 0 || lot(item).is_none() {
            return;
        }
        // В его запасе бывает и то, чего постройкам не нужно, а просит он и такое.
        let is_kit = post.charter.stock.iter().any(|kit| kit.item == item);
        if is_kit || self.keeper_print(keeper, post).wanted.contains(item) {
            self.keeper_stows(post, item, count);
        } else {
            self.lay_out(post, item, count, None);
        }
        self.settle_debts(keeper, post);
        keeper.scan = keeper.scan.min(SOON);
        keeper.cheer_up();
        self.note_thing(["post", nick, title], count.into());
    }

    /// Взять из сундука обещанный излишек. `None` — его уже нет.
    fn take_surplus(&mut self, keeper: &Keeper, post: &Post, barter: Barter) -> Option<Pay> {
        let Barter { item, count, .. } = barter;
        let chest = self.keeper_chest(post.cell)?;
        let stock = self.own_stock(keeper, post.cell);
        let has_spare = count > 0 && spare(keeper, post, &stock, item) >= count;
        (has_spare && lot(item).is_some()).then(|| {
            self.buildings[chest].take_out(Stack::new(item, count));
            Pay::Goods(item, count)
        })
    }
}

/// Сколько вещи у него сверх запаса и того, чего он ждёт сам (`spare_of`).
fn spare(keeper: &Keeper, post: &Post, stock: &Counts, item: Item) -> u32 {
    let kit = post.charter.stock.iter().map(|kit| (kit.item, kit.count));
    let kept = kit.chain(keeper.asks.iter().copied());
    let kept = kept.filter(|&(known, _)| known == item);
    let kept: u32 = kept.map(|(_, count)| count).sum();
    count_of(stock, item).saturating_sub(kept)
}

/// Чего у него лишнего хотя бы на один заказ.
fn gives(keeper: &Keeper, post: &Post, stock: &Counts) -> Counts {
    let gives = GOODS.iter().filter_map(|&(item, lot)| {
        let spare = spare(keeper, post, stock, item);
        (spare >= lot).then_some((item, spare.min(MOST)))
    });
    let mut gives: Counts = gives.collect();
    sort(&mut gives);
    gives.truncate(GIVES);
    gives
}
