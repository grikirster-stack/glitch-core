//! Картинки деревьев, куста и лиан, нарисованные кодом (scripts/world/pixel_flora.gd).
//! Крона — облако из клубов: каждый освещён сверху слева, стыки темнее, край неровный.

use super::{sin, Plant, Wood};
use crate::{
    art::pal::{tones, Tones},
    catalog::Rgba,
    dna,
    math::{round, sqrt, Vec2},
    pixels::Image,
    rng::Rng,
    terrain::Biome,
    worldgen::PlantKind,
};
use alloc::{rc::Rc, vec, vec::Vec};
use core::f64::consts::{FRAC_PI_2, PI, TAU};

const W: i32 = 104;
const H: i32 = 116;
/// Середина и земля картинки дерева.
const CX: i32 = 52;
const GY: i32 = 112;
pub(super) const ROOT: (i32, i32) = (CX, GY);
/// Нижние ряды ствола с ковром лепестков.
pub(super) const CARPET: i32 = 3;
/// Каучук: нижняя точка надреза и край плошки над землёй.
pub(super) const CUT: i32 = 31;
pub(super) const CUP: i32 = 17;

/// Где на кусте цветы, от корня.
pub(super) const BUSH_FLOWERS: [(f64, f64); 6] = [
    (-9., -12.),
    (5., -18.),
    (10., -9.),
    (-2., -6.),
    (-5., -17.),
    (1., -12.),
];

// Шесть тонов листвы, от блика до самого тёмного низа.
const PINK: Tones<6> = tones([0xFFE6F0, 0xFCC6DC, 0xF6A2C6, 0xEA7FAE, 0xD45E95, 0xAE4479]);
const GREEN: Tones<6> = tones([0xC4E066, 0x8FC94E, 0x5BAE4A, 0x378F52, 0x2A6C55, 0x1E4C44]);
const AUTUMN: Tones<6> = tones([0xFFE88E, 0xFFC84A, 0xFCA23A, 0xF27A34, 0xD9543F, 0xA63A4A]);
const BUSH: Tones<6> = tones([0x7CC25A, 0x5BAA48, 0x3F8F3A, 0x2E7A30, 0x226626, 0x18501E]);
const SPRUCE: Tones<6> = tones([0x7FBF8A, 0x4E9E6A, 0x2F8058, 0x226A4C, 0x18553E, 0x103E2E]);
const SNOW: Tones<6> = tones([0xFFFFFF, 0xF2F6FB, 0xE2ECF6, 0xC9D6E6, 0xA9C6E8, 0x8EAFD6]);
const FIR: Tones<6> = tones([0x6FAE7E, 0x46905E, 0x2F744C, 0x225E40, 0x174A34, 0x0E3426]);
const RED_CAP: Tones<6> = tones([0xFFB09A, 0xF47A62, 0xE0483E, 0xC23A36, 0xA8302E, 0x7E2228]);
const VIOLET_CAP: Tones<6> = tones([0xE6C8FF, 0xC6A8F0, 0xA880E0, 0x8C62C8, 0x6E48A8, 0x523486]);
const AMBER_CAP: Tones<6> = tones([0xFFE6A0, 0xFFC860, 0xF2A03A, 0xD8802E, 0xB05E26, 0x84421E]);
const RUBBER: Tones<6> = tones([0xC6EDC8, 0x86D2A0, 0x4AAE80, 0x2C8A6C, 0x1E685A, 0x144A46]);
const STALK: Tones<6> = tones([0xFFF8EC, 0xF2E6D0, 0xD8C8AE, 0xAE9C84, 0x86765F, 0x5E5244]);

/// Кора: блик, середина, тень, край.
type Bark = Tones<4>;
const PINK_BARK: Bark = tones([0xA0644E, 0x7E4636, 0x5E3029, 0x3E1F1E]);
const GREEN_BARK: Bark = tones([0xB07650, 0x86522F, 0x633820, 0x3E2418]);
const AUTUMN_BARK: Bark = tones([0x8E4452, 0x70343F, 0x56262F, 0x3A1820]);
const WIND_BARK: Bark = tones([0x6A4A44, 0x4E3430, 0x3A2622, 0x261816]);
const RUBBER_BARK: Bark = tones([0xDDD5C6, 0xB9AF9E, 0x93897A, 0x5E574E]);
const FIR_BARK: Bark = tones([0x8A6A56, 0x664C3E, 0x4A362E, 0x2E2220]);

/// Вид картинки. Зависит от номера растения, поэтому у всех в сети одинаков.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tree {
    Sakura,
    SakuraWind,
    Apple,
    AppleAutumn,
    Spruce,
    Fir,
    FirTall,
    FirLow,
    MushroomRed,
    MushroomViolet,
    MushroomAmber,
    Rubber,
}

/// Ярусы ели: видно ствола, их число, шаг, высота, полуширина нижнего и сужение.
pub(super) struct Tiers {
    pub(super) trunk: i32,
    pub(super) count: i32,
    pub(super) step: i32,
    pub(super) height: i32,
    pub(super) half: f64,
    pub(super) taper: f64,
}

pub(super) const SPRUCE_TIERS: Tiers = Tiers {
    trunk: 16,
    count: 4,
    step: 17,
    height: 24,
    half: 30.,
    taper: 6.5,
};
/// Шпиль ели над верхним ярусом.
const SPIRE: i32 = 4;
/// Рядов в лапе, что держит лиану, и на сколько точек её конец ниже начала.
pub(super) const PAW: i32 = 9;
const SAG: i32 = 3;

impl Tree {
    pub const ALL: [Self; 12] = [
        Self::Sakura,
        Self::SakuraWind,
        Self::Apple,
        Self::AppleAutumn,
        Self::Spruce,
        Self::Fir,
        Self::FirTall,
        Self::FirLow,
        Self::MushroomRed,
        Self::MushroomViolet,
        Self::MushroomAmber,
        Self::Rubber,
    ];

    pub(super) fn of(plant: &Plant) -> Self {
        Self::variant(plant.kind, plant.number, plant.biome)
    }

    pub(super) fn variant(kind: PlantKind, number: usize, biome: Biome) -> Self {
        let pick = |kinds: &[Self]| kinds[number % kinds.len()];
        match kind {
            PlantKind::Sakura => pick(&[Self::Sakura, Self::Sakura, Self::SakuraWind]),
            PlantKind::Apple => pick(&[Self::Apple, Self::AppleAutumn]),
            PlantKind::Mushroom => {
                pick(&[Self::MushroomRed, Self::MushroomViolet, Self::MushroomAmber])
            }
            PlantKind::Spruce if biome == Biome::Forest => {
                pick(&[Self::Fir, Self::FirTall, Self::FirLow])
            }
            PlantKind::Spruce => Self::Spruce,
            _ => Self::Rubber,
        }
    }

    /// У ели с ДНК по-прежнему осыпается снег или хвоя.
    pub(super) fn petal(self, dna: i64, k: usize) -> Rgba {
        use Tree::*;
        let tones = match self {
            Spruce => SNOW,
            Fir | FirTall | FirLow => FIR,
            _ if dna != 0 => return dna::petals(dna)[k % 6],
            MushroomRed | MushroomViolet | MushroomAmber => {
                return Rgba::opaque(if k % 3 == 0 { 0x7FE6D2 } else { 0xE6D6FF });
            }
            AppleAutumn => AUTUMN,
            Apple => GREEN,
            Rubber => RUBBER,
            Sakura | SakuraWind => PINK,
        };
        tones[1 + k % 3]
    }

    /// Ярусы лесной ели. По тем же размерам белка находит лапы и макушку.
    pub(super) fn fir_shape(self) -> Tiers {
        let (trunk, count, step, height, half, taper) = match self {
            Self::Fir => (12, 5, 17, 24, 30., 5.),
            Self::FirTall => (10, 6, 15, 22, 26., 3.6),
            Self::FirLow => (14, 4, 17, 24, 34., 7.),
            _ => unreachable!("только для елей Ёлочного леса"),
        };
        Tiers {
            trunk,
            count,
            step,
            height,
            half,
            taper,
        }
    }

    /// Лапа ели от ствола вправо или влево на `reach` точек, под лианой она провисла. Хвоя, снег и зубчики — как у
    /// ярусов.
    pub(super) fn paw(self, reach: i32, is_left: bool) -> Image {
        let is_snowy = self == Self::Spruce;
        let leaf = if is_snowy { &SPRUCE } else { &FIR };
        let mut image = Image::new(reach + 3, PAW + SAG);
        for row in 0..PAW {
            let t = f64::from(row) / f64::from(PAW);
            let tooth = if row / 2 % 2 == 0 { 2 } else { 0 };
            let tip = round(f64::from(reach) * sqrt(1. - t * t)) + tooth;
            let foot = if row < 3 { 2 } else { 0 };
            for away in 0..=tip {
                let x = if is_left { -away } else { away };
                let across = 0.5 + f64::from(x) / f64::from(2 * reach);
                let mut tone = ((across * 3.3) as i32 + foot).clamp(0, 5);
                if noise(x, row, 60) < 0.1 {
                    tone = (tone + 1).min(5);
                }
                if away == tip {
                    tone = 5;
                }
                let mut color = leaf[tone as usize];
                if is_snowy && (3..=5).contains(&row) && away * 2 > tip {
                    color = SNOW[if row == 3 { 4 } else { 0 }];
                }
                let column = if is_left {
                    image.width - 1 - away
                } else {
                    away
                };
                image.set(column, PAW - 1 - row + sag(reach, away), color);
            }
        }
        image
    }

    pub(super) fn paint(self, dna: i64) -> Wood {
        let mut trunk = Image::new(W, H);
        let mut crown = Image::new(W, H);
        let lean = if dna == 0 { 0. } else { dna::lean_px(dna) };
        let colors = (dna != 0).then(|| dna::leaf(dna));
        let leaf = |plain: &'static Tones<6>| colors.as_ref().unwrap_or(plain);
        // Середина кроны от корня и высота плодов от неё.
        let (middle, fruit) = match self {
            Self::Sakura => {
                let bark = dna::bark(dna, PINK_BARK);
                stem(&mut trunk, 50, (9., 5.), &bark, 2. + lean * 0.5, 4);
                let top = GY - 50;
                let branches = [
                    [CX + 2, top + 6, CX - 24, top - 8, 3],
                    [CX + 2, top + 6, CX + 24, top - 6, 3],
                    [CX + 1, top + 4, CX - 8, top - 22, 2],
                    [CX + 2, top + 4, CX + 12, top - 20, 2],
                ];
                let cloud = Cloud {
                    center: Vec2::new(CX.into(), (GY - 66).into()),
                    radius: Vec2::new(44., 26.),
                    branches: &branches,
                    bark: Some(&bark),
                    scatter: 0.05,
                    ..Cloud::new(leaf(&PINK), 5)
                }
                .fit(dna);
                cloud.paint(&mut crown);
                if dna == 0 {
                    carpet(&mut trunk, 40, [PINK[1], PINK[2], PINK[3], PINK[4]], 5, 0.7);
                }
                (cloud.middle(), 14.)
            }
            Self::SakuraWind => {
                const HEIGHT: i32 = 46;
                let lean = 10. + lean;
                let bark = dna::bark(dna, WIND_BARK);
                for row in 0..HEIGHT {
                    let t = f64::from(row) / f64::from(HEIGHT - 1);
                    let x = f64::from(CX - 6) + lean * t * t + 1.5 * sin(PI * t * 2.);
                    let foot = if row < 3 {
                        2.5 * f64::from(3 - row)
                    } else {
                        0.
                    };
                    bark_row(&mut trunk, x, 7. - 3. * t + foot, GY - row, &bark);
                }
                let (x, y) = (CX - 6 + lean as i32, GY - HEIGHT);
                let branches = [
                    [x, y + 4, x - 14, y - 10, 2],
                    [x, y + 4, x + 20, y - 8, 2],
                    [x, y + 2, x + 4, y - 16, 2],
                ];
                let cloud = Cloud {
                    center: Vec2::new((x + 4).into(), (y - 14).into()),
                    radius: Vec2::new(40., 20.),
                    branches: &branches,
                    bark: Some(&bark),
                    wind: 1.,
                    scatter: 0.04,
                    ..Cloud::new(leaf(&PINK), 9)
                }
                .fit(dna);
                cloud.paint(&mut crown);
                (cloud.middle(), 12.)
            }
            Self::Apple => {
                let bark = dna::bark(dna, GREEN_BARK);
                stem(&mut trunk, 50, (6., 5.), &bark, lean * 0.5, 2);
                let cloud = Cloud {
                    center: Vec2::new(CX.into(), (GY - 64).into()),
                    radius: Vec2::new(30., 26.),
                    holes: 0.,
                    ..Cloud::new(leaf(&GREEN), 5)
                }
                .fit(dna);
                cloud.paint(&mut crown);
                (cloud.middle(), 4.)
            }
            Self::AppleAutumn => {
                let bark = dna::bark(dna, AUTUMN_BARK);
                stem(&mut trunk, 44, (8., 5.), &bark, -1.5 + lean * 0.5, 3);
                let top = GY - 44;
                let branches = [
                    [CX, top + 6, CX - 28, top - 6, 3],
                    [CX, top + 6, CX + 28, top - 8, 3],
                    [CX, top + 2, CX - 4, top - 20, 2],
                    [CX, top + 4, CX + 14, top - 18, 2],
                ];
                let cloud = Cloud {
                    center: Vec2::new(CX.into(), (GY - 60).into()),
                    radius: Vec2::new(46., 24.),
                    branches: &branches,
                    bark: Some(&bark),
                    holes: 0.03,
                    scatter: 0.06,
                    ..Cloud::new(leaf(&AUTUMN), 5)
                }
                .fit(dna);
                cloud.paint(&mut crown);
                if dna == 0 {
                    carpet(
                        &mut trunk,
                        44,
                        [AUTUMN[1], AUTUMN[2], AUTUMN[3], AUTUMN[4]],
                        7,
                        0.8,
                    );
                }
                (cloud.middle(), 8.)
            }
            Self::Rubber => {
                let bark = dna::bark(dna, RUBBER_BARK);
                stem(&mut trunk, 66, (10., 6.), &bark, 0., 2);
                tap(&mut trunk, &bark);
                let top = GY - 66;
                let branches = [
                    [CX, top + 6, CX - 22, top - 10, 2],
                    [CX, top + 6, CX + 22, top - 8, 2],
                    [CX, top + 4, CX - 2, top - 22, 2],
                ];
                let cloud = Cloud {
                    center: Vec2::new(CX.into(), (GY - 80).into()),
                    radius: Vec2::new(36., 19.),
                    branches: &branches,
                    bark: Some(&bark),
                    ..Cloud::new(leaf(&RUBBER), 13)
                }
                .fit(dna);
                cloud.paint(&mut crown);
                (cloud.middle(), 0.)
            }
            Self::Spruce => {
                let bark = dna::bark(dna, GREEN_BARK);
                stem(&mut trunk, 20, (5., 4.), &bark, 0., 1);
                spruce(&mut crown, leaf(&SPRUCE));
                (Vec2::new(0., -58.), 22.)
            }
            Self::Fir | Self::FirTall | Self::FirLow => {
                let tiers = self.fir_shape();
                let trunk_height = tiers.trunk;
                let bark = dna::bark(dna, FIR_BARK);
                stem(&mut trunk, trunk_height + 10, (6., 4.), &bark, 0., 2);
                let tall = f64::from(GY - fir(&mut crown, &tiers, leaf(&FIR)));
                let fruit = tall * 0.55 - f64::from(trunk_height) - 18.;
                (Vec2::new(0., -tall * 0.55), fruit)
            }
            Self::MushroomRed | Self::MushroomViolet | Self::MushroomAmber => {
                let (height, half, tones, spot, salt) = match self {
                    Self::MushroomRed => (62, 42, &RED_CAP, 0xFFFFFF, 12),
                    Self::MushroomViolet => (72, 34, &VIOLET_CAP, 0x7FE6D2, 15),
                    _ => (54, 46, &AMBER_CAP, 0xFFF4D8, 14),
                };
                stalk(&mut trunk, height);
                let (half, spot) = if dna != 0 {
                    let rx = round(f64::from(half) * dna::crown_scale(dna).x());
                    (rx.clamp(26, CX - 5), dna::bloom(dna)[0])
                } else {
                    (half, Rgba::opaque(spot))
                };
                cap(&mut crown, GY - height, half, leaf(tones), spot, salt);
                (Vec2::new(0., (-height - 10).into()), f64::from(height + 10))
            }
        };
        if dna != 0 {
            match self {
                Self::Spruce | Self::Fir | Self::FirTall | Self::FirLow => {
                    ornaments(&mut crown, &dna::bloom(dna))
                }
                Self::MushroomRed | Self::MushroomViolet | Self::MushroomAmber => (),
                _ => {
                    blossoms(&mut crown, dna);
                    let fall = dna::petals(dna);
                    carpet(&mut trunk, 38, [fall[0], fall[3], fall[4], fall[5]], 5, 0.6);
                }
            }
        }
        Wood {
            trunk: Rc::new(trunk),
            crown: Rc::new(crown),
            middle,
            fruit: middle.offset(0., fruit),
        }
    }
}

pub(super) fn bush() -> Image {
    let mut image = Image::new(40, 28);
    let cloud = Cloud {
        center: Vec2::new(20., 15.),
        radius: Vec2::new(16., 10.),
        puffs: 7,
        holes: 0.,
        ..Cloud::new(&BUSH, 3)
    };
    cloud.paint(&mut image);
    image
}

/// Хэш клетки от 0 до 1 для фактуры и неровного края.
fn noise(x: i32, y: i32, salt: i32) -> f64 {
    let mut n = (x as u32)
        .wrapping_mul(374_761_393)
        .wrapping_add((y as u32).wrapping_mul(668_265_263))
        .wrapping_add((salt as u32).wrapping_mul(982_451_653))
        .wrapping_add(1_013_904_223);
    n = (n ^ n >> 13).wrapping_mul(1_274_126_177);
    f64::from((n ^ n >> 16) & 0xffff) / 65535.
}

fn cos(angle: f64) -> f64 {
    sin(angle + FRAC_PI_2)
}

/// Длина вектора, как `Vector2.length`: всё в f32.
fn length(x: f64, y: f64) -> f64 {
    let (x, y) = (x as f32, y as f32);
    f64::from(sqrt((x * x + y * y).into()) as f32)
}

/// Клуб листвы: середина и радиус.
struct Puff {
    x: f64,
    y: f64,
    r: f64,
}

/// Крона-облако.
struct Cloud<'a> {
    center: Vec2,
    radius: Vec2,
    tones: &'a Tones<6>,
    salt: i32,
    puffs: usize,
    /// Ветки: откуда, куда и толщина. Видны в тени кроны и в просветах.
    branches: &'a [[i32; 5]],
    bark: Option<&'a Bark>,
    /// Доля просветов внизу.
    holes: f64,
    wind: f64,
    /// Лепестки вокруг кроны.
    scatter: f64,
}

impl<'a> Cloud<'a> {
    fn new(tones: &'a Tones<6>, salt: i32) -> Self {
        Self {
            center: Vec2::default(),
            radius: Vec2::default(),
            tones,
            salt,
            puffs: 11,
            branches: &[],
            bark: None,
            holes: 0.02,
            wind: 0.,
            scatter: 0.,
        }
    }

    /// У широкой кроны меняем высоту от нижнего края: она остаётся
    /// на стволе даже у небольшой нашивки (PixelFlora._crown_fit).
    fn fit(mut self, dna: i64) -> Self {
        if dna != 0 {
            let scale = dna::crown_scale(dna);
            let bottom = self.center.y() + self.radius.y() * 0.95;
            let x = (self.center.x() + dna::lean_px(dna)).clamp((CX - 8).into(), (CX + 8).into());
            let rx = (self.radius.x() * scale.x()).min(x.min(f64::from(W) - x) - 5.);
            let ry = (self.radius.y() * scale.y()).min((bottom - 2.) / 2.05);
            self.center = Vec2::new(x, round(bottom - ry * 0.95).into());
            self.radius = Vec2::new(rx, ry);
            self.holes += dna::holes(dna);
        }
        self
    }

    /// Середина кроны от корня дерева.
    fn middle(&self) -> Vec2 {
        self.center.offset((-CX).into(), (-GY).into())
    }

    fn puffs(&self) -> Vec<Puff> {
        let mut rng = Rng::new(i64::from(self.salt) * 7919 + 17);
        let (cx, cy) = (self.center.x(), self.center.y());
        let (rx, ry) = (self.radius.x(), self.radius.y());
        let narrow = rx.min(ry);
        // Vector3 хранит f32.
        let puff = |x: f64, y: f64, r: f64| {
            let [x, y, r] = [x, y, r].map(|v| f64::from(v as f32));
            Puff { x, y, r }
        };
        let mut puffs = Vec::with_capacity(self.puffs * 3 / 2);
        for k in 0..self.puffs {
            let turn = TAU * k as f64 / self.puffs as f64 + rng.between(-0.2, 0.2);
            let high = sin(turn) < 0.;
            let (wide, tall, big) = if high {
                (0.62, 0.55, 1.1)
            } else {
                (0.58, 0.42, 1.0)
            };
            puffs.push(puff(
                cx + cos(turn) * rx * wide,
                cy + sin(turn) * ry * tall,
                rng.between(0.36, 0.5) * narrow * big,
            ));
        }
        for _ in 0..(self.puffs / 2).max(2) {
            let x = cx + rng.between(-0.45, 0.45) * rx;
            let y = cy + rng.between(-0.3, 0.25) * ry;
            puffs.push(puff(x, y, rng.between(0.45, 0.6) * narrow));
        }
        puffs
    }

    fn paint(&self, image: &mut Image) {
        let (w, h) = (image.width, image.height);
        let area = (w * h) as usize;
        let at = |i: usize| (i as i32 % w, i as i32 / w);
        let puffs = self.puffs();
        // У каждой точки глубина в ближайшем клубе, во втором и номер ближайшего.
        let mut depth = vec![(-1.0e9_f32, -1.0e9_f32, usize::MAX); area];
        for (k, puff) in puffs.iter().enumerate() {
            let reach = |middle: f64, end: i32| {
                let from = (middle - puff.r) as i32 - 3;
                from.max(0)..end.min((middle + puff.r) as i32 + 4)
            };
            for y in reach(puff.y, h) {
                for x in reach(puff.x, w) {
                    let away = length(f64::from(x) + 0.5 - puff.x, f64::from(y) + 0.5 - puff.y);
                    let inside = puff.r - away;
                    let (best, second, owner) = &mut depth[(y * w + x) as usize];
                    if inside > f64::from(*best) {
                        *second = *best;
                        *best = inside as f32;
                        *owner = k;
                    } else if inside > f64::from(*second) {
                        *second = inside as f32;
                    }
                }
            }
        }
        let light = {
            let (x, y, z) = (-0.45_f32, -0.75_f32, 0.5_f32);
            let long = sqrt((x * x + y * y + z * z).into()) as f32;
            [x / long, y / long, z / long].map(f64::from)
        };
        let (cy, ry) = (self.center.y(), self.radius.y());
        let (top, bottom) = (cy - ry * 1.1, cy + ry * 0.95);
        let height = |y: i32| (f64::from(y) - top) / (bottom - top);
        // Яркость точек внутри кроны.
        let mut lit = vec![None; area];
        for (i, value) in lit.iter_mut().enumerate() {
            let (best, second, owner) = depth[i];
            let Some(puff) = puffs.get(owner) else {
                continue;
            };
            let (x, y) = at(i);
            let (best, second) = (f64::from(best), f64::from(second));
            let ragged = noise(x >> 1, y >> 1, self.salt) - 0.5;
            if best + ragged * 2.6 <= 0. {
                continue;
            }
            let lx = (f64::from(x) + 0.5 - puff.x) / puff.r;
            let ly = (f64::from(y) + 0.5 - puff.y) / puff.r;
            let lz = sqrt((1. - lx * lx - ly * ly).max(0.));
            let facing = lx * light[0] + ly * light[1] + lz * light[2];
            let low = height(y);
            let mut bright = 0.62 * (facing + 1.) * 0.5 + 0.38 * (1. - low) + 0.04;
            if best - second < 1.4 && second > -0.3 && lx + ly > 0.2 {
                bright -= 0.12;
            }
            let gust = || {
                let phase = noise(0, y >> 2, self.salt) * 3.;
                sin(f64::from(y) * 0.6 + phase) > 0.7
            };
            if self.wind > 0. && low > 0.2 && gust() {
                bright -= 0.1 * self.wind;
            }
            bright += (noise(x >> 1, y >> 1, self.salt + 7) - 0.5) * 0.1;
            *value = Some(f64::from(bright as f32));
        }
        let wooden = self.branch_mask(w, h);
        let leafy = |i: Option<usize>| i.is_some_and(|i| lit[i].is_some());
        for i in 0..area {
            let Some(bright) = lit[i] else {
                continue;
            };
            let (x, y) = at(i);
            let low = height(y);
            let hole = low > 0.55
                && low < 0.92
                && f64::from(depth[i].0) > 3.
                && noise(x >> 1, y >> 1, self.salt + 3) < self.holes;
            if let Some(bark) = self.bark.filter(|_| wooden[i] && (bright < 0.62 || hole)) {
                let tone = if noise(x, y, 5) < 0.6 { 2 } else { 3 };
                image.set(x, y, bark[tone]);
                continue;
            }
            if hole {
                continue;
            }
            let mut tone = (((1. - bright) * 6.) as i32).clamp(0, 5);
            if low > 0.85 {
                tone = (tone + 1).min(5);
            }
            let below = (y + 1 < h).then_some(i + w as usize);
            if !leafy(below) && low > 0.35 {
                tone = 5;
            }
            if !leafy(i.checked_sub(w as usize)) {
                tone = tone.min(if low < 0.5 { 1 } else { 3 });
            }
            image.set(x, y, self.tones[tone as usize]);
        }
        if self.scatter <= 0. {
            return;
        }
        for i in (0..area).filter(|&i| lit[i].is_none()) {
            let (x, y) = at(i);
            let low = height(y);
            if !(0.3..=1.6).contains(&low) || noise(x, y, self.salt + 9) >= self.scatter {
                continue;
            }
            let near = [(-3, 0), (3, 0), (0, -3), (-3, -3), (3, -3)];
            let beside = near.into_iter().any(|(dx, dy)| {
                let (u, v) = (x + dx, y + dy);
                let inside = (0..w).contains(&u) && (0..h).contains(&v);
                leafy(inside.then(|| (v * w + u) as usize))
            });
            if beside {
                let tone = if noise(x, y, 2) < 0.5 { 1 } else { 3 };
                image.set(x, y, self.tones[tone]);
            }
        }
    }

    fn branch_mask(&self, w: i32, h: i32) -> Vec<bool> {
        let mut mask = vec![false; (w * h) as usize];
        for &[x0, y0, x1, y1, thick] in self.branches {
            let steps = (x1 - x0).abs().max((y1 - y0).abs()) + 1;
            for step in 0..steps {
                let t = f64::from(step) / f64::from((steps - 1).max(1));
                // Vector2.lerp считает в f32.
                let between = |from: i32, to: i32| {
                    let (from, to) = (from as f32, to as f32);
                    round((from + (to - from) * t as f32).into())
                };
                let (x, y) = (between(x0, x1), between(y0, y1));
                let width = round(f64::from(thick) * (1. - t) + t).max(1);
                for x in (0..width).map(|dx| x + dx - width / 2) {
                    if (0..w).contains(&x) && (0..h).contains(&y) {
                        mask[(y * w + x) as usize] = true;
                    }
                }
            }
        }
        mask
    }
}

/// Ствол: книзу шире, кверху уже, с изгибом и корнями.
fn stem(image: &mut Image, height: i32, wide: (f64, f64), bark: &Bark, bend: f64, roots: i32) {
    for row in 0..height {
        let t = f64::from(row) / f64::from((height - 1).max(1));
        let mut width = wide.0 + (wide.1 - wide.0) * t;
        if row < roots {
            width += f64::from(roots - row) * 2.5;
        }
        let x = f64::from(CX) + bend * sin(PI * t);
        bark_row(image, x, width, GY - row, bark);
    }
}

/// Ряд коры: тёмный край, тень, середина, блик справа и редкие сучки.
fn bark_row(image: &mut Image, middle: f64, width: f64, y: i32, bark: &Bark) {
    let left = round(middle - width * 0.5);
    let right = round(middle + width * 0.5);
    for x in left..right {
        let across = (f64::from(x - left) + 0.5) / f64::from((right - left).max(1));
        let mut tone = match across {
            a if !(0.18..=0.9).contains(&a) => 3,
            a if a < 0.45 => 2,
            a if a >= 0.75 => 0,
            _ => 1,
        };
        if noise(x, y >> 1, 11) < 0.08 && across > 0.2 && across < 0.85 {
            tone = if tone == 2 { 3 } else { 2 };
        }
        image.set(x, y, bark[tone]);
    }
}

/// Опавшие лепестки или листья у корней, гуще к стволу.
fn carpet(image: &mut Image, half: i32, tones: Tones<4>, salt: i32, thick: f64) {
    for x in CX - half..CX + half {
        let near = 1. - f64::from((x - CX).abs()) / f64::from(half);
        for row in 0..CARPET {
            if noise(x, row, salt) < thick * near - f64::from(row) * 0.25 {
                let tone = (noise(x, row, salt + 1) * 4.) as usize % 4;
                image.set(x, GY - row, tones[tone]);
            }
        }
    }
}

/// Цветки нашивки ложатся на участки кроны размером 3 × 3 без просветов.
fn blossoms(image: &mut Image, dna: i64) {
    let colors = dna::bloom(dna);
    let density = dna::bloom_density(dna);
    for row in 0..image.height / 7 {
        for col in 0..image.width / 7 {
            // PixelFlora.h оставляет младшие 32 бита после умножения.
            let h = |offset: i64| noise(col, row, (dna + offset) as i32);
            if h(0) > density {
                continue;
            }
            let x = col * 7 + 2 + (h(1) * 3.) as i32;
            let y = row * 7 + 2 + (h(2) * 3.) as i32;
            if (y - 1..=y + 1).any(|v| (x - 1..=x + 1).any(|u| image.get(u, v).a < 0.5)) {
                continue;
            }
            let tone = if h(3) < 0.4 { 2 } else { 0 };
            image.set(x, y, colors[tone]);
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                image.set(x + dx, y + dy, colors[tone + 1]);
            }
        }
    }
}

/// Три шарика с бликами на каждом ярусе ели, один у макушки.
fn ornaments(image: &mut Image, colors: &Tones<4>) {
    for k in 0..4 {
        let half = (30. - f64::from(k) * 6.5) * 0.62;
        let spots: &[f64] = if k == 3 { &[0.] } else { &[-0.62, 0., 0.62] };
        for (j, &spot) in spots.iter().enumerate() {
            let x = CX + round(spot * half);
            let y = GY - 24 - k * 17 + (j % 2) as i32;
            let tone = 2 * ((k as usize + j) % 2);
            for v in y - 1..=y + 1 {
                for u in x - 1..=x + 1 {
                    image.set(u, v, colors[tone + 1]);
                }
            }
            image.set(x - 1, y - 1, colors[tone]);
            image.set(x, y - 1, colors[tone]);
        }
    }
}

/// Подсочка каучука: свежий надрез ёлочкой, старый шрам, желобок от нижнего к плошке.
fn tap(image: &mut Image, bark: &Bark) {
    let fresh = Rgba::opaque(0x6A4636);
    for (height, color) in [(CUT, fresh), (CUT + 13, bark[2])] {
        for k in 0..4 {
            for y in [0, 1].map(|row| GY - height - k * 2 - row) {
                image.set(CX - 1 - k, y, color);
                image.set(CX + k, y, color);
            }
        }
    }
    for y in GY - CUT + 1..GY - CUP {
        image.set(CX, y, fresh);
    }
    let bowl = Rgba::opaque(0xA9744A);
    for (row, half) in [5, 5, 5, 4, 4, 3, 2].into_iter().enumerate() {
        let (left, right) = (CX - 1 - half, CX + half);
        for x in left..=right {
            let color = if row == 0 {
                Rgba::opaque(0xD6A86E)
            } else if x == left || x == right || row == 6 {
                Rgba::opaque(0x5E3A26)
            } else if x <= left + 2 {
                bowl.lightened(0.2)
            } else if x >= right - 2 {
                bowl.darkened(0.2)
            } else {
                bowl
            };
            image.set(x, GY - CUP + row as i32, color);
        }
    }
}

impl Tiers {
    /// Высота рамки в PixelFlora.fir_box, включая шпиль и точку запаса.
    pub(super) fn box_height(&self) -> i32 {
        GY - self.top() + SPIRE + 1
    }

    /// Ряды хвои снизу вверх: номер яруса, ряд в нём, строка и полуширина.
    fn rows(&self) -> impl Iterator<Item = (i32, i32, i32, f64)> + '_ {
        (0..self.count).flat_map(move |k| {
            let half = self.half - f64::from(k) * self.taper;
            (0..self.height).map(move |row| {
                let t = f64::from(row) / f64::from(self.height - 1);
                // Край зубчиками: две строки шире, две уже.
                let tooth = if row / 2 % 2 == 0 { 1.5 } else { 0. };
                let y = GY - self.trunk - k * self.step - row;
                (k, row, y, half * (1. - t) + tooth)
            })
        })
    }

    fn top(&self) -> i32 {
        GY - self.trunk - (self.count - 1) * self.step - self.height
    }
}

/// На сколько точек лапа длиной `reach` провисла на таком расстоянии от ствола.
pub(super) fn sag(reach: i32, away: i32) -> i32 {
    let part = f64::from(away) / f64::from(reach);
    round(f64::from(SAG) * part * part).min(SAG)
}

/// Края ряда вокруг середины картинки.
fn edges(half: f64) -> (i32, i32) {
    (round(f64::from(CX) - half), round(f64::from(CX) + half))
}

/// Место точки поперёк ряда, от 0 слева до 1 справа.
fn across(x: i32, half: f64) -> f64 {
    (f64::from(x) - (f64::from(CX) - half)) / (2. * half).max(1.)
}

/// Ёлочка снежного мира: снег на концах лап и на макушке, сверху звёздочка.
fn spruce(image: &mut Image, leaf: &Tones<6>) {
    let tiers = &SPRUCE_TIERS;
    for (k, row, y, half) in tiers.rows() {
        let (left, right) = edges(half);
        let foot = if row < 3 { 2 } else { 0 };
        for x in left..=right {
            let mut tone = ((across(x, half) * 3.2) as i32 + foot).clamp(0, 5);
            if noise(x, y, k) < 0.08 {
                tone = (tone + 1).min(5);
            }
            if x == left || x == right {
                tone = 5;
            }
            image.set(x, y, leaf[tone as usize]);
        }
        let paws = (2..=4).contains(&row);
        let cap = k == tiers.count - 1 && row >= tiers.height - 7;
        if !paws && !cap {
            continue;
        }
        for x in left..=right {
            if paws && f64::from((x - CX).abs()) < half * 0.55 {
                continue;
            }
            let tone = if noise(x, y, 77) < 0.12 {
                2
            } else if row != 2 || cap {
                0
            } else {
                4
            };
            image.set(x, y, SNOW[tone]);
        }
    }
    for (dx, dy) in [(0, -2), (-1, -1), (0, -1), (1, -1), (0, 0)] {
        image.set(CX + dx, tiers.top() + dy, Rgba::opaque(0xFFD84A));
    }
}

/// Ель Ёлочного леса: лапы свисают, наверху острый шпиль. Возвращает строку его кончика.
fn fir(image: &mut Image, tiers: &Tiers, leaf: &Tones<6>) -> i32 {
    for (k, row, y, half) in tiers.rows() {
        let (left, right) = edges(half);
        let foot = if row < 3 { 2 } else { 0 };
        for x in left..=right {
            let mut tone = ((across(x, half) * 3.4) as i32 + foot).clamp(0, 5);
            if noise(x, y, 40 + k) < 0.1 {
                tone = (tone + 1).min(5);
            } else if noise(x, y, 50 + k) < 0.05 {
                tone = (tone - 1).max(0);
            }
            if x == left || x == right {
                tone = 5;
            }
            image.set(x, y, leaf[tone as usize]);
        }
        if row == 0 {
            for x in [left, left + 1, left + 2, right - 2, right - 1, right] {
                let tone = if x == left || x == right { 5 } else { 4 };
                image.set(x, y + 1, leaf[tone]);
            }
        }
    }
    let top = tiers.top();
    for k in 0..SPIRE {
        image.set(CX, top - k, leaf[if k < SPIRE - 1 { 4 } else { 2 }]);
        if k < 2 {
            image.set(CX - 1, top - k, leaf[5]);
            image.set(CX + 1, top - k, leaf[5]);
        }
    }
    top - SPIRE + 1
}

/// Ножка гигантского гриба с юбочкой и корешками мицелия.
fn stalk(image: &mut Image, height: i32) {
    for row in 0..height {
        let t = f64::from(row) / f64::from((height - 1).max(1));
        let foot = if row < 4 {
            3. * f64::from(4 - row) / 4.
        } else {
            0.
        };
        let (left, right) = edges(6.5 - 2.5 * t + foot);
        let y = GY - row;
        for x in left..=right {
            let across = f64::from(x - left) / f64::from(right - left).max(1.);
            let mut tone = ((across * 3.5) as i32).clamp(0, 3);
            if noise(x, y, 21) < 0.07 {
                tone = (tone + 1).min(4);
            }
            if x == left || x == right {
                tone = 5;
            }
            image.set(x, y, STALK[tone as usize]);
        }
    }
    let skirt = GY - (f64::from(height) * 0.68) as i32;
    for x in CX - 9..CX + 10 {
        let drop = if (x + 1) % 4 == 0 { 3 } else { 2 };
        for k in 0..drop {
            image.set(x, skirt + k, STALK[if k == 0 { 1 } else { 2 }]);
        }
        image.set(x, skirt + drop, STALK[4]);
    }
    image.set(CX - 10, skirt + 1, STALK[5]);
    image.set(CX + 10, skirt + 1, STALK[5]);
    for k in [-12, -9, 9, 12_i32] {
        image.set(CX + k, GY, Rgba::opaque(0x9A72D0));
        image.set(CX + k + k.signum(), GY, Rgba::opaque(0xC6A8F0));
    }
}

/// Шляпка-купол с пластинками снизу и пятнами.
fn cap(image: &mut Image, base: i32, half: i32, tones: &Tones<6>, spot: Rgba, salt: i32) {
    let wide = f64::from(half);
    let tall = wide * 0.62;
    let dome = |up: f64| wide * sqrt((1. - up * up).max(0.));
    for row in 0..=tall as i32 {
        let up = f64::from(row) / tall;
        let (left, right) = edges(dome(up));
        let y = base - row;
        for x in left..=right {
            // Свет слева сверху.
            let aside = (f64::from(x - CX) + wide * 0.35) / wide;
            let light = (0.55 - aside * 0.5 + up * 0.45).clamp(0., 1.);
            let mut tone = (5 - (light * 5.5) as i32).clamp(0, 5);
            if noise(x, y, 33 + salt) < 0.06 {
                tone = (tone + 1).min(5);
            }
            if x == left || x == right || row == tall as i32 {
                tone = 5;
            }
            image.set(x, y, tones[tone as usize]);
        }
    }
    for row in 0..3 {
        let (left, right) = edges(wide * (0.92 - 0.12 * f64::from(row)));
        for x in left..=right {
            let plate = Rgba::opaque(if x % 3 != 0 { 0xE8D8C0 } else { 0xB8A68E });
            image.set(x, base + 1 + row, plate.darkened(0.12 * f64::from(row)));
        }
    }
    for k in 0..7 + half / 10 {
        let (a, b) = (noise(k, salt, 91), noise(k, salt, 92));
        let x = CX + ((a * 2. - 1.) * wide * 0.78) as i32;
        let up = b * tall * 0.85 + 3.;
        if f64::from((x - CX).abs()) > dome(up / tall) - 3. {
            continue;
        }
        let y = base - up as i32;
        let size = 1 + (noise(k, salt, 93) * 2.2) as i32;
        for dy in -size..=size {
            for dx in -size - 1..size + 2 {
                let far = length(f64::from(dx) * 0.8, dy.into());
                if far <= f64::from(size) + 0.2 && y + dy < base {
                    image.set(x + dx, y + dy, spot);
                }
            }
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Vine {
    Flower,
    Orange,
    Leaf,
}

/// Звено лианы 12 × 32, вниз оно повторяется.
pub(super) fn vine(kind: Vine) -> Image {
    let leaves: Tones<4> = if kind == Vine::Flower {
        tones([0x5BA84A, 0x3F8F35, 0x2E7A2A, 0x1F5A1E])
    } else {
        tones([0xA6CF4A, 0x78B03A, 0x55902E, 0x386E24])
    };
    let mut image = Image::new(12, 32);
    for y in 0..32 {
        let x = 5 + round(sin(f64::from(y) * TAU / 16.));
        image.set(x, y, Rgba::opaque(0x7A4A2A));
        image.set(x + 1, y, Rgba::opaque(0x55321C));
    }
    for k in 0..8 {
        let (side, shade) = if k % 2 == 0 { (1, 0) } else { (7, 1) };
        for dy in 0..4 {
            for dx in 0..4 {
                if matches!(dx, 0 | 3) && matches!(dy, 0 | 3) {
                    continue;
                }
                let y = k * 4 + dy;
                let grain = (noise(dx, y, 31) * 1.5) as i32;
                let tone = (dx / 2 + dy / 2 + shade + grain).clamp(0, 3);
                image.set(side + dx, y, leaves[tone as usize]);
            }
        }
    }
    match kind {
        Vine::Orange => {
            for (x, y) in [(1, 6), (7, 22)] {
                let [glint, peel, shade] = [0xFFE066, 0xF7A21B, 0xD9780F].map(Rgba::opaque);
                for i in 0..9 {
                    image.set(x + i % 3, y + i / 3, peel);
                }
                image.set(x + 1, y - 1, peel);
                image.set(x + 2, y + 2, shade);
                image.set(x + 1, y + 3, shade);
                image.set(x + 1, y, glint);
            }
        }
        Vine::Flower => {
            for (x, y) in [(2, 5), (8, 13), (2, 21), (8, 29)] {
                let petal = Rgba::opaque(0xF7B6CF);
                for (dx, dy) in [(0, -1), (-1, 0), (1, 0), (0, 1)] {
                    image.set(x + dx, (y + dy) % 32, petal);
                }
                image.set(x, y, Rgba::opaque(0xFFD39A));
            }
        }
        Vine::Leaf => (),
    }
    image
}
