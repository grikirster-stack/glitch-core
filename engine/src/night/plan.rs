//! Сколько угрозы положено ночи и из каких теней она состоит. Чем больше построено, тем труднее.

use crate::catalog::balance::*;
use crate::state::State;
use alloc::{collections::VecDeque, vec::Vec};

/// Вид тени.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Shadow {
    /// Идёт на героя и боится света.
    Echo,
    /// Летучая стая, её тянет к работающим машинам.
    Swarm,
    /// К свету равнодушна, гасит топки.
    Shade,
    /// Роет породу прямо к герою.
    Burrower,
    /// Копия героя, замирает под его взглядом.
    Doppel,
}
use Shadow::*;

impl Shadow {
    /// В порядке таблицы [`PHANTOMS`].
    pub const ALL: [Self; 5] = [Echo, Swarm, Shade, Burrower, Doppel];

    pub fn id(self) -> &'static str {
        PHANTOMS[self as usize].0
    }

    pub fn from_id(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|kind| kind.id() == id)
    }

    pub fn spec(self) -> &'static PhantomsRow {
        &PHANTOMS[self as usize].1
    }

    /// Ищет героя сквозь свет, пока не увидит. Выходит только там, откуда есть дорога.
    pub fn seeks(self) -> bool {
        matches!(self, Echo | Burrower)
    }
}

/// От чего зависит трудность ночи.
#[derive(Clone, Copy, Debug, Default)]
pub struct Tonight {
    /// Номер смены.
    pub day: i32,
    /// Герои удерживают сигнал релея.
    pub relay: bool,
    /// Сигнал уже ушёл, дальше бесконечная игра.
    pub signal_sent: bool,
    /// Идёт глава кампании.
    pub mission: bool,
    /// У двойника есть имя: с тенями он больше не ходит.
    pub twin_named: bool,
    pub players: i32,
    pub burning: i32,
    /// Маяки под лучом.
    pub lit_pharos: i32,
    pub accumulators: i32,
    /// У базы лежит топливо, которое положил игрок.
    pub fuel: bool,
}

impl Tonight {
    /// Уровень угрозы T.
    pub fn level(&self) -> f64 {
        let day_cap = if self.signal_sent && !self.mission {
            THREAT_DAY_CAP_POST_RELAY
        } else {
            THREAT_DAY_CAP
        };
        f64::from(self.day.min(day_cap))
            + THREAT_PER_BURNER * f64::from(self.burning)
            + THREAT_PER_PHAROS * f64::from(self.lit_pharos)
            + THREAT_PER_ACCUM * f64::from(self.accumulators)
            + if self.relay { THREAT_RELAY } else { 0. }
    }

    /// Выходит ли этот вид в такую ночь.
    pub fn is_open(&self, kind: Shadow, night: i32) -> bool {
        let from = kind.spec().from_night;
        match kind {
            Echo => true,
            Doppel if self.twin_named => false,
            _ if is_quiet(night, self.relay) => false,
            Doppel => !self.mission && (self.relay || night >= from),
            // Две горелки нужны для жёлтого луча, стая не должна прийти раньше ответа на неё.
            Swarm => self.burning >= SWARM_BURNERS,
            Shade => self.accumulators > 0 || self.fuel,
            Burrower => night >= from,
        }
    }

    /// Состав на столько очков: по кругу эхо, открытые дорогие виды, снова эхо.
    /// doppels — двойники, которые уже в мире.
    pub fn roster(&self, points: f64, night: i32, doppels: usize) -> VecDeque<Shadow> {
        let mut round: Vec<Shadow> = [Doppel, Burrower, Shade, Swarm]
            .into_iter()
            .filter(|&kind| self.is_open(kind, night))
            .collect();
        round.insert(0, Echo);
        round.push(Echo);
        let (mut out, mut left) = (VecDeque::new(), points);
        while left >= Echo.spec().cost {
            let before = out.len();
            for &kind in &round {
                let spec = kind.spec();
                let taken = out.iter().filter(|&&other| other == kind).count();
                let taken = taken + if kind == Doppel { doppels } else { 0 };
                let full = spec.max.is_some_and(|max| taken as i32 >= max);
                if spec.cost <= left && !full {
                    out.push_back(kind);
                    left -= spec.cost;
                }
            }
            if out.len() == before {
                break;
            }
        }
        out
    }
}

/// Первые ночи тихие, если не держать сигнал.
pub fn is_quiet(night: i32, relay: bool) -> bool {
    night <= QUIET_NIGHTS && !relay
}

/// Очков на ночь при уровне угрозы level.
pub fn budget(level: f64, players: i32, night: i32, relay: bool) -> f64 {
    let points = NIGHT_BUDGET_BASE + NIGHT_BUDGET_PER_T * level;
    let points = if is_quiet(night, relay) {
        points.min(QUIET_BUDGET_CAP)
    } else {
        points
    };
    points * team_factor(players)
}

/// Во сколько раз больше очков у команды.
pub(super) fn team_factor(players: i32) -> f64 {
    1. + MP_BUDGET_PER_PLAYER * extra_players(players)
}

/// Сколько теней бывает в мире сразу, стая считается за одну.
pub fn crowd_limit(level: f64, players: i32, night: i32, relay: bool) -> i32 {
    let limit = if relay {
        RELAY_HOLD_CAP
    } else if is_quiet(night, relay) {
        QUIET_ALIVE_CAP
    } else {
        (CAP_BASE + level as i32).min(CAP_MAX)
    };
    if players <= 1 {
        return limit;
    }
    (limit + MP_CAP_PER_PLAYER * extra_players(players) as i32).min(MAX_PHANTOMS)
}

/// Секунд между появлениями.
pub fn interval(level: f64, players: i32) -> f64 {
    let pause = SPAWN_INTERVAL_MAX - SPAWN_INTERVAL_PER_T * level;
    if players <= 1 {
        return pause.clamp(SPAWN_INTERVAL_MIN, SPAWN_INTERVAL_MAX);
    }
    let pause = pause / (1. + MP_INTERVAL_PER_PLAYER * extra_players(players));
    pause.clamp(MP_SPAWN_INTERVAL_MIN, SPAWN_INTERVAL_MAX)
}

/// Игроки сверх первого, которых учитывает трудность.
fn extra_players(players: i32) -> f64 {
    f64::from(players.clamp(1, MP_SCALE_PLAYERS) - 1)
}
