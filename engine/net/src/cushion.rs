//! Запас между чужими часами и своими.

/// Пакеты приходят неровно. Запас кончился — приходится ждать, и от этого он вырастает сам. А если лишнее в
/// нём лежит долго, оно только задерживает игру, и его пора догнать.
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
    /// Лишнее снимаем по одному раз в столько шагов, а после нехватки — нескоро.
    const CALM: u32 = 60;
    const WARY: u32 = 600;

    /// Запас кончился.
    pub fn starve(&mut self) {
        (self.low, self.left) = (usize::MAX, Self::WARY);
    }

    /// После шага в запасе осталось столько. Есть ли там лишнее?
    pub fn is_fat(&mut self, stock: usize) -> bool {
        self.low = self.low.min(stock);
        self.left -= 1;
        if self.left > 0 {
            return false;
        }
        let low = self.low;
        *self = Self::default();
        low > 0
    }
}
