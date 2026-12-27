//! Вещи и рыбки на доске: заказы в ящиках, гондолы, которые их возят, что лежит в сундуках и на сколько
//! смен хватит копилок.

use super::{Mark, Row, Section, Yard};
use crate::{
    catalog::{
        balance::{CABIN_CARGO, PAIL_CAP},
        Item, Machine as Kind,
    },
    world::{
        cable::Cabin,
        work::{
            words::{fishes, plural},
            GameWorld, SELF,
        },
    },
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

/// Столько самых больших запасов показывает склад.
const STOCK: usize = 8;

/// Запас одной вещи: сколько её, в скольких сундуках и где больше всего.
struct Store {
    item: Item,
    count: u32,
    chests: usize,
    most: u32,
    richest: usize,
}

impl GameWorld {
    // ------------------------------------------------------------------ ЗАКАЗЫ

    /// Строка на каждую заказанную вещь: сколько лежит, а не хватает — на чём встало.
    pub(super) fn orders_section(&self, boxes: &[usize]) -> Section {
        let mut rows = Vec::new();
        let (mut all, mut met) = (0, 0);
        for &i in boxes {
            let building = &self.buildings[i];
            let orders = building.orders().map(|orders| &orders.rows[..]);
            let orders: Vec<_> = orders.unwrap_or_default().iter().flatten().collect();
            if orders.is_empty() {
                let words = "заказов нет: открой ящик и выбери, что держать";
                let row = Row::new(Item::ORDER_BOX, "Ящик заказа", words, Mark::Waits);
                rows.push(row.at(building.cell));
            }
            for order in orders {
                let lies = building.count_of(order.item);
                let is_met = lies >= order.count;
                let mut name = self.catalog.item_name(order.item).to_owned();
                if order.auto {
                    // Припас для мастера рядом ящик дописал сам, хозяин его не заказывал.
                    name += " для мастера";
                } else {
                    all += 1;
                    met += i32::from(is_met);
                }
                let (words, mark) = if is_met {
                    ("заказ набран".to_owned(), Mark::Works)
                } else {
                    let (left, why) = (order.count - lies, self.order_chain(i, order.item));
                    (format!("не хватает {left} — {why}"), Mark::Waits)
                };
                rows.push(Row {
                    count: format!("{lies} из {}", order.count),
                    place: Some("Ящик заказа".to_owned()),
                    ..Row::new(order.item, name, words, mark).at(building.cell)
                });
            }
        }
        let note = if all > 0 {
            format!("набрано {met} из {all}")
        } else {
            String::new()
        };
        Section::new("ЗАКАЗЫ", note, rows)
    }

    // ------------------------------------------------------------------ ГОНДОЛЫ

    /// Гондолы линий, у станций которых стоит ящик котика: они возят ему груз.
    pub(super) fn cabins_section(&self, boxes: &[usize]) -> Section {
        let serves = |cabin: &&Cabin| {
            let mut line = self.cable.line_of(cabin).into_iter();
            line.any(|pylon| self.boxes_at(pylon).iter().any(|n| boxes.contains(n)))
        };
        let cabins = self.cable.cabins.iter().filter(serves);
        let rows = cabins.map(|cabin| self.cabin_row(cabin)).collect();
        Section::new("ГОНДОЛЫ", "", rows)
    }

    fn cabin_row(&self, cabin: &Cabin) -> Row {
        let load = cabin.load();
        let goes = cabin.is_moving || self.is_automatic(cabin);
        let (words, mark) = match (load > 0, goes) {
            (true, true) => {
                let cargo = cabin.cargo();
                let cargo = cargo.map(|stack| {
                    let name = self.item_word(stack.item);
                    format!("{name} × {}", stack.count)
                });
                let cargo = cargo.collect::<Vec<_>>().join(", ");
                (format!("везёт: {cargo}"), Mark::Works)
            }
            (true, false) => (
                "стоит с грузом без луча: позови её к опоре или включи автоматику лучом".into(),
                Mark::Waits,
            ),
            _ if !self.is_line_waiting(cabin) => {
                ("заказы набраны — возить нечего".into(), Mark::Waits)
            }
            (false, true) => (
                "ходит по линии: на станциях нет заказанного".into(),
                Mark::Waits,
            ),
            (false, false) => (
                "стоит без луча: позови её к опоре или включи автоматику лучом".into(),
                Mark::Waits,
            ),
        };
        let name = self.catalog.item_name(Item::GONDOLA);
        Row {
            count: if load > 0 {
                format!("{load} из {CABIN_CARGO}")
            } else {
                String::new()
            },
            ..Row::new(Item::GONDOLA, name, words, mark).at(cabin.heading())
        }
    }

    /// Ждёт ли ещё вещей хоть один ящик на её линии, чей угодно: гондола возит всем.
    fn is_line_waiting(&self, cabin: &Cabin) -> bool {
        let line = self.cable.line_of(cabin).into_iter();
        let mut boxes = line.flat_map(|pylon| self.boxes_at(pylon));
        boxes.any(|n| {
            let building = &self.buildings[n];
            let orders = building.orders().into_iter();
            let mut orders = orders.flat_map(|orders| orders.rows.iter().flatten());
            orders.any(|order| building.wanted(order.item) > 0)
        })
    }

    // ------------------------------------------------------------------ СКЛАД И КОПИЛКИ

    /// Что лежит во всех сундуках котика, больше — выше (`Farm.stock_of`).
    pub(super) fn stock_section(&self) -> Section {
        let mut stores: Vec<Store> = Vec::new();
        let mut chests = 0;
        for (n, building) in self.buildings.iter().enumerate() {
            let chest = building.chest.as_ref();
            let Some(chest) = chest.filter(|chest| chest.owner == Some(SELF)) else {
                continue;
            };
            if building.permanent {
                continue;
            }
            chests += 1;
            let mut seen: Vec<Item> = Vec::new();
            for slot in chest.slots.iter().filter(|slot| !slot.is_empty()) {
                if seen.contains(&slot.item) {
                    continue;
                }
                seen.push(slot.item);
                let here = building.count_of(slot.item);
                match stores.iter_mut().find(|store| store.item == slot.item) {
                    Some(store) => {
                        store.count += here;
                        store.chests += 1;
                        if here > store.most {
                            (store.most, store.richest) = (here, n);
                        }
                    }
                    None => stores.push(Store {
                        item: slot.item,
                        count: here,
                        chests: 1,
                        most: here,
                        richest: n,
                    }),
                }
            }
        }
        stores.sort_by_key(|store| (core::cmp::Reverse(store.count), store.item.0));
        let rows = stores.iter().take(STOCK).map(|store| {
            let name = self.catalog.item_name(store.item);
            let forms = ["сундуке", "сундуках", "сундуках"];
            let words = format!("в {} {}", store.chests, plural(store.chests as i64, forms));
            let richest = &self.buildings[store.richest];
            let place = match richest.kind {
                Kind::OrderBox => Item::ORDER_BOX,
                Kind::RequestBox => Item::REQUEST_BOX,
                _ => Item::CHEST,
            };
            Row {
                count: format!("{}", store.count),
                place: Some(self.catalog.item_name(place).to_owned()),
                ..Row::new(store.item, name, words, Mark::Tells).at(richest.cell)
            }
        });
        Section::new("СКЛАД", format!("сундуков: {chests}"), rows.collect())
    }

    /// Копилки — одна казна: на сколько её хватит, у всех строк одно и то же.
    pub(super) fn pails_section(&self, yard: &Yard) -> Section {
        let mut total = 0;
        let rows = yard.pails.iter().filter_map(|&i| {
            let pail = self.pail(i)?;
            total += pail.fish;
            let left = self.shifts_left(i);
            let mut words = format!("{}, {}", fishes(pail.fish), self.lasts_words(i));
            if left == Some(0) {
                words += " — положи рыбки";
            }
            let mark = match left {
                None => Mark::Waits,
                Some(0) => Mark::Asks,
                Some(_) => Mark::Works,
            };
            Some(Row {
                count: format!("{} из {PAIL_CAP}", pail.fish),
                why: (left == Some(0)).then_some("мало рыбок"),
                ..Row::new(Item::FISH_PAIL, "Копилка", words, mark).at(self.buildings[i].cell)
            })
        });
        let mut rows: Vec<Row> = rows.collect();
        if rows.is_empty() && yard.hired > 0 {
            let words = "работникам нечем платить: поставь копилку и положи рыбки";
            let row = Row::new(Item::FISH_PAIL, "Копилки нет", words, Mark::Asks);
            rows.push(row);
        }
        let note = if yard.pails.len() > 1 {
            format!("общая казна: {}", fishes(total))
        } else {
            String::new()
        };
        Section::new("КОПИЛКИ", note, rows)
    }
}
