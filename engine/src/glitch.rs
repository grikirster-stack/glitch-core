//! Короткие помехи при угрозе по scripts/ui/glitch_fx.gd.
//! Паузы событий идут по реальному времени. Сила и смена узора — по шагам кадра.
//! Состояние принадлежит местному экрану и не попадает в снимок мира.

use crate::{art::pal, catalog::Rgba, math::Vec2, rng::Rng};

const STEP: f64 = 0.08;
const MARGIN: f32 = 48.;
pub const DANGER: Rgba = Rgba::hex(0xf0306aff);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Kind {
    RelayStart,
    RelaySignal,
    DoppelReveal,
    DoppelStrike,
    Brownout,
    Vent,
}

impl Kind {
    pub const ALL: [Kind; 6] = [
        Self::RelayStart,
        Self::RelaySignal,
        Self::DoppelReveal,
        Self::DoppelStrike,
        Self::Brownout,
        Self::Vent,
    ];

    pub fn id(self) -> &'static str {
        [
            "relay_start",
            "relay_signal",
            "doppel_reveal",
            "doppel_strike",
            "brownout",
            "vent",
        ][self as usize]
    }

    fn priority(self) -> u8 {
        [3, 1, 5, 4, 2, 0][self as usize]
    }

    fn duration(self) -> f64 {
        [0.45, 0.3, 0.4, 0.3, 0.35, 0.25][self as usize]
    }

    fn cooldown(self) -> f64 {
        [1., 2., 1., 1., 2., 3.][self as usize]
    }

    fn radius(self) -> f32 {
        [64., 40., 72., 48., 0., 24.][self as usize]
    }
}

/// Преобразование из мира на холст Godot до уменьшения под пиксельный кадр.
#[derive(Clone, Copy, Debug)]
pub struct View {
    pub size: Vec2,
    pub origin: Vec2,
    pub zoom: f32,
}

impl View {
    fn point(self, at: Vec2) -> Vec2 {
        at * f64::from(self.zoom) + self.origin
    }

    fn contains(self, at: Vec2) -> bool {
        let p = self.point(at);
        (-MARGIN..self.size.x + MARGIN).contains(&p.x)
            && (-MARGIN..self.size.y + MARGIN).contains(&p.y)
    }
}

/// Все параметры одного кадра. Повторный рисунок не меняет узор.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Frame {
    pub kind: Kind,
    pub calm: bool,
    pub strength: f32,
    pub seed: u32,
    pub blocks: f32,
    pub tear: f32,
    pub px: f32,
    pub center: Vec2,
    pub radius: f32,
}

impl Frame {
    pub fn alpha(self) -> f32 {
        0.14 * self.strength
    }

    pub fn tint(self) -> Rgba {
        if self.kind == Kind::RelayStart {
            pal::BIO
        } else {
            DANGER
        }
    }
}

struct Active {
    kind: Kind,
    at: Vec2,
    left: f64,
    calm: bool,
    seed: u32,
    step: f64,
}

pub struct Glitch {
    active: Option<Active>,
    // В Godot PackedFloat32Array. Граничный момент сравнивается с часами f64.
    next: [f32; Kind::ALL.len()],
    rng: Rng,
}

impl Glitch {
    pub fn new(seed: u64) -> Self {
        Self {
            active: None,
            next: [0.; Kind::ALL.len()],
            rng: Rng::new(seed as i64),
        }
    }

    /// Отказ не тратит ни паузу события, ни случайное число. В спокойном режиме
    /// только запуск ядра и первое раскрытие двойника дают ровную вспышку.
    pub fn fire(&mut self, kind: Kind, at: Vec2, now: f64, calm: bool, view: View) -> bool {
        if now < f64::from(self.next[kind as usize])
            || self
                .active
                .as_ref()
                .is_some_and(|a| a.kind.priority() > kind.priority())
            || (kind.radius() > 0. && !view.contains(at))
            || (calm && !matches!(kind, Kind::RelayStart | Kind::DoppelReveal))
        {
            return false;
        }
        self.next[kind as usize] = (now + kind.cooldown()) as f32;
        self.active = Some(Active {
            kind,
            at,
            left: kind.duration(),
            calm,
            seed: if calm {
                0
            } else {
                self.rng.int(1, 9999) as u32
            },
            step: STEP,
        });
        true
    }

    pub fn stop(&mut self) {
        self.active = None;
    }

    pub fn reset(&mut self) {
        self.next.fill(0.);
        self.stop();
    }

    pub fn step(&mut self, dt: f64) {
        let Some(fx) = &mut self.active else { return };
        fx.left -= dt;
        if fx.left <= 0. {
            self.stop();
        } else if !fx.calm {
            fx.step -= dt;
            // После длинного кадра узор меняется один раз, пропущенные не догоняем.
            if fx.step <= 0. {
                fx.step = STEP;
                fx.seed = self.rng.int(1, 9999) as u32;
            }
        }
    }

    pub fn frame(&self, view: View) -> Option<Frame> {
        let fx = self.active.as_ref()?;
        let i = fx.kind as usize;
        let px = view.zoom.max(0.5);
        let radius = fx.kind.radius() * px;
        Some(Frame {
            kind: fx.kind,
            calm: fx.calm,
            strength: (fx.left / fx.kind.duration()).clamp(0., 1.) as f32,
            seed: fx.seed,
            blocks: [0.55, 0.4, 0., 0., 0., 0.3][i],
            tear: [0., 0., 0.6, 0.45, 0.2, 0.][i],
            px,
            center: if radius > 0. {
                view.point(fx.at)
            } else {
                Vec2::default()
            },
            radius,
        })
    }
}
