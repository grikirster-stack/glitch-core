//! Грузовая гондола (раздел «Груз» в scripts/world/cableway.gd). Правило одно: гондола везёт
//! заказанное. Она берёт из сундуков станции то, чего не хватает в ящиках заказа других станций
//! линии, и привозит туда. Станция — опора и сундуки не дальше шести клеток от неё. Без заказов
//! гондола катает котиков.

use super::{Cell, GameWorld};
use crate::{
    catalog::{
        balance::{CABIN_CARGO, WORK_CHEST_CELLS},
        Item, Machine as Kind,
    },
    inventory::Stack,
    sound::{Cue, Sound},
    world::{Cabin, Lift},
};
use alloc::{format, string::String, vec::Vec};

/// Заказ другой станции, который видит мастер: его сундук стоит у опоры этой.
pub(super) struct Far {
    /// Сундук у опоры, где вещи есть место.
    pub spot: Option<usize>,
    pub boxes: Vec<usize>,
    /// Сколько гондоле ещё везти.
    pub left: u32,
}

/// Чего ждут ящики одного хозяина. Ничей — `-1`, как в файле.
struct Demand {
    item: Item,
    owner: i64,
    count: u32,
}

/// Прибавить груз к такому же.
fn load(cargo: &mut Vec<(Stack, i64)>, parcel: Stack, owner: i64) {
    let mut known = cargo.iter_mut();
    let known = known.find(|(stack, whose)| stack.item == parcel.item && *whose == owner);
    match known {
        Some((stack, _)) => stack.count += parcel.count,
        None if parcel.is_empty() => {}
        None => cargo.push((parcel, owner)),
    }
}

fn total(cargo: &[(Stack, i64)]) -> u32 {
    cargo.iter().map(|(stack, _)| stack.count).sum()
}

impl GameWorld {
    /// Ящики заказа станции, ближние первыми.
    pub(super) fn boxes_at(&self, pylon: Cell) -> Vec<usize> {
        let mut near = self.stores_near(pylon);
        near.retain(|&n| self.buildings[n].kind == Kind::OrderBox);
        near
    }

    /// Сундуки станции, а за ними ящики червя.
    fn stores_at(&self, pylon: Cell) -> Vec<usize> {
        let near = self.stores_near(pylon).into_iter();
        let near = near.filter(|&n| self.buildings[n].kind != Kind::OrderBox);
        let (worm, plain): (Vec<_>, Vec<_>) =
            near.partition(|&n| self.buildings[n].kind == Kind::RequestBox);
        [plain, worm].concat()
    }

    /// Служит ли сундук хозяину заказа: он его или ничей.
    fn serves(&self, n: usize, owner: i64) -> bool {
        let building = &self.buildings[n];
        let chest = building.chest.as_ref();
        let whose = chest.and_then(|chest| chest.owner);
        !self.is_neighbors(building) && whose.is_none_or(|whose| whose == owner)
    }

    fn box_owner(&self, n: usize) -> i64 {
        let chest = self.buildings[n].chest.as_ref();
        chest.and_then(|chest| chest.owner).unwrap_or(-1)
    }

    /// Чего ждут ящики других станций линии. Ящик, до которого достаёт и эта, не в счёт.
    fn demand(&self, pylon: Cell) -> Vec<Demand> {
        let mut seen = self.boxes_at(pylon);
        let mut wants: Vec<Demand> = Vec::new();
        for station in self.cable.pylons(pylon) {
            if station == pylon {
                continue;
            }
            for n in self.boxes_at(station) {
                if seen.contains(&n) {
                    continue;
                }
                seen.push(n);
                let owner = self.box_owner(n);
                let orders = self.buildings[n].orders().into_iter();
                for order in orders.flat_map(|orders| orders.rows.iter().flatten()) {
                    let (item, count) = (order.item, self.buildings[n].wanted(order.item));
                    let mut known = wants.iter_mut();
                    match known.find(|want| want.item == item && want.owner == owner) {
                        Some(want) => want.count += count,
                        None if count == 0 => {}
                        None => wants.push(Demand { item, owner, count }),
                    }
                }
            }
        }
        wants
    }

    /// Гондола стоит у опоры: отдаёт заказанное здесь, лишнее оставляет в сундуке и берёт то, чего
    /// ждут на других станциях (`Cableway.cargo_stop`).
    pub(in crate::world) fn trade(&mut self, cabin: i64, pylon: Cell) {
        let place = self.cable.cabins.iter().position(|other| other.id == cabin);
        let Some(place) = place.filter(|_| self.is_pylon(pylon)) else {
            return;
        };
        let brought = self.cable.cabins[place].cargo.clone();
        let mut moved = false;
        // Что ждут здесь.
        let boxes = self.boxes_at(pylon);
        let mut kept = Vec::new();
        for (stack, owner) in brought.iter().copied() {
            let mut left = stack;
            for &n in &boxes {
                if self.box_owner(n) == owner {
                    left = self.buildings[n].stow(&self.catalog, left);
                }
            }
            moved |= left != stack;
            if !left.is_empty() {
                kept.push((left, owner));
            }
        }
        // Нужное другим едет дальше, остальному место в сундуке станции.
        let mut wants = self.demand(pylon);
        let stores = self.stores_at(pylon);
        let mut cargo = Vec::new();
        for (stack, owner) in kept {
            let mut known = wants.iter_mut();
            let want = known.find(|want| want.item == stack.item && want.owner == owner);
            let goes = want.map_or(0, |want| {
                let goes = want.count.min(stack.count);
                want.count -= goes;
                goes
            });
            let extra = Stack::new(stack.item, stack.count - goes);
            let left = stores.iter().fold(extra, |left, &n| {
                if self.serves(n, owner) {
                    self.put_back(n, left)
                } else {
                    left
                }
            });
            moved |= left != extra;
            let stays = Stack::new(stack.item, goes + left.count);
            load(&mut cargo, stays, owner);
        }
        // Погрузка. Первый круг — каждому заказу поровну, второй — остаток места тому, кому ещё надо.
        let mut room = (CABIN_CARGO as u32).saturating_sub(total(&cargo));
        let open = wants.iter().filter(|want| want.count > 0).count() as u32;
        let share = (room / open.max(1)).max(1);
        for most in [share, u32::MAX] {
            for want in &mut wants {
                let mut quota = want.count.min(room).min(most);
                for &n in &stores {
                    if !self.serves(n, want.owner) {
                        continue;
                    }
                    let parcel = Stack::new(want.item, quota);
                    let taken = self.buildings[n].take_out(parcel);
                    load(&mut cargo, taken, want.owner);
                    want.count -= taken.count;
                    quota -= taken.count;
                    room -= taken.count;
                    moved |= !taken.is_empty();
                }
            }
        }
        let is_empty = cargo.is_empty();
        if !moved && cargo == brought {
            return;
        }
        let cabin = &mut self.cable.cabins[place];
        cabin.cargo = cargo;
        let at = Some(cabin.middle());
        let sound = if is_empty {
            Sound::Place
        } else {
            Sound::Pickup
        };
        self.ear.cues.push(Cue {
            sound,
            at,
            volume: -12.,
            pitch: 0.9.into(),
        });
    }

    // ------------------------------------------------------------------ ДАЛЬНИЙ ЗАКАЗ

    /// Опора с канатом, до сундуков которой достаёт клетка.
    fn station_near(&self, Cell { x, y }: Cell) -> Option<Cell> {
        let pylons = self.cable.stations().filter(|&pylon| self.is_pylon(pylon));
        let near = pylons.filter_map(|pylon| {
            let (dx, dy) = ((pylon.x - x).abs(), (pylon.y - y).abs());
            let near = dx <= WORK_CHEST_CELLS && dy <= WORK_CHEST_CELLS;
            near.then_some((dx * dx + dy * dy, pylon))
        });
        near.min_by_key(|&(far, _)| far).map(|(_, pylon)| pylon)
    }

    /// Ящик заказа поставили. Если у опоры с канатом, заказанное в нём привезёт гондола.
    pub(in crate::world) fn note_station(&mut self, cell: Cell) {
        if self.station_near(cell).is_some() {
            self.lift = Some(Lift::Boxed);
        }
    }

    /// Возит ли гондола заказанное в этот ящик.
    pub(super) fn has_gondola(&self, n: usize) -> bool {
        let station = self.station_near(self.buildings[n].cell);
        station.is_some_and(|pylon| self.boxes_at(pylon).contains(&n))
    }

    /// Ждёт ли ящик заказа хоть на одной станции линии: гондола на ней возит груз.
    pub fn has_freight(&self, pylon: Cell) -> bool {
        let mut line = self.cable.pylons(pylon).into_iter();
        line.any(|station| !self.boxes_at(station).is_empty())
    }

    /// Груз гондолы коротко: первая вещь и сколько ещё — «уголь ×12 +8». `None` — везти нечего.
    pub fn cargo_brief(&self, cabin: &Cabin) -> Option<String> {
        let first = cabin.cargo().next()?;
        let words = format!("{} ×{}", self.item_word(first.item), first.count);
        Some(match cabin.load() - first.count {
            0 => words,
            rest => format!("{words} +{rest}"),
        })
    }

    /// Ящики других станций линии, куда гондола повезёт вещь из этого сундука, и сколько ей ещё
    /// везти: без того, что она им и так привезёт (`Cableway.far_orders`).
    fn far_boxes(
        &self,
        chest: usize,
        pylon: Cell,
        item: Item,
        near: &[usize],
    ) -> Option<(Vec<usize>, u32)> {
        let line = self.cable.pylons(pylon);
        let mut skip = self.boxes_at(pylon);
        skip.extend(near);
        let (mut boxes, mut owners) = (Vec::new(), Vec::new());
        for &station in line.iter().filter(|&&station| station != pylon) {
            for n in self.boxes_at(station) {
                let owner = self.box_owner(n);
                let known = skip.contains(&n) || boxes.contains(&n);
                if known || !self.buildings[n].is_ordered(item) || !self.serves(chest, owner) {
                    continue;
                }
                boxes.push(n);
                if !owners.contains(&owner) {
                    owners.push(owner);
                }
            }
        }
        if boxes.is_empty() {
            return None;
        }
        let need: u32 = boxes.iter().map(|&n| self.buildings[n].wanted(item)).sum();
        // Уже в пути: в сундуках станций, откуда гондола эти ящики возит, и в ней самой.
        let mut seen = Vec::new();
        let mut have = 0;
        for &station in &line {
            if self.boxes_at(station).iter().any(|n| boxes.contains(n)) {
                continue;
            }
            for n in self.stores_at(station) {
                if !seen.contains(&n) && owners.iter().any(|&owner| self.serves(n, owner)) {
                    have += self.buildings[n].count_of(item);
                }
                seen.push(n);
            }
        }
        for cabin in self
            .cable
            .cabins
            .iter()
            .filter(|cabin| cabin.hangs_on(&line))
        {
            let ours =
                |(stack, owner): &&(Stack, i64)| stack.item == item && owners.contains(owner);
            let cargo = cabin.cargo.iter().filter(ours);
            have += cargo.map(|(stack, _)| stack.count).sum::<u32>();
        }
        Some((boxes, need.saturating_sub(have)))
    }

    /// Дальний заказ вещи: сундук верстака стоит и у опоры, а ждут её на другой станции.
    pub(super) fn far_order(&self, i: usize, item: Item) -> Option<Far> {
        self.cable.stations().next()?;
        let near = self.order_boxes(i, item);
        let mut found: Option<(Cell, Far)> = None;
        for n in self.own_chests(i) {
            let building = &self.buildings[n];
            if building.kind == Kind::OrderBox {
                continue;
            }
            let Some(station) = self.station_near(building.cell) else {
                continue;
            };
            let has_room = self.takes_item(n, item);
            let other = found.as_ref().is_some_and(|(known, _)| *known != station);
            if other || found.is_some() && !has_room {
                continue;
            }
            let Some((boxes, left)) = self.far_boxes(n, station, item, &near) else {
                continue;
            };
            let spot = None;
            let (_, far) = found.get_or_insert((station, Far { spot, boxes, left }));
            if has_room {
                far.spot = Some(n);
                break;
            }
        }
        found.map(|(_, far)| far)
    }
}
