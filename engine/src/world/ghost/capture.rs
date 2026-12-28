//! «Запомнить мою схему» (`GhostPlan.capture`): блоки логики вокруг котика становятся страницей тетради — где стоят,
//! как настроены и куда светят.

use super::super::{GameWorld, Work};
use crate::{
    beams::Device,
    catalog::{
        balance::{BLINK_TICKS, COUNTER_BASES, DELAY_TICKS, LOGIC_HZ},
        Item, Machine as Kind, Tile,
    },
    paws::inside,
    scheme::{
        auto_line, is_logic, pack_neuron, pack_screen, Part, Ray, Scheme, AUTO_STEPS, CELLS, NOTES,
        RAYS, SENSES,
    },
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Сколько клеток запоминаем в стороны, вверх и вниз.
const WIDE: i32 = 12;
const UP: i32 = 10;
const DOWN: i32 = 2;

impl GameWorld {
    /// Схема вокруг этой клетки, ещё без названия. `None` — блоков логики рядом нет.
    pub fn capture_scheme(&self, around: Cell, by: &str) -> Option<Scheme> {
        let rows = around.y - UP..=around.y + DOWN;
        let columns = around.x - WIDE..=around.x + WIDE;
        let cells = rows.flat_map(|y| columns.clone().map(move |x| Cell { x, y }));
        let cells = cells.filter(|cell| inside((cell.x, cell.y)));
        let parts = cells.filter_map(|cell| self.part_at(cell));
        let mut parts: Vec<Part> = parts.take(CELLS).collect();
        let left = parts.iter().map(|part| part.x).min()?;
        let right = parts.iter().map(|part| part.x).max()?;
        let top = parts.iter().map(|part| part.y).min()?;
        let low = parts.iter().map(|part| part.y).max()?;
        for part in &mut parts {
            (part.x, part.y) = (part.x - left, part.y - top);
        }
        // Луч, что начинается в схеме и уходит из неё, рисуем до её края.
        let rays = self.beams.segments().iter().filter_map(|segment| {
            let ([x, y], [to_x, to_y]) = (segment.from, segment.to);
            let starts = (left..=right).contains(&x) && (top..=low).contains(&y);
            let to = (to_x.clamp(left, right), to_y.clamp(top, low));
            (starts && to != (x, y)).then(|| Ray {
                from: (x - left, y - top),
                to: (to.0 - left, to.1 - top),
                color: segment.color & 7,
            })
        });
        Some(Scheme {
            title: String::new(),
            line: auto_line(by, parts.len()),
            beams: rays.take(RAYS).collect(),
            parts,
            steps: AUTO_STEPS.map(String::from).into(),
            by: by.into(),
        })
    }

    /// Блок схемы в клетке мира.
    fn part_at(&self, cell: Cell) -> Option<Part> {
        let Cell { x, y } = cell;
        let plain = |item| Part {
            x,
            y,
            item,
            tag: String::new(),
            dir: -1,
            mode: -1,
        };
        let logic = self.building_at(cell);
        let logic = logic.filter(|&i| is_logic(self.buildings[i].kind));
        let Some(i) = logic else {
            let is_door = Tile(self.cells.tile(x, y)).is_beam_door();
            return is_door.then(|| plain(Item::LIGHT_DOOR));
        };
        Some(Part {
            tag: self.tag_of(i),
            dir: self.dir_of(i),
            mode: self.mode_of(i),
            ..plain(self.buildings[i].kind.item()?)
        })
    }

    /// Подпись клетки: режим заслонки, нота, секунды, режим датчика (`label_of`).
    fn tag_of(&self, i: usize) -> String {
        let placed = &self.beams.placed()[i];
        let dir = usize::from(placed.dir);
        let seconds = |ticks: i32| {
            let seconds = f64::from(ticks) / f64::from(LOGIC_HZ);
            format!("{seconds:.1} с").replace('.', ",")
        };
        match (self.buildings[i].kind, placed.device) {
            (_, Device::Shutter { yes: true, .. }) => "ДА".into(),
            (_, Device::Shutter { .. }) => "НЕ".into(),
            (_, Device::Mirror { split: true }) => "×2".into(),
            (_, Device::Neuron { threshold, .. }) => format!("≥{threshold}"),
            (Kind::Piano, _) => NOTES[dir % NOTES.len()].into(),
            (Kind::Sensor, _) => SENSES[dir % SENSES.len()].into(),
            (Kind::Delay, _) => seconds(DELAY_TICKS[dir % DELAY_TICKS.len()]),
            (Kind::Blinker, _) => seconds(BLINK_TICKS[dir % BLINK_TICKS.len()]),
            (Kind::Counter, _) => format!("осн. {}", COUNTER_BASES[dir % COUNTER_BASES.len()]),
            _ => String::new(),
        }
    }

    /// Режим постройки, каким его пишут в схему (`mode_of`). `-1` — его нет.
    pub fn mode_of(&self, i: usize) -> i64 {
        let building = &self.buildings[i];
        if let Some(screen) = self.display(building.cell) {
            return pack_screen(screen.dots, screen.color, screen.abc).1;
        }
        if let Work::Console(console) = &building.work {
            return console.tape.starter_number().map_or(-1, |n| n as i64);
        }
        match self.beams.placed()[i].device {
            Device::Shutter { yes, .. } => yes.into(),
            Device::Ember { color, .. } => color.into(),
            Device::Glass { filter, .. } => filter.into(),
            Device::Mirror { split: true } => 1,
            Device::Neuron {
                weights, threshold, ..
            } => pack_neuron(weights, threshold),
            _ => -1,
        }
    }
}
