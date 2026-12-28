//! Двор работает сам (ADR-036): датчик у хозяйства переключил приказ рабочему месту, или заводной котик, которого
//! пустил луч, довёз груз. Рычаг и лента, пущенная лапой, не в счёт.

use super::{words, GameWorld};
use crate::{catalog::Machine as Kind, fair::LIGHT_NEED, world::Work};
use alloc::vec::Vec;

/// Луч от датчика идёт к месту через задержки, поэтому приказа ждут столько шагов.
const WAITS: i32 = 180;
/// Датчики «ЯЩИК» и «ПУСТО».
const SENSES: [u8; 2] = [3, 5];

/// Чей датчик переключился сам и сколько шагов ещё ждать приказа, который он сменит.
pub(super) type Trips = Vec<(i64, i32)>;

impl GameWorld {
    /// Датчик переключился, и не потому, что его только что поставили или повернули.
    pub(in crate::world) fn note_sensor(&mut self, i: usize) {
        let (mode, owner) = (self.beams.placed()[i].dir, self.buildings[i].builder);
        if self.buildings[i].kind == Kind::Sensor && SENSES.contains(&mode) {
            let trips = &mut self.fair.trips;
            trips.retain(|&(known, _)| known != owner);
            trips.push((owner, WAITS));
        }
    }

    /// Рабочим местам сменили приказ. Перед этим переключился датчик их хозяина — двор сработал без рук. Одно
    /// переключение отвечает один раз, сколько бы мест оно ни тронуло (`BeamSensor.take_trip`).
    pub(in crate::world) fn note_orders(&mut self) {
        for i in self.beams.take_told() {
            let owner = match &self.buildings[i].work {
                Work::Place(place) => place.owner,
                _ => None,
            };
            let trips = &mut self.fair.trips;
            let known = trips.iter().position(|&(known, _)| Some(known) == owner);
            if let Some(known) = known {
                let (owner, _) = trips.swap_remove(known);
                self.note_automation(owner);
            }
        }
    }

    pub(super) fn age_trips(&mut self) {
        self.fair.trips.retain_mut(|(_, left)| {
            *left -= 1;
            *left > 0
        });
    }

    /// Двор сработал сам (`note_light`).
    pub(in crate::world) fn note_automation(&mut self, owner: i64) {
        let id = self.fair.yard_of(owner);
        let Some(id) = id.filter(|_| !self.fair.is_empty() && self.has_fair()) else {
            return;
        };
        let yard = self.fair.yard_mut(id);
        if yard.cash.light >= LIGHT_NEED {
            return;
        }
        yard.cash.light += 1;
        if yard.cash.light_points() > 0 && yard.is_ready && !yard.is_neighbor() {
            self.tell_yard(id, words::automation());
        }
        self.tell_lead(id);
    }
}
