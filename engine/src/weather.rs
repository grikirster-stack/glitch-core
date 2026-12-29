//! Погода под HUD по `scripts/ui/snow_fx.gd`. Координаты хранятся в долях экрана.
//! Смена края сбрасывает видимость, но не фазы, частицы и время.

use crate::{
    body::cell_of,
    canvas::Rect,
    catalog::Rgba,
    math::{cos, sin, Vec2},
    rng::Rng,
    state::State,
    terrain::Biome,
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, State)]
pub enum Mode {
    #[default]
    Clear,
    Snow,
    Flurry,
    Spores,
    Embers,
    Needles,
    Dust,
}

impl Mode {
    /// Свой мир может выбрать снег, споры или чистое небо поверх погоды биома.
    pub fn of(biome: Biome, weather: &str) -> Self {
        Self::named(weather).unwrap_or(match biome {
            Biome::Snow => Self::Snow,
            Biome::Mountains => Self::Flurry,
            Biome::Mushroom => Self::Spores,
            Biome::Hell => Self::Embers,
            Biome::Forest => Self::Needles,
            Biome::Bones => Self::Dust,
            Biome::Meadow | Biome::City => Self::Clear,
        })
    }

    /// Погода, которую назвал файл мира.
    pub(crate) fn named(weather: &str) -> Option<Self> {
        match weather {
            "snow" => Some(Self::Snow),
            "spores" => Some(Self::Spores),
            "none" => Some(Self::Clear),
            _ => None,
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Clear => "",
            Self::Snow => "snow",
            Self::Flurry => "flurry",
            Self::Spores => "spores",
            Self::Embers => "embers",
            Self::Needles => "needles",
            Self::Dust => "dust",
        }
    }
}

/// В поле смотрим на героя, в мастерской — на центр обзора. В доме передают None.
pub fn wanted(surface: &[u8], eye: Option<Vec2>) -> bool {
    let Some((x, y)) = eye.map(cell_of) else {
        return false;
    };
    surface
        .get(x as usize)
        .is_some_and(|&ground| y < i32::from(ground) + 8)
}

#[derive(Clone, Debug)]
struct Particle {
    x: f64,
    y: f64,
    speed: f64,
    size: f32,
    phase: f64,
}

impl Particle {
    fn new(rng: &mut Rng, slow: f32, fast: f32, scale: f64) -> Self {
        Self {
            x: rng.randf().into(),
            y: rng.randf().into(),
            speed: rng.between(slow, fast),
            size: 1. + f32::from((f64::from(rng.randf()) * scale) as u8),
            phase: f64::from(rng.randf()) * TAU,
        }
    }

    fn at(&self, size: Vec2) -> Vec2 {
        Vec2::new(self.x * size.x(), self.y * size.y()).rounded()
    }
}

#[derive(Clone, Debug)]
struct Firefly {
    x: f64,
    y: f64,
    radius: f64,
    speed: f64,
    phase: f64,
    blink: f64,
}

#[derive(Clone, Debug)]
pub struct Weather {
    mode: Mode,
    time: f64,
    fade: f64,
    flakes: Vec<Particle>,
    spores: Vec<Particle>,
    flies: Vec<Firefly>,
}

impl Default for Weather {
    fn default() -> Self {
        let mut rng = Rng::new(4242);
        Self {
            mode: Mode::Clear,
            time: 0.,
            fade: 0.,
            flakes: (0..120)
                .map(|_| Particle::new(&mut rng, 0.05, 0.16, 2.4))
                .collect(),
            spores: (0..70)
                .map(|_| Particle::new(&mut rng, 0.01, 0.035, 1.6))
                .collect(),
            flies: (0..26)
                .map(|_| Firefly {
                    x: rng.randf().into(),
                    y: rng.between(0.25, 0.95),
                    radius: rng.between(0.01, 0.04),
                    speed: rng.between(0.6, 1.4),
                    phase: f64::from(rng.randf()) * TAU,
                    blink: rng.between(1.2, 2.6),
                })
                .collect(),
        }
    }
}

// fposmod(x, 1.0), в том числе при движении через левый и верхний края.
fn wrap(x: f64) -> f64 {
    let part = x % 1.;
    if part < 0. {
        part + 1.
    } else {
        part
    }
}

impl Weather {
    pub fn fade(&self) -> f64 {
        self.fade
    }

    /// Шаг SnowFx._process в секундах. Когда картинка совсем погасла,
    /// часы идут дальше, а снежинки и споры ждут на месте.
    pub fn step(&mut self, dt: f64, mode: Mode, wanted: bool, heat: f64) {
        self.time += dt;
        if self.mode != mode {
            self.mode = mode;
            self.fade = 0.;
        }
        let change = dt * 1.5;
        self.fade = if wanted && mode != Mode::Clear {
            (self.fade + change).min(1.)
        } else {
            (self.fade - change).max(0.)
        };
        if self.fade <= 0. {
            return;
        }
        let t = self.time;
        match mode {
            Mode::Dust => {
                let gust = 0.6 + 0.4 * sin(t * 0.7);
                for f in &mut self.flakes {
                    f.x = wrap(f.x + f.speed * 2.2 * gust * dt);
                    f.y = wrap(f.y + (0.01 + sin(t * 1.1 + f.phase) * 0.01) * dt);
                }
            }
            Mode::Needles => {
                for f in &mut self.flakes {
                    f.y = wrap(f.y + f.speed * 0.25 * dt);
                    f.x = wrap(f.x + sin(t * 0.9 + f.phase) * 0.015 * dt);
                }
                for s in &mut self.spores {
                    s.y = wrap(s.y - s.speed * 0.5 * dt);
                    s.x = wrap(s.x + sin(t * 0.5 + s.phase) * 0.004 * dt);
                }
            }
            Mode::Snow | Mode::Flurry => {
                for f in &mut self.flakes {
                    f.y = wrap(f.y + f.speed * dt);
                    f.x = wrap(f.x - 0.02 * dt + sin(t * 1.3 + f.phase) * 0.01 * dt);
                }
            }
            Mode::Embers | Mode::Spores => {
                let rush = if mode == Mode::Embers {
                    1. + 2. * heat
                } else {
                    1.
                };
                for s in &mut self.spores {
                    s.y = wrap(s.y - s.speed * rush * dt);
                    s.x = wrap(s.x + sin(t * 0.7 + s.phase) * 0.006 * dt);
                }
            }
            Mode::Clear => {}
        }
    }

    /// Прямоугольники в порядке рисования SnowFx. Размер экрана учитывается
    /// только здесь, поэтому поворот телефона не меняет путь частиц.
    pub fn draw(&self, size: Vec2, daylight: f64, heat: f64, mut emit: impl FnMut(Rect, Rgba)) {
        if self.fade <= 0. {
            return;
        }
        let mut put = |at: Vec2, w, h, color: Rgba, alpha: f64| {
            emit(Rect::new(at.x, at.y, w, h), color.alpha(alpha * self.fade));
        };
        let night = ((0.6 - daylight) / 0.4).clamp(0., 1.);
        let t = self.time;
        match self.mode {
            Mode::Snow | Mode::Flurry => {
                let step = if self.mode == Mode::Flurry { 3 } else { 1 };
                for f in self.flakes.iter().step_by(step) {
                    let p = f.at(size);
                    let side = f.size * 2.;
                    let white = Rgba::WHITE;
                    let alpha = 0.55 + 0.15 * f64::from(f.size);
                    put(p, side, side, white, alpha);
                    if f.size >= 3. {
                        let cross = p.offset(-2., f64::from(f.size) - 1.);
                        put(cross, side + 4., 2., white, alpha * 0.5);
                    }
                }
            }
            Mode::Needles => {
                for (i, f) in self.flakes.iter().enumerate().step_by(4) {
                    let color = if i % 8 == 0 { 0xc08a4aff } else { 0x5e9a5eff };
                    let (w, h) = if sin(t * 1.7 + f.phase) > 0. {
                        (3., 1.)
                    } else {
                        (1., 3.)
                    };
                    put(f.at(size), w, h, Rgba::hex(color), 0.75);
                }
                let day = 1. - night;
                if day > 0. {
                    let dust = Rgba::rgb(1., 0.97, 0.8);
                    for s in &self.spores {
                        put(s.at(size), 2., 2., dust, 0.18 + 0.2 * day);
                    }
                }
            }
            Mode::Dust => {
                for (i, f) in self.flakes.iter().enumerate().step_by(2) {
                    let color = if i % 4 == 0 { 0xe8c890ff } else { 0xc8a070ff };
                    let alpha = 0.35 + 0.15 * f64::from(f.size);
                    put(f.at(size), 2. + f.size, 1., Rgba::hex(color), alpha);
                }
            }
            Mode::Embers => {
                for e in &self.spores {
                    let side = e.size * 2. + if heat > e.phase / TAU { 2. } else { 0. };
                    let flick = 0.55 + 0.45 * sin(t * 7. + e.phase * 5.);
                    let color = if (e.phase * 7.) as i32 % 5 == 0 {
                        0x8a7e7aff // пепел
                    } else if (e.phase * 3.) as i32 % 3 != 0 {
                        0xffb040ff
                    } else {
                        0xff6a2aff
                    };
                    put(e.at(size), side, side, Rgba::hex(color), 0.45 + 0.4 * flick);
                }
            }
            Mode::Spores => {
                for s in &self.spores {
                    let side = s.size * 2.;
                    let color = if (s.phase * 3.) as i32 % 3 != 0 {
                        0xe6d6ffff
                    } else {
                        0x7fe6d2ff
                    };
                    put(
                        s.at(size),
                        side,
                        side,
                        Rgba::hex(color),
                        0.35 + 0.35 * night,
                    );
                }
                if night <= 0. {
                    return;
                }
                for f in &self.flies {
                    let blink = (sin(t * TAU / f.blink + f.phase) * 1.5 + 0.5).clamp(0., 1.);
                    let light = blink * night;
                    if light * self.fade <= 0.02 {
                        continue;
                    }
                    // У светлячка сначала Vector2 из долей, потом умножение на размер в f32.
                    let ph = t * f.speed + f.phase;
                    let p = Vec2::new(
                        f.x + cos(ph) * f.radius * 1.6,
                        f.y + sin(ph * 1.3) * f.radius,
                    );
                    let at = Vec2 {
                        x: p.x * size.x,
                        y: p.y * size.y,
                    }
                    .rounded();
                    put(
                        at.offset(-3., -3.),
                        8.,
                        8.,
                        Rgba::rgb(0.85, 1., 0.45),
                        0.18 * light,
                    );
                    put(at, 2., 2., Rgba::rgb(0.95, 1., 0.6), light);
                }
            }
            Mode::Clear => {}
        }
    }
}
