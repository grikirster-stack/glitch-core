//! Блок по схеме настраивается сам (`GhostPlan.configure`), а собранная схема подсказывает про уголь огонькам.

use super::{
    super::{GameWorld, Work},
    Ghost,
};
use crate::{
    beams::{Device, BLUE, GREEN, RED, WHITE},
    catalog::Machine as Kind,
    scheme::{pack_screen, unpack_neuron},
};
use core::mem::replace;

/// Положение и режим обычной постройки меньше этого. Дальше идут веса нейрона и точки экрана.
const PLAIN: i64 = 0xFF;

impl GameWorld {
    /// Поставить как на схеме. Отрицательное — оставить, как есть.
    pub(super) fn set_up(&mut self, i: usize, dir: i64, mode: i64) {
        let building = &self.buildings[i];
        let is_neighbours = building.permanent && building.kept;
        // Чужой двор призрак не перенастраивает: схема поверх него погасила бы замок копилки.
        if is_neighbours || dir < 0 && mode < 0 {
            return;
        }
        if building.turns() && (0..PLAIN).contains(&dir) {
            let positions = i64::from(building.positions());
            self.face(i, (dir % positions) as u8);
        }
        if self.buildings[i].kind == Kind::Screen {
            return self.fill_screen(i, dir, mode);
        }
        if let Work::Console(console) = &mut self.buildings[i].work {
            return console.set_starter(mode);
        }
        let plain = (0..PLAIN).contains(&mode).then_some(mode as u8);
        self.beams.tune(i, |device| match device {
            Device::Neuron {
                weights, threshold, ..
            } => {
                let learnt = unpack_neuron(mode);
                if let Some(learnt) = learnt {
                    (*weights, *threshold) = learnt;
                }
                learnt.is_some()
            }
            Device::Mirror { split } => replace(split, mode == 1) != *split,
            Device::Shutter { yes, .. } if plain.is_some() => replace(yes, mode == 1) != *yes,
            Device::Ember { color, .. } => match plain {
                Some(mode @ (RED | GREEN | BLUE)) => replace(color, mode) != *color,
                _ => false,
            },
            Device::Glass { filter, .. } => match plain {
                Some(mode @ 1..WHITE) => replace(filter, mode) != *filter,
                _ => false,
            },
            _ => false,
        });
    }

    /// Положение постройки, каким его пишут в схему. `-1` — её не крутят.
    pub(super) fn dir_of(&self, i: usize) -> i64 {
        let building = &self.buildings[i];
        match self.display(building.cell) {
            Some(screen) => pack_screen(screen.dots, screen.color, screen.abc).0,
            None if building.turns() => self.beams.placed()[i].dir.into(),
            None => -1,
        }
    }

    /// Чего не хватает огонькам: без огня схема мертва, а почему — не видно.
    pub(super) fn fuel_tip(&self, ghost: &Ghost) -> Option<&'static str> {
        let (mut is_dark, mut is_sunny, mut by_day) = (false, false, false);
        let spots = ghost.cells.iter();
        for i in spots.filter_map(|spot| self.building_at(spot.cell)) {
            let placed = &self.beams.placed()[i];
            match (&self.buildings[i].work, placed.device) {
                // Датчик «ДЕНЬ»: луч нужен только днём, а днём он от солнца.
                (Work::Sensor(_), _) => by_day |= placed.dir == 0,
                (_, Device::Ember { on: false, .. }) => is_dark = true,
                (Work::Ember(ember), _) => is_sunny |= ember.coal <= 0 && ember.left <= 0.0,
                _ => {}
            }
        }
        if is_dark {
            Some("Огонёк не горит — схема ждёт. Возьми уголь в лапу и нажми E у огонька")
        } else if is_sunny && !by_day {
            Some("Огонёк горит от солнца. На ночь и под крышей дай ему уголь: уголь в лапу и E")
        } else {
            None
        }
    }
}
