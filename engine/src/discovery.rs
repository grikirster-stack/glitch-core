//! Открытие цветов луча из HUD._update_discovery. В профиле остаётся только
//! набор цветов. Отсчёт и плашка принадлежат текущему миру.

const ORDER: [u8; 7] = [1, 2, 4, 3, 6, 5, 7];
const CHECK: f64 = 0.5;
const DURATION: f64 = 4.;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Mode {
    Game,
    Workshop,
    /// Номер главы «Первого рейса». Цвета открываются в главе про шесть дуг.
    Flight(i32),
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Discovery {
    /// Бит 1 << c, где c — смесь лучей в одной клетке (1..=7).
    pub seen: u8,
    pub color: u8,
    pub left: f64,
    check: f64,
}

impl Discovery {
    pub fn new(seen: u8) -> Self {
        Self {
            seen,
            ..Self::default()
        }
    }

    pub fn count(&self) -> u32 {
        (self.seen & 0xfe).count_ones()
    }

    pub fn opacity(&self) -> f64 {
        (self.left.min(DURATION - self.left) / 0.3).clamp(0., 1.)
    }

    /// Возвращает цвет только в момент открытия. Пока плашка занята, лучи
    /// не перебираем. Исчезнувший за это время луч не попадает в очередь.
    pub fn step(
        &mut self,
        dt: f64,
        mode: Mode,
        strong: impl IntoIterator<Item = u8>,
    ) -> Option<u8> {
        self.left = (self.left - dt).max(0.);
        self.check -= dt;
        if self.check > 0. {
            return None;
        }
        self.check = CHECK;
        if self.left > CHECK || !matches!(mode, Mode::Game | Mode::Flight(4)) {
            return None;
        }
        let mut present = 0u8;
        for value in strong {
            let color = value & 7;
            if color != 0 {
                present |= 1 << color;
            }
        }
        let fresh = present & !self.seen;
        let color = ORDER.into_iter().find(|&c| fresh & (1 << c) != 0)?;
        self.seen |= 1 << color;
        self.color = color;
        self.left = DURATION;
        Some(color)
    }
}
