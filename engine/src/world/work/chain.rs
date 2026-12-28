//! Почему заказ стоит (раздел «ЗАКАЗЫ» в scripts/world/farm_board.gd): кто рядом с ящиком сделает или
//! принесёт вещь и что ему мешает. Говорит самое узкое место цепочки.

use super::{gap, words, Cell, Duty, GameWorld, Job, Why, Workplace, WORK_CHEST_CELLS};
use crate::{
    catalog::{
        balance::{BASKET_REACH, CART_REACH, CLOCKWORK_LEASH},
        Item,
    },
    world::{farm::next_to, Bake, Console, Work},
};
use alloc::{borrow::ToOwned, format, string::String};

/// Место, которое делает заказанное, ищем не дальше стольких клеток от ящика.
const FAR_MAKER: i32 = 40;
const LONELY: &str = "ящику нужен работник";
const ABSENT: &str = "в сундуках хозяйства этого нет";

/// Звено цепочки. Чем раньше, тем уже.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
enum Link {
    /// Мастеру не хватает припаса.
    Supply,
    /// Месту нужен работник.
    Hands,
    /// Сделать или принести некому.
    Nobody,
    /// Дело идёт.
    Going,
}

impl GameWorld {
    /// Почему заказ пока никто не несёт и сам собой не понесёт. `None` — несут, делают или работник
    /// сейчас придёт сам.
    pub fn order_trouble(&self, i: usize, item: Item) -> Option<String> {
        if self.fills_itself(i, item) {
            return None;
        }
        let (link, words) = self.order_link(i, item);
        let owner = self.place(i).owner;
        let staffed = self.linked_pail(i).is_some() && self.pool_size(owner) > 0;
        match link {
            Link::Going => None,
            // Место ждёт работника, а он у хозяина есть и придёт сам. Но к ящику без товара в
            // сундуках не придёт: нести нечего.
            Link::Hands if staffed => {
                (words == LONELY && !self.zone_has(i, item)).then(|| ABSENT.to_owned())
            }
            _ => Some(words),
        }
    }

    /// Кто взялся за заказ или на чём он встал.
    pub(super) fn order_chain(&self, i: usize, item: Item) -> String {
        self.order_link(i, item).1
    }

    /// Постройка у ящика кладёт вещь сама: пресс — панели, грядка — волокно, печка — выпечку.
    fn fills_itself(&self, i: usize, item: Item) -> bool {
        let cell = self.buildings[i].cell;
        let placed = self.beams.placed();
        let near = self.buildings.iter().zip(placed);
        let mut near = near.filter(|(other, _)| gap(other.cell, cell) <= WORK_CHEST_CELLS);
        near.any(|(other, placed)| match other.work {
            Work::Press(_) => item == Item::PANEL && next_to(other.cell, placed.dir & 3) == cell,
            Work::SporeBed(_) => {
                item == Item::SPORE_FIBER && next_to(other.cell, placed.dir & 3) == cell
            }
            Work::Oven(_) => Bake::ALL.iter().any(|bake| bake.item() == item),
            _ => false,
        })
    }

    /// Самое узкое звено заказа и слова о нём.
    fn order_link(&self, i: usize, item: Item) -> (Link, String) {
        let cell = self.buildings[i].cell;
        let near = self.places();
        let near = near.filter(|&(n, _)| gap(self.buildings[n].cell, cell) <= CART_REACH);
        let links = near.filter_map(|(n, place)| self.place_link(i, item, n, place));
        // Из равных говорит верхнее левое.
        let first = links.min_by_key(|&(link, n, _)| {
            let Cell { x, y } = self.buildings[n].cell;
            (link, y, x)
        });
        match first {
            Some((link, _, words)) if link < Link::Nobody => (link, words),
            _ if self.has_clockwork(i) => (Link::Going, "везёт заводной котик".into()),
            _ if self.has_gondola(i) => (Link::Going, "везёт гондола".into()),
            Some((link, _, words)) => (link, words),
            None => self.carrier_link(i, item),
        }
    }

    /// Что делает для заказа место рядом с ящиком.
    fn place_link(
        &self,
        i: usize,
        item: Item,
        n: usize,
        place: &Workplace,
    ) -> Option<(Link, usize, String)> {
        let away = gap(self.buildings[n].cell, self.buildings[i].cell);
        let close = away <= WORK_CHEST_CELLS;
        let (lonely, busy) = match &place.job {
            Job::Bench(bench) if close && bench.queue.contains(&item) => {
                if bench.missing != Item::NONE {
                    let words = format!("мастеру не хватает: {}", self.item_word(bench.missing));
                    return Some((Link::Supply, n, words));
                }
                ("верстаку нужен работник", "делает мастер")
            }
            Job::Cart(cart)
                if self.cart_target(n) == Some(i)
                    && self.cart_source(n).is_some()
                    && cart.takes(item) =>
            {
                ("тележке нужен работник", "везёт тележка")
            }
            Job::Lumber(_) if close && item == Item::LOG => {
                ("лесорубу нужен работник", "рубит лесоруб")
            }
            Job::Basket(_) if close && self.bears(n, item) => {
                ("корзине нужен работник", "собирает корзина")
            }
            _ => return None,
        };
        Some(if place.worker.is_some() {
            (Link::Going, n, busy.to_owned())
        } else {
            (Link::Hands, n, lonely.to_owned())
        })
    }

    /// Возит ли сюда груз заводной котик: лента его берёт и кладёт, а ящик стоит на его полу и не дальше
    /// поводка (`ClockworkConsole.hauls_to`).
    fn has_clockwork(&self, i: usize) -> bool {
        let Cell { x, y } = self.buildings[i].cell;
        let mut others = (0..self.buildings.len()).filter(|&n| {
            let other = self.buildings[n].cell;
            other.y == y && (other.x - x).abs() <= CLOCKWORK_LEASH
        });
        others.any(|n| self.console(n).is_some_and(Console::hauls))
    }

    /// Рядом никто не делает: несёт носильщик из сундуков зоны.
    fn carrier_link(&self, i: usize, item: Item) -> (Link, String) {
        let place = self.place(i);
        if self.told_stop(i) {
            return (Link::Nobody, "красный луч — стой".into());
        }
        let idle = place.duty == Duty::Idle && place.why == Some(Why::Nothing);
        if place.worker.is_some() && !idle {
            return (Link::Going, "несут из сундуков хозяйства".into());
        }
        let maker = self.far_maker(i, item).filter(|_| !self.zone_has(i, item));
        if let Some((n, away)) = maker {
            let what = words::place(self.buildings[n].kind);
            let cells = words::plural(away.into(), ["клетка", "клетки", "клеток"]);
            let words = format!("{what} далеко ({away} {cells}, а надо до {WORK_CHEST_CELLS})");
            return (Link::Nobody, words);
        }
        if place.worker.is_some() {
            (Link::Nobody, ABSENT.into())
        } else {
            (Link::Hands, LONELY.into())
        }
    }

    /// Лежит ли вещь в сундуках, откуда носильщик берёт.
    fn zone_has(&self, i: usize, item: Item) -> bool {
        let pail = self.linked_pail(i);
        let sources = pail.map(|pail| self.sources(i, pail));
        let mut sources = sources.into_iter().flatten();
        sources.any(|n| self.buildings[n].count_of(item) > 0)
    }

    /// Ближнее место хозяина, которое делает вещь, но до ящика не достаёт. `None` — такого нет, или
    /// рядом с ним есть сундук той же зоны, и носильщик принесёт сам.
    fn far_maker(&self, i: usize, item: Item) -> Option<(usize, i32)> {
        let (owner, cell) = (self.place(i).owner, self.buildings[i].cell);
        let zone = self.linked_pail(i).map(|pail| self.pail_zone(pail));
        let mut best: Option<(usize, i32)> = None;
        for (n, place) in self.places() {
            let makes = match &place.job {
                Job::Bench(bench) => bench.queue.contains(&item),
                Job::Lumber(_) => item == Item::LOG,
                Job::Basket(_) => self.bears(n, item),
                _ => false,
            };
            if place.owner != owner || !makes {
                continue;
            }
            let own = self.buildings[n].cell;
            let mut near = self.chests_near(own).into_iter();
            let reachable = near.any(|chest| {
                let chest = &self.buildings[chest];
                let zone = zone.as_ref();
                chest.orders().is_none()
                    && zone.is_some_and(|zone| zone.steps(chest.cell).is_some())
            });
            if reachable {
                return None;
            }
            let away = gap(own, cell);
            if away <= FAR_MAKER && best.is_none_or(|(_, near)| away < near) {
                best = Some((n, away));
            }
        }
        best
    }

    /// Растёт ли в досягаемости корзины то, что даёт такой плод.
    fn bears(&self, i: usize, item: Item) -> bool {
        let cell = self.buildings[i].cell;
        self.plants.iter().any(|plant| {
            let (x, y) = plant.stands();
            let near = (x - cell.x).abs() <= BASKET_REACH && (y - cell.y).abs() <= BASKET_REACH;
            near && plant.kind.breed().fruit == item
        })
    }
}
