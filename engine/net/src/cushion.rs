//! Запас между чужими часами и своими.

/// Пакеты приходят неровно. Запас кончился — приходится ждать, и от этого он вырастает сам. А если часть
/// его целую секунду лежит без дела, она только задерживает игру.
pub(crate) struct Cushion {
    /// Меньше всего в запасе с начала отсчёта.
    low: usize,
    left: u32,
}

impl Default for Cushion {
    fn default() -> Self {
        Self {
            low: usize::MAX,
            left: Self::CALM,
        }
    }
}

impl Cushion {
    /// Столько шагов следим, что в запасе лишнее, а после нехватки — дольше.
    const CALM: u32 = 60;
    const WARY: u32 = 600;

    /// Запас кончился.
    pub fn starve(&mut self) {
        (self.low, self.left) = (usize::MAX, Self::WARY);
    }

    /// После шага в запасе осталось столько. Сколько из этого пора снять?
    pub fn spare(&mut self, stock: usize) -> usize {
        self.low = self.low.min(stock);
        self.left -= 1;
        if self.left > 0 {
            return 0;
        }
        let spare = self.low;
        *self = Self::default();
        spare
    }
}
