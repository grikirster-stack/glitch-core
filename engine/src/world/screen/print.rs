//! Светопечать на табло. Две вспышки задают строку и столбец в азбуке.
//! У каждой клетки свой приёмник, цвет всей группы читается один раз за такт.

use super::{Display, GameWorld, ScreenOp};
use crate::{
    beams::{Device, Printer, WHITE},
    catalog::balance::LOGIC_HZ,
    worldgen::Cell,
};

/// Первая вспышка ждёт вторую пять секунд. Знак выбираем, когда луч погас.
const FLASH_WAIT: i64 = 5 * LOGIC_HZ as i64;

#[derive(Default)]
struct Change {
    clear: bool,
    letter: Option<usize>,
}

impl Printer {
    fn receive(&mut self, tick: i64, light: u8, top: bool) -> Change {
        let mut change = Change::default();
        if !self.primed {
            if self.rebuilt {
                // Горящий при загрузке луч не должен ни писать, ни стирать.
                self.primed = true;
                self.hold = light != 0;
                self.top_was = top;
            }
            return change;
        }
        if top && !self.top_was {
            self.first = 0;
            change.clear = true;
        }
        self.top_was = top;
        if light != 0 {
            self.acc |= light;
            return change;
        }
        if self.acc != 0 {
            if !self.hold {
                if self.first == 0 {
                    self.first = self.acc;
                    self.until = tick + FLASH_WAIT;
                } else {
                    change.letter = Some(usize::from((self.first - 1) * 7 + self.acc - 1));
                    self.first = 0;
                }
            }
            self.acc = 0;
            self.hold = false;
        }
        // Вторая вспышка могла начаться вовремя и закончиться позже срока.
        if self.first != 0 && tick >= self.until {
            self.first = 0;
        }
        change
    }
}

impl GameWorld {
    /// Цвет первой вспышки в памяти этой клетки. Пока табло соединено, работает голова.
    pub fn screen_first(&self, cell: Cell) -> u8 {
        let Some(i) = self.screen_index(cell) else {
            return 0;
        };
        match self.beams.placed()[i].device {
            Device::Screen(p) => p.first,
            _ => 0,
        }
    }

    /// Подчёркивание на месте следующего знака. У полной строки — под последним.
    pub fn screen_bar(&self, cell: Cell) -> u8 {
        let Some(i) = self.screen_index(cell) else {
            return 0;
        };
        self.screen_wall().bar(self, i)
    }

    pub(in crate::world) fn print_screens(&mut self, tick: i64) {
        let wall = self.screen_wall();
        for (&(x, y), &i) in &wall.at {
            if wall.at.contains_key(&(x - 1, y)) || wall.at.contains_key(&(x, y - 1)) {
                continue;
            }
            let Device::Screen(mut p) = self.beams.placed()[i].device else {
                continue;
            };
            let cell = self.buildings[i].cell;
            let (group, _) = wall.group(self, i);
            if group[0] != i {
                continue;
            }
            let (mut light, mut top) = (0, false);
            for &n in &group {
                if let Device::Screen(other) = self.beams.placed()[n].device {
                    light |= other.light.last & WHITE;
                    top |= other.top.last != 0;
                }
            }
            let change = p.receive(tick, light, top);
            if change.clear {
                self.edit_screen(cell, ScreenOp::Clear(true));
            }
            if let Some(key) = change.letter {
                self.print_letter(&group, key);
                self.tame_screen(i);
            }
            self.beams.tune(i, |device| {
                *device = Device::Screen(p);
                false
            });
        }
    }

    fn print_letter(&mut self, group: &[usize], key: usize) {
        let head = self.display_at_index(group[0]);
        let Some(ch) = Display::TABLES[usize::from(head.abc)].chars().nth(key) else {
            return;
        };
        let glyph = Display::glyph(Display::index_of(ch).unwrap());
        let at = head.cursor.min(group.len() - 1);
        if head.cursor >= group.len() {
            // Едут только точки. Цвет остаётся у самой матрицы.
            for pair in group.windows(2) {
                let dots = self.display_at_index(pair[1]).dots;
                self.change_screen(pair[0], |s| s.dots = dots);
            }
        }
        self.change_screen(group[at], |s| s.dots = glyph);
        self.change_screen(group[0], |s| s.cursor = at + 1);
    }
}
