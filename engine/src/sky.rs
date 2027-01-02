//! Небо края и свет суток, как `SkyBackdrop` из scripts/ui/sky_backdrop.gd. Здесь цвета по часам,
//! рисует небо [`Sky::draw`] из paint.rs, силуэты далей — в far.rs.

mod far;
mod grove;
mod paint;
mod round;
mod word;
mod worlds;

pub use far::Mask;
use grove::Grove;

use crate::{
    art::pal,
    catalog::{
        balance::{NIGHT_END, NIGHT_START},
        Rgba,
    },
    echo::{horizon::Lit, song::Song},
    globe,
    godot::Variant,
    math::{floor, sin},
    pixels::Image,
    state::State,
    terrain::Biome,
    world::{Clock, GameWorld},
};
use alloc::vec::Vec;
use core::{array::from_fn, f64::consts::PI};

/// Больше точек мира не помещается ни в один кадр, даже когда камера дальше всего.
pub const FARTHEST: (i32, i32) = (2240, 1280);

/// Доли дня, сумерек и ночи.
pub type Phase = [f32; 3];

/// Каким небо видно в этом кадре: что надо знать созвездиям и их подписям.
#[derive(Clone, Copy)]
struct View {
    size: (i32, i32),
    phase: Phase,
    grove: Option<grove::Stand>,
}

/// Что подписано на небе.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Label<'a> {
    /// Ник котика: его не переводят.
    Nick(&'a str),
    /// Название одного из «Наших миров» и сколько котиков там сейчас играет.
    World(&'a str, u16),
}

/// Радиус Мурры на небе звезды, точки кадра: до неё далеко.
const MURRA: i32 = 26;

/// Верх неба, горизонт, светлая и тёмная даль, холмы, деревья ближе и их светлый бок.
pub type Colors = [Rgba; 7];

/// Небо и дали, из которых выходят все цвета часа. У мира сервера они свои (`WorldPack.sky`).
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Dome {
    /// Верх и горизонт днём, в сумерках и ночью.
    pub hours: [[Rgba; 2]; 3],
    /// Дальняя и ближняя даль.
    pub far: [Rgba; 2],
}

impl Dome {
    /// Небо из раздела `world` файла мира. Нужны и день, и сумерки, и ночь, иначе небо — как в крае.
    pub(crate) fn read(land: &Variant) -> Option<Self> {
        let sky = land.get("sky")?;
        let pair = |name| match sky.list(name) {
            [first, second] => Some([
                Rgba::named(first.as_str()?)?,
                Rgba::named(second.as_str()?)?,
            ]),
            _ => None,
        };
        let day @ [top, low] = pair("day")?;
        Some(Self {
            hours: [day, pair("dusk")?, pair("night")?],
            far: pair("far").unwrap_or([top.lerp(low, 0.5), top.darkened(0.15)]),
        })
    }
}

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Случайное число от 0 до 65535 по месту, как `hsh` в шейдере.
fn hash(x: i32, y: i32, salt: u32) -> u32 {
    let n = (x as u32)
        .wrapping_mul(374_761_393)
        .wrapping_add((y as u32).wrapping_mul(668_265_263))
        .wrapping_add(salt.wrapping_mul(982_451_653))
        .wrapping_add(1_013_904_223);
    let n = (n ^ n >> 13).wrapping_mul(1_274_126_177);
    (n ^ n >> 16) & 0xffff
}

/// Небо одного края в кадре одного размера.
pub struct Sky {
    biome: Biome,
    size: (i32, i32),
    /// Цвета днём, в сумерках и ночью.
    colors: [Colors; 3],
    /// Основа и тень задней стены: земля края, средние пещеры, глубина.
    pub walls: [[Rgba; 2]; 3],
    pub far: Mask,
    pub middle: Mask,
    stars: paint::Stars,
    hour: Hour,
    /// Ряды луны и доли суток, при которых она нарисована.
    moon: (Vec<(usize, Vec<u32>)>, Phase),
    /// Оттенки задней стены на каждой глубине.
    shades: [[[u32; 2]; 256]; 3],
    /// Роща за озером. `None` — имени у неё ещё нет.
    grove: Option<Grove>,
    /// Звёзды, которые стучат, нитка между ними и картинка Луминары, сверху вниз.
    round: Vec<round::Dot>,
    /// Со звезды и из нового мира вместо луны видно Мурру — тот самый клубочек.
    murra: Option<Image>,
    /// Вечером в новом мире у неё на боку горит огонёк: это двор котика. Ноль — не горит.
    yard: f32,
}

/// Свет в этот час.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hour {
    pub phase: Phase,
    /// На что умножается цвет мира: днём почти белый, ночью синий.
    pub ambient: Rgba,
    pub colors: Colors,
    /// Центр солнца в кадре.
    pub sun: (i32, i32),
    /// Какая часть ночи прошла: 0 — закат, 1 — рассвет. Днём ноль.
    pub night: f32,
}

impl Sky {
    /// `dome` — небо этого мира, если оно не такое, как в его крае.
    pub fn new(biome: Biome, dome: Option<Dome>, size: (i32, i32), clock: &Clock) -> Self {
        let mut sky = Self {
            biome,
            size,
            colors: colors(biome, dome),
            walls: walls(biome),
            far: Mask::far(biome),
            middle: Mask::middle(biome),
            stars: Default::default(),
            hour: Hour::default(),
            moon: Default::default(),
            shades: [[[0; 2]; 256]; 3],
            grove: None,
            round: Vec::new(),
            murra: None,
            yard: 0.,
        };
        sky.stars.cover(size);
        sky.turn(clock);
        sky
    }

    /// Кадр стал другого размера: повернули телефон, растянули окно или отодвинули камеру.
    pub fn resize(&mut self, size: (i32, i32), clock: &Clock) {
        if self.size == size {
            return;
        }
        self.size = size;
        self.stars.cover(size);
        // Луна растёт вместе с кадром, её нарисуем заново.
        self.moon = Default::default();
        self.turn(clock);
    }

    /// Который час. Зовём раз на кадр.
    pub fn turn(&mut self, clock: &Clock) {
        let phase = phase(clock.daylight());
        let (width, height) = (f64::from(self.size.0), f64::from(self.size.1));
        // Солнце восходит справа, из-за луны, и садится слева у горизонта.
        let day = ((clock.sun() - NIGHT_END) / (NIGHT_START - NIGHT_END)).clamp(0., 1.);
        let across = width * (0.7 + (0.12 - 0.7) * day);
        let down = height * 0.5 - sin(day * PI) * height * 0.42;
        let was = self.hour.ambient;
        self.hour = Hour {
            phase,
            ambient: ambient(phase, self.biome),
            colors: from_fn(|i| mix(from_fn(|k| self.colors[k][i]), phase)),
            sun: (floor(across), floor(down)),
            night: night_share(clock.sun()) as f32,
        };
        // Луна велика, поэтому перерисовываем её, только когда глаз это заметит.
        let far = |was: f32, now: f32| (was - now).abs() * 255. >= 1.;
        if self.moon.0.is_empty() || (0..3).any(|i| far(self.moon.1[i], phase[i])) {
            self.moon = (self.paint_moon(), phase);
        }
        if self.hour.ambient != was {
            self.shades = self.wall_shades();
        }
    }

    /// Что выросло за озером, чей голос сейчас отзывается и какие звёзды мигают над двором. Роща и звёзды летят с
    /// котиком из края в край. Зовём раз на кадр, после [`Sky::turn`].
    /// `own` — своя роща гостя: её видно из мира на сервере, у которого своей рощи нет. `sung` — кого поёт музыка:
    /// последние слоги, и насколько каждый ещё звучит.
    pub fn grow(&mut self, world: &GameWorld, own: Option<&Song>, sung: &[Lit]) {
        if world.is_beyond() != self.murra.is_some() {
            self.murra = world.is_beyond().then(|| globe::paint_murra(MURRA));
        }
        let evening = world.cradle.as_ref().filter(|cradle| cradle.is_dark());
        // Дышит он так же неторопливо, как спит Мурра.
        self.yard = evening.map_or(0., |cradle| (0.8 + 0.2 * sin(cradle.time * 1.1)) as f32);
        self.grove = Grove::of(world, own, sung, self.grove.take());
        self.round = round::dots(world, self.size, self.hour.phase);
        let view = self.view();
        for more in [word::dots, worlds::dots] {
            self.round.extend(more(world, view));
        }
        self.round.sort_by_key(|dot| dot.1);
    }

    /// Чьи это слова горят в небе и как зовут звёзды «Наших миров». `letters` — точки букв и ширина надписи. Зовём раз на кадр,
    /// после [`Sky::grow`].
    pub fn sign(&mut self, world: &GameWorld, letters: impl Fn(Label) -> (Vec<(i32, i32)>, i32)) {
        let (was, view) = (self.round.len(), self.view());
        for names in [word::names, worlds::names] {
            self.round.extend(names(world, view, &letters));
        }
        if self.round.len() > was {
            self.round.sort_by_key(|dot| dot.1);
        }
    }

    fn view(&self) -> View {
        View {
            size: self.size,
            phase: self.hour.phase,
            grove: self.grove.as_ref().map(|grove| grove.stand),
        }
    }

    pub fn hour(&self) -> &Hour {
        &self.hour
    }
}

/// Цвета, которые ночь не гасит, как `Emission.glow_colors`: мицелий, жар трещин, кристаллы,
/// лава, экраны, светокристалл, белый и лучи. В картинках они узнаются с точностью [`GLOW_GAP`].
pub fn glow_colors() -> [Rgba; 17] {
    let [_, red, green, yellow, blue, violet, cyan, white] = pal::BEAM;
    [
        pal::M_GLOW,
        pal::D_GLOW,
        pal::CRYSTAL,
        pal::CRYSTAL.lightened(0.4),
        pal::LAVA,
        pal::LAVA_HI,
        pal::LAVA.darkened(0.25),
        pal::SCREEN_HI,
        pal::BIO,
        pal::BIO_CORE,
        white,
        red,
        green,
        yellow,
        blue,
        violet,
        cyan,
    ]
}

pub const GLOW_GAP: f32 = 0.012;

/// Рассвет проходит те же сумерки в обратную сторону.
pub fn phase(daylight: f64) -> Phase {
    let smooth = |from: f64, to: f64| {
        let share = (daylight - from) / (to - from);
        share * share * (3. - 2. * share)
    };
    if daylight >= 0.75 {
        [1., 0., 0.]
    } else if daylight >= 0.45 {
        let day = smooth(0.45, 0.75);
        [day as f32, (1. - day) as f32, 0.]
    } else if daylight >= 0.2 {
        let dusk = smooth(0.2, 0.45);
        [0., dusk as f32, (1. - dusk) as f32]
    } else {
        [0., 0., 1.]
    }
}

/// Цвет, в котором каждой поры столько, сколько её сейчас.
fn mix(colors: [Rgba; 3], phase: Phase) -> Rgba {
    let part = |of: fn(Rgba) -> f32| {
        let [day, dusk, night] = from_fn(|i| of(colors[i]) * phase[i]);
        day + dusk + night
    };
    Rgba {
        r: part(|c| c.r),
        g: part(|c| c.g),
        b: part(|c| c.b),
        a: part(|c| c.a),
    }
}

fn ambient(phase: Phase, biome: Biome) -> Rgba {
    let light = mix([c(0xfff6ea), c(0xb8889a), c(0x3a3050)], phase);
    if biome != Biome::Forest {
        return light;
    }
    // Под кронами Ёлочного леса темнее и зеленее.
    Rgba {
        r: light.r * 0.86,
        g: light.g * 0.94,
        b: light.b * 0.86,
        a: light.a,
    }
}

fn night_share(time: f64) -> f64 {
    let turn = |value: f64| if value < 0. { value + 1. } else { value };
    let share = turn(time - NIGHT_START) / turn(NIGHT_END - NIGHT_START);
    if share < 1. {
        share
    } else {
        0.
    }
}

fn colors(biome: Biome, dome: Option<Dome>) -> [Colors; 3] {
    // Верх и горизонт днём, в сумерках и ночью, потом две дали и тень породы.
    let (sky, far, ground) = match biome {
        Biome::Meadow => (
            [
                [0xd8b6a8, 0xf3e2c8],
                [0x5e436a, 0xf09a6a],
                [0x161220, 0x33243c],
            ],
            [0xc7a6b6, 0xb08ca4],
            pal::S_DARK,
        ),
        Biome::Snow => (
            [
                [0x9ebedc, 0xe6f0f8],
                [0x4a5a86, 0xe8a890],
                [0x0e1426, 0x26324c],
            ],
            [0xc6d4e4, 0xa8bad0],
            pal::FROST_D,
        ),
        Biome::Mushroom => (
            [
                [0xb49ad8, 0xdceae6],
                [0x3c2c6a, 0xd088b8],
                [0x0e0a1e, 0x24183e],
            ],
            [0xb49acc, 0x9478b4],
            pal::MYC_D,
        ),
        Biome::City => (
            [
                [0xe0b898, 0xfbead0],
                [0x6a4a7a, 0xf8b070],
                [0x141024, 0x30244a],
            ],
            [0xc8a8b8, 0xa888a0],
            pal::S_DARK,
        ),
        Biome::Mountains => (
            [
                [0x6e9ed6, 0xd8e8f4],
                [0x3e4a7a, 0xf0a87a],
                [0x0c1022, 0x222a48],
            ],
            [0x9aa8c0, 0x7a88a4],
            pal::S_DARK,
        ),
        Biome::Hell => (
            [
                [0x7a2a22, 0xf09a5a],
                [0x3a1218, 0xe0603a],
                [0x140608, 0x3a1210],
            ],
            [0x6a2a2a, 0x4a1a1e],
            pal::D_DARK,
        ),
        Biome::Forest => (
            [
                [0x86b8a8, 0xdceed4],
                [0x2e4650, 0xe2a878],
                [0x08140f, 0x1c3026],
            ],
            [0x6e9a84, 0x4a7662],
            pal::F_DARK,
        ),
        Biome::Bones => (
            [
                [0xd8a868, 0xf6e0b8],
                [0x6a3040, 0xf0985a],
                [0x160c14, 0x3a2422],
            ],
            [0xc89468, 0xa47250],
            pal::B_DARK,
        ),
    };
    let Dome {
        hours: [day, dusk, night],
        far: [far, far2],
    } = dome.unwrap_or(Dome {
        hours: sky.map(|pair| pair.map(c)),
        far: far.map(c),
    });
    let colors = |[top, horizon]: [Rgba; 2], light: Rgba, hills: Rgba, tree: Rgba, shine| {
        let side = tree.lightened(shine);
        let dark = hills.lerp(light, 0.4);
        [top, horizon, light, dark, hills, tree, side]
    };
    let ([_, low], [high, _], [_, dim]) = (day, dusk, night);
    let tree = far2.lerp(ground, 0.35).lerp(low, 0.25);
    [
        colors(day, far.lerp(low, 0.45), far2.lerp(low, 0.2), tree, 0.08),
        colors(
            dusk,
            far2.lerp(high, 0.5),
            high.darkened(0.2),
            high.darkened(0.3),
            0.06,
        ),
        colors(
            night,
            dim.lightened(0.06),
            dim.darkened(0.25),
            dim.darkened(0.35),
            0.05,
        ),
    ]
}

fn walls(biome: Biome) -> [[Rgba; 2]; 3] {
    let ground = match biome {
        Biome::Snow => [pal::FROST, pal::FROST_D],
        Biome::Mushroom => [pal::MYC, pal::MYC_D],
        Biome::Hell => [pal::D_BASE, pal::D_DARK],
        Biome::Forest => [pal::F_BASE, pal::F_DARK],
        Biome::Bones => [pal::B_BASE, pal::B_DARK],
        Biome::Meadow | Biome::City | Biome::Mountains => [pal::S_BASE, pal::S_DARK],
    };
    [
        ground,
        [pal::M_BASE, pal::M_DARK],
        [pal::D_BASE, pal::D_DARK],
    ]
    .map(|[base, dark]| [base.darkened(0.42), dark.darkened(0.6)])
}
