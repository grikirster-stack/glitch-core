//! Мурра издалека: одна мохнатая планета, а края — пятна на ней кольцом вокруг серединки
//! (scripts/ui/murra_globe.gd). Её видно в телескоп и на карте в кабине котолёта.
//!
//! Шерсть закручена вокруг серединки с самого начала, а кто это спит, расскажут письма Первой семёрки.

use crate::{
    catalog::Rgba,
    math::{floor, round, sqrt, Vec2},
    pixels::Image,
    terrain::{Biome, Value},
};
use alloc::collections::BTreeSet;
use core::f64::consts::{PI, TAU};

/// Удаление середины пятна от серединки и его радиус, в радиусах планеты.
const RING: f64 = 0.61;
pub(crate) const LAND: f64 = 0.235;
/// Угол первого края: Мурград слева повыше, дальше по часовой стрелке.
const FIRST: f64 = -PI * 0.875;
/// Точек картинки на радиус планеты.
const DOTS: f64 = 38.0;
/// Картинка шире планеты во столько раз: место ушкам и хвосту.
const ROOM: f64 = 1.42;
pub(crate) const FUR: [Rgba; 4] = [
    Rgba::opaque(0x2F6E66),
    Rgba::opaque(0x3F8A7C),
    Rgba::opaque(0x4FA08C),
    Rgba::opaque(0x6BB89C),
];
const STRIPE: Rgba = Rgba::opaque(0x1F4F4E);
const TIP: Rgba = Rgba::opaque(0xDDEFE2);

/// Шубка спящей кошки: четыре тона, от тёмного к светлому, полоски на хвосте и его кончик.
#[derive(Clone, Copy)]
struct Fur {
    tones: [Rgba; 4],
    stripe: Rgba,
    tip: Rgba,
}

const MURRA: Fur = Fur {
    tones: FUR,
    stripe: STRIPE,
    tip: TIP,
};

impl Fur {
    /// Шубка звезды этого цвета.
    fn of(color: Rgba) -> Self {
        Self {
            tones: [0.5, 0.36, 0.22, 0.08].map(|dark| color.darkened(dark)),
            stripe: color.darkened(0.62),
            tip: color.lightened(0.7),
        }
    }
}
const EAR: Rgba = Rgba::opaque(0xE79AA8);
const OUT: Rgba = Rgba::opaque(0x2A1E24);
/// Край, которого ещё не разглядеть, и знак вопроса на нём.
const FOG: Rgba = Rgba::opaque(0x23263C);
const FOG_MARK: Rgba = Rgba::opaque(0x8E93C4);
const UNKNOWN: &str = "..###.. .#...#. .....#. ...##.. ...#... ....... ...#...";
/// Белый снег вполголоса стал бы серым, ему свой цвет.
const SNOW: Rgba = Rgba::opaque(0x9CB8D0);
/// Свет сверху слева и его ступени: ярче этого порога — во столько раз светлее.
const LIGHT: [f64; 3] = [-0.45, -0.6, 0.66];
const STEPS: [(f64, f64); 5] = [
    (0.86, 1.12),
    (0.52, 1.0),
    (0.2, 0.84),
    (-0.12, 0.66),
    (-9.0, 0.5),
];
/// Ушки: угол середины, полширины у основания, где растут и докуда. Левое — нулевое.
const EARS: [f64; 2] = [-2.2, -0.94];
const EAR_HALF: f64 = 0.3;
const EAR_ROOT: f64 = 0.93;
const EAR_TOP: f64 = 1.36;
/// Дрогнувшее ушко отводится в сторону на столько и становится ниже.
const EAR_LEAN: f64 = 0.17;
const EAR_BENT: f64 = 1.27;
/// Хвост лежит вдоль нижнего края, от правого бока почти до левого.
const TAIL: (f64, f64) = (-0.1, 2.8);

/// Цвет края и его значок 7 × 7: `#` — цвет, `+` — он же темнее, `*` — блик (`Biomes.COLORS`
/// и `Biomes.MARKS`).
pub fn emblem(land: Biome) -> (u32, &'static str) {
    match land {
        Biome::Meadow => (
            0x7ED957,
            "..###.. .#####. ####### .#####. ..###.. ...+... ..+++..",
        ),
        Biome::Snow => (
            0xE8F4FF,
            "...#... .#.#.#. ..###.. ####### ..###.. .#.#.#. ...#...",
        ),
        Biome::Mushroom => (
            0xC78CF0,
            "..###.. .#*###. #*##### ####### ..+++.. ..+++.. ..+++..",
        ),
        Biome::City => (
            0xF2B866,
            "...#... ..###.. .#####. ####### .#+#+#. .#####. .##+##.",
        ),
        Biome::Mountains => (
            0x9AA4B4,
            "....... ..*.... .*#*... .###.*. #####*# ####### #######",
        ),
        Biome::Hell => (
            0xF0603A,
            "...#... ..##... ..###.# .#####. ##*#### #**###. .#####.",
        ),
        Biome::Forest => (
            0x3E8A5A,
            "...#... ..###.. .#*###. ..###.. .#*###. ####### ...+...",
        ),
        Biome::Bones => (
            0xE2B878,
            "##..... #*#.... .###... ..###.. ...###. ....#*# .....##",
        ),
    }
}

/// Середина пятна этого края, в радиусах планеты от её серединки.
pub(crate) fn land_at(i: usize) -> Vec2 {
    Vec2::from_angle(FIRST + TAU * i as f64 / Biome::ALL.len() as f64) * RING
}

/// Сторона точки картинки на экране, если радиус планеты такой.
pub(crate) fn dot(radius: f64) -> i32 {
    ((radius / DOTS) as i32).max(2)
}

/// Что на картинке: какие края видны, куда уже летают и видно ли, что это кошка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Sight {
    pub seen: [bool; 8],
    pub open: [bool; 8],
    pub is_cat: bool,
}

/// Середина ушка с этим номером, в радиусах планеты от её серединки.
pub(crate) fn ear_at(i: usize) -> Vec2 {
    Vec2::from_angle(EARS[i]) * ((EAR_ROOT + EAR_TOP) * 0.5)
}

/// Картинка планеты такого радиуса. Её точка — [`dot`] точек экрана, серединка — посередине. `bent` — какое ушко
/// сейчас дрогнуло.
pub(crate) fn paint(radius: f64, sight: &Sight, bent: Option<usize>) -> Image {
    let size = f64::from(dot(radius)) / radius;
    let half = -floor(-(ROOM / size));
    let mut image = Image::new(half * 2, half * 2);
    let noise = Value::new(4242);
    for y in -half..half {
        for x in -half..half {
            let at = middle(x, y) * size;
            let far = at.length();
            if far > 1.04 {
                continue;
            }
            // Край планеты мохнатый: ворсинки то длиннее, то короче.
            let hair = ((at.angle() + PI) * DOTS) as i32;
            let rim = 0.988 + 0.035 * grain(hair, 3);
            if far > rim {
                continue;
            }
            let color = ground(at, (x, y), sight, &noise);
            let color = if far > rim - 0.03 {
                color.lerp(OUT, 0.45)
            } else {
                color
            };
            image.set(x + half, y + half, color);
        }
    }
    for (i, land) in Biome::ALL.into_iter().enumerate() {
        let corner = (land_at(i) / size).rounded();
        let corner = (corner.x as i32 + half - 3, corner.y as i32 + half - 3);
        stamp(&mut image, corner, sight.seen[i].then_some(land));
    }
    if sight.is_cat {
        wake(&mut image, half, size, &MURRA, bent);
    }
    image
}

/// Звезда вблизи: такая же спящая кошка, только без краёв и своего цвета. Радиус — в точках картинки, серединка —
/// посередине.
pub(crate) fn paint_star(radius: i32, color: Rgba) -> Image {
    paint_far(radius, &Fur::of(color))
}

/// Мурра, какой её видно со звезды: клубочек своего цвета, а края отсюда не разглядеть.
pub(crate) fn paint_murra(radius: i32) -> Image {
    paint_far(radius, &MURRA)
}

fn paint_far(radius: i32, fur: &Fur) -> Image {
    let size = 1.0 / f64::from(radius);
    let half = -floor(-(ROOM / size));
    let mut image = Image::new(half * 2, half * 2);
    let noise = Value::new(4242);
    for y in -half..half {
        for x in -half..half {
            let at = middle(x, y) * size;
            let far = at.length();
            // Дальше самой длинной ворсинки пусто. А угол считать дорого: картинки писем рисуют клубок каждый кадр.
            if far > 1.03 {
                continue;
            }
            let turn = at.angle();
            let hair = ((turn + PI) * f64::from(radius)) as i32;
            let rim = 0.988 + 0.035 * grain(hair, 3);
            if far > rim {
                continue;
            }
            let color = lit(coat((turn, far), (x, y), fur, &noise), at, (x, y));
            let color = if far > rim - 0.04 {
                color.lerp(OUT, 0.45)
            } else {
                color
            };
            image.set(x + half, y + half, color);
        }
    }
    wake(&mut image, half, size, fur, None);
    image
}

/// Середина точки картинки. Отсчёт от серединки планеты.
fn middle(x: i32, y: i32) -> Vec2 {
    Vec2::new(f64::from(x) + 0.5, f64::from(y) + 0.5)
}

/// Шерсть закручена вокруг серединки: её тон решают угол и удаление от неё.
fn coat((turn, far): (f64, f64), (x, y): (i32, i32), fur: &Fur, noise: &Value) -> Rgba {
    let tone = noise.at(turn * 7.0 + far * 9.0, far * 13.0) * 0.375 + 0.375;
    let tone = tone + 0.25 * grain(x, y);
    fur.tones[((tone * 4.0) as i32).clamp(0, 3) as usize]
}

/// Свет сверху слева, ступенями.
fn lit(color: Rgba, at: Vec2, (x, y): (i32, i32)) -> Rgba {
    let far = at.length();
    let [side, top, front] = LIGHT;
    let bulge = sqrt((1.0 - far * far).max(0.0));
    let shine = at.x() * side + at.y() * top + bulge * front + 0.07 * f64::from((x + y) & 1);
    let (_, bright) = STEPS
        .into_iter()
        .find(|&(step, _)| shine > step)
        .unwrap_or(STEPS[4]);
    let lit = |part: f32| (f64::from(part) * bright).min(1.0) as f32;
    Rgba::rgb(lit(color.r), lit(color.g), lit(color.b))
}

/// Шерсть, на ней пятно края, а потом свет.
fn ground(at: Vec2, (x, y): (i32, i32), sight: &Sight, noise: &Value) -> Rgba {
    let turn = at.angle();
    let mut color = coat((turn, at.length()), (x, y), &MURRA, noise);
    let sector = round((turn - FIRST) / TAU * 8.0).rem_euclid(8);
    let i = sector as usize;
    let ragged = noise.at(at.x() * 9.0 + f64::from(sector) * 7.0, at.y() * 9.0) * 0.18;
    let away = at.distance_to(land_at(i)) / LAND + ragged;
    if away < 1.0 {
        let speck = grain(x + sector * 31, y) > 0.65;
        if sight.seen[i] {
            let land = Biome::ALL[i];
            let own = Rgba::opaque(emblem(land).0);
            // Земля края — его цвет вполголоса: значок на ней ярче.
            color = if land == Biome::Snow {
                own.lerp(SNOW, 0.7)
            } else {
                own.darkened(0.38).lerp(FUR[0], 0.18)
            };
            if speck {
                color = color.lightened(0.08);
            }
            if !sight.open[i] {
                color = color.darkened(0.3);
            }
        } else {
            color = if speck { FOG.lightened(0.1) } else { FOG };
        }
        if away > 0.86 {
            color = color.darkened(0.25);
        }
    }
    lit(color, at, (x, y))
}

/// Значок края посередине пятна, вокруг него тёмный контур. У неизвестного — «?».
fn stamp(image: &mut Image, (left, top): (i32, i32), land: Option<Biome>) {
    let (color, mark) = land.map_or((FOG_MARK, UNKNOWN), |land| {
        let (color, mark) = emblem(land);
        (Rgba::opaque(color), mark)
    });
    let dots = || {
        let rows = (0..).zip(mark.split(' '));
        rows.flat_map(|(y, row)| (0..).zip(row.bytes()).map(move |(x, ink)| (x, y, ink)))
            .filter(|&(_, _, ink)| ink != b'.')
    };
    if land.is_some() {
        for (x, y, _) in dots() {
            for (dx, dy) in (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (dx, dy))) {
                image.set(left + x + dx, top + y + dy, OUT);
            }
        }
    }
    for (x, y, ink) in dots() {
        let color = match ink {
            b'*' => Rgba::WHITE,
            b'+' => color.darkened(0.32),
            _ => color,
        };
        image.set(left + x, top + y, color);
    }
}

/// Письмо из Костяного края: Мурра — кошка, спит клубком. Ушки над верхним краем и хвост вдоль
/// нижнего, с тёмным контуром.
fn wake(image: &mut Image, half: i32, size: f64, fur: &Fur, bent: Option<usize>) {
    let mut fresh = BTreeSet::new();
    let ears = ears(bent);
    for y in -half..half {
        for x in -half..half {
            let at = middle(x, y) * size;
            if at.length() < 0.8 {
                continue;
            }
            let ear = ear(at, (x, y), fur, &ears);
            if let Some(color) = ear.or_else(|| tail(at, (x, y), fur)) {
                image.set(x + half, y + half, color);
                fresh.insert((x, y));
            }
        }
    }
    for &(x, y) in &fresh {
        for (dx, dy) in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
            let next = (x + dx, y + dy);
            let away = middle(next.0, next.1).length() * size;
            // Ушко растёт из головы, черты между ними нет. Хвост лежит поверх бока — у него есть.
            if !fresh.contains(&next) && (away > 0.99 || next.1 > -6) {
                image.set(next.0 + half, next.1 + half, OUT);
            }
        }
    }
}

fn dot_product(a: Vec2, b: Vec2) -> f64 {
    f64::from(a.x * b.x + a.y * b.y)
}

/// Ушко: куда смотрит кончик, где у него бок и докуда оно достаёт.
struct Ear {
    up: Vec2,
    aside: Vec2,
    top: f64,
}

/// Оба ушка, левое первым. Дрогнувшее отводится в сторону: левое — влево, правое — вправо.
fn ears(bent: Option<usize>) -> [Ear; 2] {
    let ear = |i: usize, side: f64| {
        let (turn, top) = if bent == Some(i) {
            (EARS[i] + side * EAR_LEAN, EAR_BENT)
        } else {
            (EARS[i], EAR_TOP)
        };
        let up = Vec2::from_angle(turn);
        let aside = Vec2 { x: up.y, y: -up.x };
        Ear { up, aside, top }
    };
    [ear(0, -1.0), ear(1, 1.0)]
}

fn ear(at: Vec2, (x, y): (i32, i32), fur: &Fur, ears: &[Ear; 2]) -> Option<Rgba> {
    if at.length() < EAR_ROOT || at.y > 0.0 {
        return None;
    }
    ears.iter().find_map(|&Ear { up, aside, top }| {
        // Ноль — у головы, единица — кончик.
        let high = (dot_product(at, up) - EAR_ROOT) / (top - EAR_ROOT);
        let wide = dot_product(at, aside).abs() / EAR_HALF;
        if high < 0.0 || high + wide > 1.0 {
            return None;
        }
        Some(if high > 0.12 && high + wide * 1.7 < 0.72 {
            EAR.darkened(0.12 * grain(x, y))
        } else {
            fur.tones[1 + (grain(x, y) * 2.99) as usize]
        })
    })
}

fn tail(at: Vec2, (x, y): (i32, i32), fur: &Fur) -> Option<Rgba> {
    let far = at.length();
    // Хвост лежит у самого бока. Дальше его нет, и угол там считать незачем.
    if far > 1.14 {
        return None;
    }
    let turn = at.angle();
    let (from, to) = TAIL;
    if !(from..=to).contains(&turn) {
        return None;
    }
    let smooth = |from: f64, to: f64, value: f64| {
        let share = ((value - from) / (to - from)).clamp(0.0, 1.0);
        share * share * (3.0 - 2.0 * share)
    };
    // Ноль — у бока, единица — кончик.
    let along = (turn - from) / (to - from);
    let line = 0.86 + (1.03 - 0.86) * smooth(0.0, 0.22, along) - 0.03 * along;
    let mut wide = (0.1 - 0.02 * along) * smooth(-0.02, 0.1, along);
    if along > 0.94 {
        let tip = (along - 0.94) / 0.06;
        wide *= sqrt((1.0 - tip * tip).max(0.0));
    }
    if (far - line).abs() > wide {
        return None;
    }
    if along > 0.88 {
        return Some(fur.tip.darkened(0.1 * grain(x, y)));
    }
    let color = if (along * 13.0) as i32 % 2 == 0 {
        fur.stripe
    } else {
        fur.tones[1 + (grain(x, y) * 1.99) as usize]
    };
    let lit = far > line + wide * 0.2;
    Some(if lit { color.lightened(0.08) } else { color })
}

/// Зерно точки от нуля до единицы: у одной и той же точки всегда одно.
fn grain(x: i32, y: i32) -> f64 {
    let mixed = i64::from(x) * 374_761_393 + i64::from(y) * 668_265_263;
    let mixed = mixed as u32;
    let mixed = u64::from(mixed ^ (mixed >> 13)) * 1_274_126_177;
    let mixed = mixed as u32;
    f64::from((mixed ^ (mixed >> 16)) & 0xFFFF) / 65535.0
}
