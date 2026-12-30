//! Запас между чужими часами и своими.

/// Пакеты приходят неровно. Запас кончился — приходится ждать, и от этого он вырастает сам. А если часть
/// его целую секунду лежит без дела, она только задерживает игру, и её снимают.
pub(crate) struct Cushion {
    /// Меньше всего в запасе с начала отсчёта.
    low: usize,
    left: u32,
    /// Сколько лишнего ещё снять и через сколько шагов снять следующее.
    extra: usize,
    wait: u32,
}

impl Default for Cushion {
    fn default() -> Self {
        Self {
            low: usize::MAX,
            left: Self::CALM,
            extra: 0,
            wait: 0,
        }
    }
}

impl Cushion {
    /// Столько шагов следим, что в запасе лишнее, а после нехватки — дольше.
    const CALM: u32 = 60;
    const WARY: u32 = 600;

    /// Запас кончился.
    pub fn starve(&mut self) {
        *self = Self {
            left: Self::WARY,
            ..Self::default()
        };
    }

    /// После шага в запасе осталось столько. Сколько из этого пора снять? Лишнее снимаем по одному раз в `every`
    /// шагов: разом было бы заметно. Ноль — снять сразу всё.
    pub fn spare(&mut self, stock: usize, every: u32) -> usize {
        self.low = self.low.min(stock);
        self.left -= 1;
        if self.left == 0 {
            *self = Self {
                extra: self.low,
                ..Self::default()
            };
        }
        self.wait = self.wait.saturating_sub(1);
        let extra = self.extra.min(stock);
        if extra == 0 || every > 0 && self.wait > 0 {
            return 0;
        }
        let taken = if every == 0 { extra } else { 1 };
        (self.extra, self.wait) = (extra - taken, every);
        self.low = self.low.saturating_sub(taken);
        taken
    }
}
