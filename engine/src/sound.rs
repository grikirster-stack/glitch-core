//! Звуки игры. Записей нет: сигналы считает код, как в scripts/autoload/sfx.gd.

pub mod mixer;
mod synth;
pub mod tune;

use crate::math::Vec2;
use crate::state::State;
use alloc::vec::Vec;
use core::ops::RangeInclusive;

/// Порядок — из `sfx.gd`: сперва те, что нужны с первой секунды.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Sound {
    Mine,
    Break,
    Place,
    BirdSplash,
    Pickup,
    Craft,
    PlaceMachine,
    Hit,
    Alarm,
    Power,
    Step,
    VentHum,
    TurretZap,
    Swarm,
    DoppelWhisper,
    Siren,
    CatMeow,
    FireworkWhoosh,
    FireworkPop,
    SkiSwish,
    SkiJump,
    SkiLand,
    GondolaGo,
    GondolaBell,
    Coin,
    Fanfare,
    Boing,
    LavaHiss,
    Glass,
    Fuse,
    Blast,
    AtomRumble,
    TrexRoar,
    MixSneeze,
    KnockDing,
    KnockDong,
    KnockDeep,
    KnockPurr,
}

/// Что сыграть.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Cue {
    pub sound: Sound,
    /// Точка мира. Без неё звук слышен одинаково отовсюду.
    pub at: Option<Vec2>,
    /// Громкость в децибелах, ноль — как записано.
    pub volume: f32,
    pub pitch: Pitch,
}

/// Во сколько раз звук выше и быстрее записанного. У отрезка высоту каждый раз берут наугад.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Pitch {
    pub low: f32,
    pub high: f32,
}

impl From<f64> for Pitch {
    fn from(pitch: f64) -> Self {
        (pitch..=pitch).into()
    }
}

impl From<RangeInclusive<f64>> for Pitch {
    fn from(range: RangeInclusive<f64>) -> Self {
        Self {
            low: *range.start() as f32,
            high: *range.end() as f32,
        }
    }
}

impl Sound {
    pub const ALL: [Self; 38] = [
        Self::Mine,
        Self::Break,
        Self::Place,
        Self::BirdSplash,
        Self::Pickup,
        Self::Craft,
        Self::PlaceMachine,
        Self::Hit,
        Self::Alarm,
        Self::Power,
        Self::Step,
        Self::VentHum,
        Self::TurretZap,
        Self::Swarm,
        Self::DoppelWhisper,
        Self::Siren,
        Self::CatMeow,
        Self::FireworkWhoosh,
        Self::FireworkPop,
        Self::SkiSwish,
        Self::SkiJump,
        Self::SkiLand,
        Self::GondolaGo,
        Self::GondolaBell,
        Self::Coin,
        Self::Fanfare,
        Self::Boing,
        Self::LavaHiss,
        Self::Glass,
        Self::Fuse,
        Self::Blast,
        Self::AtomRumble,
        Self::TrexRoar,
        Self::MixSneeze,
        Self::KnockDing,
        Self::KnockDong,
        Self::KnockDeep,
        Self::KnockPurr,
    ];

    /// Отсчётов в секунде.
    pub fn rate(self) -> f64 {
        match self {
            Self::VentHum | Self::AtomRumble | Self::KnockDeep | Self::KnockPurr => synth::RATE_LOW,
            _ => synth::RATE,
        }
    }

    /// Звук играется по кругу: гул вентиляции.
    pub fn is_looped(self) -> bool {
        self == Self::VentHum
    }

    /// Звук — нота мяу-пианино. Промежуток у каждой высоты свой, и аккорд звучит весь.
    pub fn is_tuned(self) -> bool {
        self == Self::CatMeow
    }

    /// Раньше чем через столько миллисекунд звук не повторяют: стая теней не забивает голоса.
    /// У мяу это короче такта логики: пианино с задержкой в один такт поют все.
    pub fn gap(self) -> u64 {
        match self {
            Self::DoppelWhisper => 1500,
            Self::GondolaBell => 400,
            Self::TrexRoar | Self::MixSneeze => 250,
            Self::Fuse => 200,
            Self::AtomRumble => 140,
            Self::Swarm => 120,
            Self::SkiSwish => 110,
            Self::CatMeow | Self::FireworkPop | Self::KnockDing | Self::LavaHiss => 90,
            Self::Boing => 70,
            Self::Blast => 60,
            _ => 0,
        }
    }

    /// Готовый звук, 16 бит на отсчёт.
    pub fn samples(self) -> Vec<i16> {
        // Перевод в целые не округляет, а отбрасывает дробь, как `AudioStreamWAV`.
        let signal = synth::synth(self).into_iter();
        signal.map(|value| (value * 32_768.0) as i16).collect()
    }
}
