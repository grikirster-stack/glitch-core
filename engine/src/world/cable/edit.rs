//! Сеанс мастерской не останавливает гондолы. Запоминаем только затронутые
//! линии и проверяем их перед откатом, в том числе за границей рамки.
use super::{Cabin, Cableway};
use crate::{world::GameWorld, worldgen::Cell};
use alloc::vec::Vec;

#[derive(Default)]
pub(crate) struct CableEdit {
    before: Layout,
    after: Layout,
    initial: Option<Order>,
}

/// Удаление первой линии сдвигает индексы всех следующих. Пока мазок
/// продолжается, читаем порядок на его начало. В истории он нужен только
/// для затронутых опор и гондол.
struct Order {
    stops: Vec<Cell>,
    cabins: Vec<i64>,
}

impl Order {
    fn new(cable: &Cableway) -> Self {
        Self {
            stops: cable.links.iter().map(|(p, _)| *p).collect(),
            cabins: cable.cabins.iter().map(|c| c.id).collect(),
        }
    }
}

struct Stop {
    at: Cell,
    placement: Option<u64>,
    links: Vec<Cell>,
    order: usize,
}

#[derive(Default)]
struct Layout {
    stops: Vec<Stop>,
    cabins: Vec<(usize, Cabin)>,
    next: i64,
}

fn placement(world: &GameWorld, at: Cell) -> Option<u64> {
    world.building_at(at).map(|i| world.buildings[i].placement)
}

impl Layout {
    fn has(&self, at: Cell) -> bool {
        self.stops.iter().any(|s| s.at == at)
    }

    fn cabin(&self, id: i64) -> bool {
        self.cabins.iter().any(|(_, c)| c.id == id)
    }

    fn remember(&mut self, world: &GameWorld, at: Cell, order: &Order) {
        if self.has(at) {
            return;
        }
        let cable = &world.cable;
        if self.stops.is_empty() {
            self.next = cable.next;
        }
        let slot = order
            .stops
            .iter()
            .position(|p| *p == at)
            .unwrap_or(usize::MAX);
        self.stops.push(Stop {
            at,
            placement: placement(world, at),
            links: cable.tied(at).to_vec(),
            order: slot,
        });
        for c in &cable.cabins {
            if c.span.0 == at && !self.cabin(c.id) {
                // Груз в истории не копируем. При снятии кабина должна быть
                // свободна, а у оставшейся груз мог уже доехать до склада.
                let mut pose = c.clone();
                pose.cargo.clear();
                let i = order
                    .cabins
                    .iter()
                    .position(|&id| id == c.id)
                    .unwrap_or(usize::MAX);
                self.cabins.push((i, pose));
            }
        }
    }

    fn matches(&self, world: &GameWorld) -> bool {
        let cable = &world.cable;
        self.stops
            .iter()
            .all(|s| s.placement == placement(world, s.at) && s.links == cable.tied(s.at))
            && self.cabins.iter().all(|(_, c)| {
                cable
                    .cabin(c.id)
                    .is_some_and(|c| self.has(c.span.0) && self.has(c.span.1))
            })
            && cable
                .cabins
                .iter()
                .all(|c| !self.has(c.span.0) || self.cabin(c.id))
    }
}

impl CableEdit {
    /// До изменения связи отмечаем обе линии, включая одиночные опоры.
    pub(crate) fn watch(&mut self, world: &GameWorld, at: Cell) {
        if self.before.has(at) {
            return;
        }
        let order = self.initial.get_or_insert_with(|| Order::new(&world.cable));
        for p in world.cable.pylons(at) {
            self.before.remember(world, p, order);
        }
    }

    /// Подвес и снятие в том же мазке не образуют шага истории.
    pub(crate) fn seal(&mut self, world: &GameWorld) -> bool {
        if self.before.matches(world) {
            return false;
        }
        self.initial = None;
        let order = Order::new(&world.cable);
        for s in &self.before.stops {
            self.after.remember(world, s.at, &order);
        }
        true
    }

    pub(crate) fn fits(&self, world: &GameWorld) -> bool {
        self.after.matches(world)
            && self
                .before
                .cabins
                .iter()
                .all(|(_, c)| self.after.cabin(c.id) || world.cable.cabin(c.id).is_none())
            && world
                .cable
                .cabins
                .iter()
                .filter(|c| self.after.cabin(c.id))
                .all(|c| {
                    // Сохранившуюся гондолу не перематываем. Если её нынешний
                    // пролёт исчезает, нельзя потерять груз или пассажира.
                    self.before.cabin(c.id)
                        && self
                            .before
                            .stops
                            .iter()
                            .any(|s| s.at == c.span.0 && s.links.contains(&c.span.1))
                        || world.can_lift_cabin(c)
                })
    }

    /// Опоры уже на местах. Соседние линии и их грузы не трогаем.
    pub(crate) fn swap(&mut self, cable: &mut Cableway) {
        let (to, from) = (&mut self.before, &mut self.after);
        cable.links.retain(|(at, _)| !to.has(*at));
        to.stops.sort_by_key(|s| s.order);
        for s in &to.stops {
            if !s.links.is_empty() {
                let i = s.order.min(cable.links.len());
                cable.links.insert(i, (s.at, s.links.clone()));
            }
        }
        from.cabins.sort_by_key(|(i, _)| *i);
        for (i, old) in from.cabins.iter_mut().rev() {
            let Some(pos) = cable.cabins.iter().position(|c| c.id == old.id) else {
                continue;
            };
            let now = &cable.cabins[pos];
            if to.cabin(old.id) && cable.tied(now.span.0).contains(&now.span.1) {
                continue;
            }
            *i = pos;
            *old = cable.cabins.remove(pos);
        }
        to.cabins.sort_by_key(|(i, _)| *i);
        for (i, c) in &to.cabins {
            if cable.cabin(c.id).is_none() {
                cable.cabins.insert((*i).min(cable.cabins.len()), c.clone());
            }
        }
        // Вернуть счётчик можно, только если на прогулке не выдавали другие номера.
        if cable.next == from.next {
            cable.next = to.next;
        } else {
            // На прогулке номера могли выдать и освободить снова.
            // После повтора все возвращённые номера тоже заняты.
            cable.next = cable.next.max(to.next);
        }
        core::mem::swap(to, from);
    }
}

impl GameWorld {
    pub(crate) fn can_lift_cabin(&self, c: &Cabin) -> bool {
        c.load() == 0 && !self.cats().any(|h| !h.is_dead() && h.ride == Some(c.id))
    }

    pub(crate) fn can_cut_pylon(&self, at: Cell) -> bool {
        self.cable
            .cabins
            .iter()
            .all(|c| c.span.0 != at && c.span.1 != at || self.can_lift_cabin(c))
    }

    pub(crate) fn edit_link(&mut self, a: Cell, b: Cell) -> bool {
        if a == b
            || !self.is_pylon(a)
            || !self.is_pylon(b)
            || self.cable.snag(&self.space(), a, b).is_some()
        {
            return false;
        }
        self.cable.tie(a, b);
        true
    }
}
