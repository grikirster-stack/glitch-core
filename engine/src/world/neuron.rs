//! Окно нейрона. Веса и ответ живут на луче, счётчики — в записи постройки.

use super::GameWorld;
use crate::{
    beams::{self, Device},
    state::State,
    worldgen::Cell,
};
use alloc::{format, string::String};

/// Кнопки NeuronPanel. Для веса и порога задаём шаг (−1 или +1).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum NeuronOp {
    /// Номер грани и прибавка к весу.
    Weight(usize, i32),
    Threshold(i32),
    /// Должен ли гореть выход.
    Teach(bool),
    Reset,
}

/// Снимок для окна. Сумма уже видна по входам прошлого прохода лучей,
/// а ответ может ещё ждать следующего такта логики.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Neuron {
    pub dir: usize,
    pub weights: [i32; 4],
    pub threshold: i32,
    /// По биту на каждую горящую грань, кроме выходной.
    pub lit: u8,
    pub total: i32,
    pub firing: bool,
    pub lessons: i64,
    pub mistakes: i64,
}

impl Neuron {
    pub const SIDE_NAME: [&'static str; 4] = ["справа", "снизу", "слева", "сверху"];

    /// В том же порядке и подписи в окне, и перечисление входов в ответе на урок.
    pub fn input_sides(&self) -> [usize; 3] {
        [2, 3, 1].map(|step| (self.dir + step) % 4)
    }

    pub fn input_lit(&self, side: usize) -> bool {
        side < 4 && self.lit & (1 << side) != 0
    }

    fn shift_weight(&mut self, side: usize, delta: i32) {
        let w = &mut self.weights[side];
        *w = w.saturating_add(delta).clamp(-5, 5);
    }

    fn shift_threshold(&mut self, delta: i32) {
        self.threshold = self.threshold.saturating_add(delta).clamp(-5, 9);
    }

    fn teach(&mut self, target: bool) -> String {
        self.lessons = self.lessons.saturating_add(1);
        if self.firing == target {
            let answer = if target {
                "горит"
            } else {
                "не горит"
            };
            return format!("Верно! Нейрон и так {answer} — веса не меняются.");
        }
        self.mistakes = self.mistakes.saturating_add(1);
        let step = if target { 1 } else { -1 };
        let mut lit = String::new();
        for side in self.input_sides() {
            if self.input_lit(side) {
                self.shift_weight(side, step);
                if !lit.is_empty() {
                    lit.push_str(", ");
                }
                lit.push_str(Self::SIDE_NAME[side]);
            }
        }
        self.shift_threshold(-step);
        let t = self.threshold;
        if lit.is_empty() {
            let shift = if target { "ниже" } else { "выше" };
            format!("Ошибка! Входы тёмные — веса не трогаем, порог {shift} до {t}.")
        } else {
            let (w, p) = if target { ("+", "−") } else { ("−", "+") };
            format!("Ошибка! Горящим входам ({lit}) вес {w}1, порог {p}1 → {t}.")
        }
    }
}

impl GameWorld {
    pub fn neuron(&self, cell: Cell) -> Option<Neuron> {
        self.neuron_at(self.building_at(cell)?)
    }

    fn neuron_at(&self, i: usize) -> Option<Neuron> {
        let placed = self.beams.placed().get(i)?;
        let Device::Neuron {
            weights,
            threshold,
            firing,
            sides,
        } = placed.device
        else {
            return None;
        };
        let dir = usize::from(placed.dir & 3);
        let lit = beams::neuron_inputs(dir, sides.last);
        let weights = weights.map(i32::from);
        let record = &self.buildings[i].record;
        Some(Neuron {
            dir,
            weights,
            threshold: i32::from(threshold),
            lit,
            total: beams::neuron_sum(weights, lit),
            firing,
            lessons: record.int("lessons", 0).max(0),
            mistakes: record.int("mistakes", 0).max(0),
        })
    }

    /// Нет нейрона — закрыть окно. Пустая строка оставляет прошлую заметку на месте.
    pub fn adjust_neuron(&mut self, cell: Cell, op: NeuronOp) -> Option<String> {
        let i = self.building_at(cell)?;
        let mut n = self.neuron_at(i)?;
        let note = match op {
            NeuronOp::Weight(side, delta) => {
                if side >= 4 {
                    return Some(String::new());
                }
                n.shift_weight(side, delta);
                String::new()
            }
            NeuronOp::Threshold(delta) => {
                n.shift_threshold(delta);
                String::new()
            }
            NeuronOp::Teach(target) => {
                // Перед уроком Neuron.teach уточняет ответ, даже если этот же
                // урок тут же вернёт выход в прежнее состояние.
                n.firing = n.total >= n.threshold;
                n.teach(target)
            }
            NeuronOp::Reset => {
                n.weights = [0; 4];
                n.threshold = 1;
                n.lessons = 0;
                n.mistakes = 0;
                format!("Нейрон забыл всё: веса 0, порог {}.", n.threshold)
            }
        };
        if matches!(op, NeuronOp::Teach(_) | NeuronOp::Reset) {
            let record = &mut self.buildings[i].record;
            record.set("lessons", n.lessons);
            record.set("mistakes", n.mistakes);
        }
        self.beams.tune(i, |device| {
            let Device::Neuron {
                weights,
                threshold,
                firing,
                ..
            } = device
            else {
                return false;
            };
            *weights = n.weights.map(|w| w as i8);
            *threshold = n.threshold as i8;
            let next = beams::neuron_sum(n.weights, n.lit) >= n.threshold;
            let changed = *firing != n.firing || n.firing != next;
            *firing = next;
            changed
        });
        Some(note)
    }
}
