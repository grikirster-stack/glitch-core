//! Призрак ведёт лапу (`Player._ghost_step`): правая кнопка или палец на его клетке сами берут нужный блок, а
//! нельзя — котик говорит почему. Готовый блок призрак крутить не даёт: у пианино это нота, у задержки время, и
//! схема молча сломалась бы.

use super::super::GameWorld;
use crate::{
    body::{cell_of, center},
    catalog::Item,
    craft::Line,
    inventory::Stack,
    math::Vec2,
    paws::{Hands, REACH},
    state::State,
    worldgen::Cell,
};
use alloc::{format, string::String};

/// Выше такой доли досягаемости до клетки не дойти, а только добраться по ступенькам.
const HIGH: f64 = 0.7;

/// Правая кнопка, пока её держат.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Lead {
    is_held: bool,
    /// Это нажатие призрак взял себе: чужой блок до отпускания не встанет.
    is_muted: bool,
    cell: Option<Cell>,
}

impl GameWorld {
    /// Достанется ли призраку правая кнопка в этой точке мира, что бы под ней ни стояло. Готовый блок открывают и
    /// переключают, как обычно.
    pub fn is_ghost_pressed(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        let spot = self.ghost_at(Cell { x, y });
        spot.is_some_and(|spot| !spot.is_done || self.away(spot.cell) > REACH)
    }

    /// `before` — что было на прошлом шаге. Лапы его пропустили — это нажатие для призрака новое.
    pub(in crate::world) fn lead_hand(&mut self, before: Lead, hands: &mut Hands) {
        if !hands.place {
            return;
        }
        let (x, y) = cell_of(hands.at);
        let cell = Cell { x, y };
        let is_muted = if !before.is_held {
            !self.mind_ghost(cell)
        } else if before.cell == Some(cell) {
            before.is_muted
        } else {
            // Кнопку ведут по клеткам, как стену из камня: чужой блок в призрак не встаёт.
            self.ghost_at(cell).is_some()
        };
        self.lead = Lead {
            is_held: true,
            is_muted,
            cell: Some(cell),
        };
        hands.place = !is_muted;
    }

    /// Кнопку только что нажали. `true` — дело за лапами, `false` — котик уже сказал, что не так.
    fn mind_ghost(&mut self, cell: Cell) -> bool {
        let Some(&spot) = self.ghost_at(cell) else {
            return true;
        };
        let name = self.catalog.item_name(spot.item);
        let words: String = if self.away(cell) > REACH {
            let rise = self.hero.position.y() - center((cell.x, cell.y)).y();
            if rise > REACH * HIGH {
                "Высоко — построй ступеньки и заберись к призраку".into()
            } else {
                "Далеко — подойди к призраку ближе".into()
            }
        } else if spot.is_done {
            let building = self.building_at(cell);
            if !building.is_some_and(|i| self.buildings[i].turns()) {
                return true;
            }
            format!("«{name}» уже стоит как на схеме — крутить не нужно")
        } else if self.is_blocked(&spot) {
            match self.building_at(cell) {
                Some(_) => {
                    let other = self.station_name(cell);
                    format!("Клетка занята: убери «{other}» — по схеме здесь «{name}»")
                }
                None => format!("Клетка занята: выкопай её — по схеме здесь «{name}»"),
            }
        } else {
            let words = format!("Сюда нужен блок «{name}» — в рюкзаке его нет");
            if self.take_in_hand(spot.item) {
                return true;
            }
            words
        };
        self.said.push(words);
        false
    }

    /// Взять вещь в лапу: из быстрого ряда, а из глубины рюкзака — на место той, что в лапе. В мастерской её дают
    /// даром. `false` — такой нет.
    fn take_in_hand(&mut self, item: Item) -> bool {
        if self.bag.selected_stack().item == item {
            return true;
        }
        if self.bag.in_hotbar(item) {
            self.bag.hold(item);
            return true;
        }
        let mut deep = self.bag.hotbar()..self.bag.open();
        if let Some(slot) = deep.find(|&slot| self.bag.slots[slot].item == item) {
            self.bag.swap(self.bag.selected, slot);
            return true;
        }
        if !self.is_workshop() {
            return false;
        }
        let (_, batch) = Line::Free(item).output(&self.catalog);
        let left = self.bag.add(&self.catalog, Stack::new(item, batch));
        left.count < batch && self.take_in_hand(item)
    }
}
