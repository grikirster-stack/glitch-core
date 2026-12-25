//! Пульт световой почты. Координаты отсчитываются от левого верхнего угла.

use core::iter;

pub type Cell = (i8, i8);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Layout {
    Beam,
    Short,
    Return,
}

impl Layout {
    /// Порядок зеркал совпадает с кнопками пульта и битами маски.
    pub const fn mirrors(self) -> [Cell; 4] {
        match self {
            Self::Beam => [(2, 3), (2, 5), (5, 5), (5, 1)],
            Self::Short => [(2, 3), (2, 1), (5, 1), (5, 2)],
            Self::Return => [(1, 3), (1, 1), (4, 1), (4, 4)],
        }
    }

    pub const fn outlet(self) -> Cell {
        (7, self.mirrors()[3].1)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Panel {
    pub layout: Layout,
    /// Четыре младших бита задают наклоны зеркал.
    pub mask: u8,
    /// После промаха клиент показывает подсказку на языке игрока.
    pub missed: bool,
}

impl Panel {
    pub const fn new(layout: Layout) -> Self {
        Self {
            layout,
            mask: 0,
            missed: false,
        }
    }

    /// Путь от источника до границы, включая повторные посещения клеток.
    /// Как в FlightInstrument.trace, после источника допускается до 50 шагов.
    pub fn trace(self) -> impl Iterator<Item = Cell> {
        let mirrors = self.layout.mirrors();
        let (mut dx, mut dy) = (1, 0);
        iter::successors(Some((0, 3)), move |&(x, y)| {
            let next = (x + dx, y + dy);
            if !(0..8).contains(&next.0) || !(0..7).contains(&next.1) {
                return None;
            }
            if let Some(i) = mirrors.iter().position(|&cell| cell == next) {
                // Отражение относительно одной из двух диагоналей клетки.
                (dx, dy) = if self.mask & (1 << i) != 0 {
                    (dy, dx)
                } else {
                    (-dy, -dx)
                };
            }
            Some(next)
        })
        .take(51)
    }

    /// Кнопки 0–3 поворачивают зеркало. Только кнопка 4 может дать победу.
    /// Неизвестная кнопка оставляет пульт и подсказку как есть.
    pub fn operate(&mut self, button: i32) -> bool {
        match button {
            0..=3 => {
                self.mask ^= 1 << button;
                self.missed = false;
                false
            }
            4 => {
                let solved = self.trace().last() == Some(self.layout.outlet());
                self.missed = !solved;
                solved
            }
            _ => false,
        }
    }
}
