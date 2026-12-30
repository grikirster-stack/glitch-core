//! Кормушка (scripts/machines/worm_feeder.gd): миска лакомств у норы, перед каждым рейсом червь съедает
//! одно. Кладут их лапой, их возит тележка и бросает раздатчик: что легло рядом, кормушка подбирает сама.

use super::{is_feed, TREATS};
use crate::{
    catalog::{
        balance::{CLOCKWORK_CARRY, PET_FEEDER_CAP},
        Item,
    },
    drops::Drop,
    godot::Variant,
    inventory::Stack,
    sound::Sound,
    state::State,
    world::{building::Chest, item, power::tick, GameWorld, Work},
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

/// Раз в столько секунд кормушка смотрит, не лежит ли рядом лакомство.
const PICK_EVERY: f64 = 0.5;

/// Кормушка.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Feeder {
    /// Лакомства по порядку: первым червь съест то, что положили раньше.
    pub stock: Vec<Item>,
    /// Из какого сундука её в последний раз кормил раздатчик или заводной котик и в какой день.
    supplier: Option<(Cell, i64)>,
    look: f64,
}

impl Feeder {
    pub(in crate::world) const SIZE: usize = PET_FEEDER_CAP as usize;

    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let treats = saved.list("stock").iter().filter_map(Variant::as_int);
        let treats = treats.map(item).filter(|&item| is_feed(item));
        let number = |value: &Variant| value.as_int().unwrap_or(0);
        let supplier = match saved.list("src") {
            [x, y, day, ..] => {
                let cell = Cell {
                    x: number(x) as i32,
                    y: number(y) as i32,
                };
                Some((cell, number(day))).filter(|&(_, day)| day >= 0)
            }
            _ => None,
        };
        Self {
            stock: treats.take(Self::SIZE).collect(),
            supplier,
            look: 0.0,
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        let stock = self.stock.iter().map(|item| item.0);
        file.set("stock", Variant::from_iter(stock));
        let supplier = self.supplier.map(|(Cell { x, y }, day)| {
            let row = [i64::from(x), i64::from(y), day];
            Variant::from_iter(row)
        });
        file.set_or_drop("src", supplier);
    }

    pub(in crate::world) fn is_full(&self) -> bool {
        self.stock.len() >= Self::SIZE
    }

    pub(in crate::world) fn takes(&self, item: Item) -> bool {
        is_feed(item) && !self.is_full()
    }

    /// Положить лакомства. Возвращает, сколько их влезло.
    pub(in crate::world) fn receive(&mut self, treats: Stack) -> u32 {
        if !self.takes(treats.item) {
            return 0;
        }
        let taken = treats.count.min((Self::SIZE - self.stock.len()) as u32);
        let count = self.stock.len() + taken as usize;
        self.stock.resize(count, treats.item);
        taken
    }

    /// Лакомства принесли сами, без хозяина: вот из какого сундука и в какой день.
    pub(in crate::world) fn feed_from(&mut self, chest: Cell, day: i64) {
        self.supplier = Some((chest, day));
    }

    /// Кормушка в числах, по ним её сверяют с игрой.
    pub fn numbers(&self) -> [f64; 5] {
        let add = |all, treat: &Item| (all * 31 + i32::from(treat.0)) % 1_000_003;
        let stock = self.stock.iter().fold(0, add);
        let (Cell { x, y }, day) = self.supplier.unwrap_or((Cell { x: 0, y: 0 }, -1));
        [stock.into(), self.look, x.into(), y.into(), day as f64]
    }

    /// Лакомство, которое червь съест перед рейсом. `None` — кормушка пуста.
    pub(super) fn serve(&mut self) -> Option<Item> {
        (!self.stock.is_empty()).then(|| self.stock.remove(0))
    }
}

impl GameWorld {
    pub fn feeder(&self, i: usize) -> Option<&Feeder> {
        match &self.buildings.get(i)?.work {
            Work::Feeder(feeder) => Some(feeder),
            _ => None,
        }
    }

    pub(in crate::world) fn feeder_mut(&mut self, i: usize) -> Option<&mut Feeder> {
        match &mut self.buildings[i].work {
            Work::Feeder(feeder) => Some(feeder),
            _ => None,
        }
    }

    /// Шаг кормушки: подобрать лакомства, которые лежат под ней и сбоку.
    pub(in crate::world) fn run_feeder(&mut self, i: usize) {
        let Some(feeder) = self.feeder_mut(i) else {
            return;
        };
        if !tick(&mut feeder.look, PICK_EVERY) || feeder.is_full() {
            return;
        }
        let (day, keeper) = (self.clock.day, self.keeper_of(i));
        let cell @ Cell { x, y } = self.buildings[i].cell;
        for dx in [0, -1, 1] {
            let treats = TREATS.into_iter().chain([Item::PIE]);
            // Сначала то, что ничьё, а потом — что ждёт хозяина: его кормушке оно тоже достанется.
            for (item, waits) in treats.flat_map(|item| [(item, false), (item, true)]) {
                let fits =
                    |drop: &Drop| (drop.kept_for != 0) == waits && self.yields_to(drop, keeper);
                let Some(n) = self.drops.pile(item, (x + dx, y), fits) else {
                    continue;
                };
                let (treats, chest) = (self.drops.list[n].stack, self.drops.list[n].chest);
                let Some(feeder) = self.feeder_mut(i) else {
                    return;
                };
                let taken = feeder.receive(treats);
                if taken == 0 {
                    return;
                }
                if let Some(chest) = chest {
                    feeder.feed_from(chest, day);
                }
                self.drops.take_from(n, taken);
                self.hear_at(cell, Sound::Pickup, -12.0, 1.3);
            }
        }
    }

    /// Сундук, из которого её кормят без хозяина: сегодня или вчера, и он ещё на месте.
    fn supply_chest(&self, i: usize) -> Option<usize> {
        let (cell, day) = self.feeder(i)?.supplier?;
        let n = self
            .building_at(cell)
            .filter(|_| day >= self.clock.day - 1)?;
        let (feeder, source) = (&self.buildings[i], &self.buildings[n]);
        let gives = self.gives_to(n, feeder.builder);
        (gives && (feeder.kept || !self.is_neighbors(source))).then_some(n)
    }

    /// Сколько лакомств в запасе: в кормушке и в сундуке, из которого её кормят.
    pub(in crate::world) fn feed_ahead(&self, i: usize) -> i64 {
        let own = self.feeder(i).map_or(0, |feeder| feeder.stock.len() as i64);
        let chest = self.supply_chest(i).map(|n| self.buildings[n].chest.iter());
        let slots = chest.into_iter().flatten().flat_map(|chest| &chest.slots);
        let feed = slots.filter(|slot| !slot.is_empty() && is_feed(slot.item));
        own + feed.map(|slot| i64::from(slot.count)).sum::<i64>()
    }

    /// Хозяина нет, а кормушка пуста: из того же сундука в неё переложат столько, сколько заводной котик
    /// унёс бы за ходку (`WormFeeder.paper_refill`).
    pub(in crate::world) fn refill_feeder(&mut self, i: usize) {
        let Some(n) = self.supply_chest(i) else {
            return;
        };
        let mut most = CLOCKWORK_CARRY as u32;
        for k in 0..Chest::SIZE {
            let Some(chest) = &self.buildings[n].chest else {
                return;
            };
            let treats = Stack::new(chest.slots[k].item, chest.slots[k].count.min(most));
            let taken = self
                .feeder_mut(i)
                .map_or(0, |feeder| feeder.receive(treats));
            if let Some(chest) = &mut self.buildings[n].chest {
                chest.slots[k].take(taken);
            }
            most -= taken;
        }
    }

    /// E у кормушки (`WormFeeder.interact`): положить лакомства из лапы.
    pub(in crate::world) fn fill_feeder(&mut self, i: usize) {
        const CAP: i32 = PET_FEEDER_CAP;
        let held = self.bag.selected_stack();
        let Some(feeder) = self.feeder_mut(i) else {
            return;
        };
        if held.is_empty() || !is_feed(held.item) {
            let count = feeder.stock.len();
            let miss = if count == 0 {
                self.cart_bypass(i)
            } else {
                None
            };
            self.said.push(match miss {
                Some(chest) => {
                    let taker = self.taker_name(chest);
                    format!("Кормушка пуста: тележка кладёт плоды в {taker} перед ней — в первую постройку на своём пути. Поставь кормушку ближе к тележке, и плоды пойдут сюда.")
                }
                None => format!("Кормушка: {count} из {CAP}. Возьми в лапу яблоко, вишню, кокос, гриб или шишку — и E. От пирога червь носит больше."),
            });
            return;
        }
        let taken = feeder.receive(held);
        let count = feeder.stock.len();
        if taken == 0 {
            return self.said.push(format!("Кормушка полна: {count} из {CAP}."));
        }
        self.spend(taken);
        self.hear_at(self.buildings[i].cell, Sound::Place, -12.0, 1.2);
        self.said.push(format!("В кормушке {count} из {CAP}."));
    }
}
