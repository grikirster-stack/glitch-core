//! Время мира (`Game.advance_clock`, `clock_step`, `daylight`).

use crate::catalog::balance::{
    COLLECTOR_MIN_DAYLIGHT, DAY_LENGTH, DUSK_START, NIGHT_END, NIGHT_START, PLAY_CYCLE, PLAY_DAY,
    PLAY_DUSK, PLAY_LIGHT, PLAY_NIGHT,
};
use crate::state::State;

/// Один шаг симуляции, секунды.
pub const STEP: f64 = 1.0 / 60.0;

/// Как идут часы.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Pace {
    /// День, сумерки и ночь — каждый своей длины.
    #[default]
    Game,
    /// Глава кампании: сутки идут ровно, а солнце, когда нужно, держит она сама.
    Story,
    /// Мастерская: сутки идут ровно.
    Workshop,
    /// Кнопка мастерской остановила часы на выбранном времени суток.
    Stopped(FixedTime),
}

/// Три положения кнопки после «идёт само» (`Creative.CLOCK_TIMES`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum FixedTime {
    Morning,
    Day,
    Night,
}

impl Pace {
    /// В файле отдельно лежат положение кнопки и фактическое время суток.
    /// При загрузке одно по другому не восстанавливаем (`Game.load_state`).
    pub fn from_file(creative: bool, mode: i64) -> Self {
        if !creative {
            return Self::Game;
        }
        match mode {
            ..=0 => Self::Workshop,
            1 => Self::Stopped(FixedTime::Morning),
            2 => Self::Stopped(FixedTime::Day),
            _ => Self::Stopped(FixedTime::Night),
        }
    }

    /// Время мастерской, идёт оно или стоит.
    pub fn is_workshop(self) -> bool {
        matches!(self, Self::Workshop | Self::Stopped(_))
    }

    pub fn clock_mode(self) -> i64 {
        match self {
            Self::Game | Self::Story | Self::Workshop => 0,
            Self::Stopped(FixedTime::Morning) => 1,
            Self::Stopped(FixedTime::Day) => 2,
            Self::Stopped(FixedTime::Night) => 3,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Clock {
    /// Доля суток.
    pub time: f64,
    pub day: i64,
    /// Секунды с начала игры. По ним растут деревья и тикает логика на лучах.
    pub seconds: f64,
    pub pace: Pace,
    /// Солнце здесь стоит на этом месте: у звезды бывает и вечный день, и вечная ночь. Сами часы идут — дома
    /// время не ждёт.
    pub held: Option<f64>,
    /// Во сколько раз сутки длиннее обычных. Это решает файл мира (`WorldPack.day_length`).
    pub length: f64,
}

impl Default for Clock {
    fn default() -> Self {
        Self {
            time: 0.,
            day: 0,
            seconds: 0.,
            pace: Pace::default(),
            held: None,
            length: 1.,
        }
    }
}

fn lerp(from: f64, to: f64, k: f64) -> f64 {
    from + (to - from) * k
}

fn share(from: f64, to: f64, value: f64) -> f64 {
    (value - from) / (to - from)
}

/// `fposmod(value, 1.0)`.
fn turn(value: f64) -> f64 {
    let rest = value % 1.0;
    if rest < 0.0 {
        rest + 1.0
    } else {
        rest
    }
}

impl Clock {
    /// Где сейчас солнце: доля суток, как и [`Clock::time`].
    pub fn sun(&self) -> f64 {
        self.held.unwrap_or(self.time)
    }

    /// Сменить свет в мастерской без рассвета, наград и пересчёта дня.
    /// При запуске часы идут с той же отметки (`Game.set_clock`).
    pub fn set_clock(&mut self, mode: i64) {
        self.pace = match self.pace {
            Pace::Story => Pace::Story,
            pace => Pace::from_file(pace.is_workshop(), mode),
        };
        if let Pace::Stopped(when) = self.pace {
            self.time = match when {
                FixedTime::Morning => 0.10,
                FixedTime::Day => 0.42,
                FixedTime::Night => 0.85,
            };
        }
    }

    /// Кнопка времени. В обычной игре она ничего не делает.
    pub fn cycle_clock(&mut self) -> bool {
        if !self.pace.is_workshop() {
            return false;
        }
        self.set_clock((self.pace.clock_mode() + 1) % 4);
        true
    }

    pub fn is_night(&self) -> bool {
        let sun = self.sun();
        sun >= NIGHT_START || sun < NIGHT_END
    }

    /// Какая доля ночи прошла. `None` — день.
    pub fn night_share(&self) -> Option<f64> {
        let night = 1.0 - NIGHT_START + NIGHT_END;
        self.is_night()
            .then(|| turn(self.sun() - NIGHT_START) / night)
    }

    /// Вот-вот стемнеет: вентиляции уже курятся.
    pub fn is_dusk(&self) -> bool {
        (DUSK_START..NIGHT_START).contains(&self.sun())
    }

    /// Сколько секунд длятся сутки (`Game.cycle_seconds`).
    pub fn cycle(&self) -> f64 {
        let usual = match self.pace {
            Pace::Game => PLAY_CYCLE,
            _ => DAY_LENGTH,
        };
        usual * self.length
    }

    /// Сколько секунд осталось до ночи (`Game.seconds_to_night`).
    pub fn until_night(&self) -> f64 {
        match self.pace {
            Pace::Game => (PLAY_LIGHT - elapsed(self.time)) * self.length,
            _ => (NIGHT_START - self.time) * self.cycle(),
        }
    }

    /// Сколько секунд осталось до рассвета (`Game.seconds_to_dawn`).
    pub fn until_dawn(&self) -> f64 {
        match self.pace {
            Pace::Game => (PLAY_CYCLE - elapsed(self.time)) * self.length,
            _ => turn(NIGHT_END - self.time) * self.cycle(),
        }
    }

    /// Днём светят коллекторы и горят без угля огоньки.
    pub fn is_sunny(&self) -> bool {
        self.daylight() >= COLLECTOR_MIN_DAYLIGHT
    }

    /// Сколько света даёт небо: 0 — глубокая ночь, 1 — полдень.
    pub fn daylight(&self) -> f64 {
        const SOLAR: f64 = COLLECTOR_MIN_DAYLIGHT;
        let t = self.sun();
        if t < NIGHT_END {
            lerp(0.0, 0.55, t / NIGHT_END)
        } else if t < 0.30 {
            lerp(0.55, 1.0, (t - NIGHT_END) / (0.30 - NIGHT_END))
        } else if t < 0.55 {
            lerp(1.0, 0.72, (t - 0.30) / 0.25)
        } else if t < NIGHT_START {
            lerp(0.72, SOLAR, (t - 0.55) / (NIGHT_START - 0.55))
        } else {
            lerp(SOLAR, 0.0, (t - NIGHT_START) / (1.0 - NIGHT_START))
        }
    }

    /// Прошёл один шаг. `true` — наступил рассвет.
    pub fn step(&mut self) -> bool {
        self.seconds += STEP;
        let step = STEP / self.length;
        let shift = match self.pace {
            Pace::Game => turn(phase(elapsed(self.time) + step) - self.time),
            Pace::Story | Pace::Workshop => step / DAY_LENGTH,
            Pace::Stopped(_) => return false,
        };
        let before = self.time;
        self.time = (before + shift) % 1.0;
        let (day, night) = (NIGHT_END..NIGHT_START, NIGHT_START..1.0);
        let dawn = before < NIGHT_END && self.time >= NIGHT_END
            || night.contains(&before) && day.contains(&self.time);
        self.day += i64::from(dawn);
        dawn
    }
}

/// Сколько секунд прошло с рассвета (`Game.play_elapsed`).
pub(super) fn elapsed(t: f64) -> f64 {
    if !(NIGHT_END..NIGHT_START).contains(&t) {
        PLAY_LIGHT + PLAY_NIGHT * turn(t - NIGHT_START) / (1.0 - NIGHT_START + NIGHT_END)
    } else if t >= DUSK_START {
        PLAY_DAY + PLAY_DUSK * share(DUSK_START, NIGHT_START, t)
    } else {
        PLAY_DAY * share(NIGHT_END, DUSK_START, t)
    }
}

/// Доля суток через столько секунд после рассвета (`Game.play_phase`).
fn phase(seconds: f64) -> f64 {
    let t = seconds % PLAY_CYCLE;
    if t < PLAY_DAY {
        lerp(NIGHT_END, DUSK_START, t / PLAY_DAY)
    } else if t < PLAY_LIGHT {
        lerp(DUSK_START, NIGHT_START, (t - PLAY_DAY) / PLAY_DUSK)
    } else {
        turn(lerp(
            NIGHT_START,
            1.0 + NIGHT_END,
            (t - PLAY_LIGHT) / PLAY_NIGHT,
        ))
    }
}
