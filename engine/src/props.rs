//! Что у котика в лапе и над головой: сачок на ночных птиц, фонарик-светлячок и пёрышко, на котором он
//! опускается (`_draw_net_hold`, `_draw_flashlight` и `_draw_feather_hold` из
//! scripts/entities/player.gd, ADR-025).

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Pose},
    catalog::{balance::FLASHLIGHT_HALF_ANGLE, Form, Item, Rgba},
    hero::{Hero, SIZE},
    math::{cos, round, sin, Vec2},
};

const EDGE: Rgba = Rgba::rgb(0.20, 0.16, 0.30);
const STICK: Rgba = Rgba::opaque(0x9A6A3A);
const RIM: Rgba = Rgba::opaque(0xC08A4A);
const MESH: Rgba = Rgba::opaque(0xE8D9A8);
const VANE: Rgba = Rgba::rgb(0.86, 0.84, 0.96);
const TIP: Rgba = Rgba::rgb(0.72, 0.95, 0.95);
const CASE: Rgba = Rgba::opaque(0xC87533);
const CORE: Rgba = Rgba::opaque(0xFFE27A);
/// Докуда виден луч фонарика.
const BEAM: f64 = 88.;
/// Взмахнул — сачок опущен, пока лапы отдыхают дольше стольких секунд.
const SWUNG: f64 = 0.2;
/// Обруч сачка по точкам.
const RING: [(i8, i8); 18] = [
    (-1, -4),
    (0, -4),
    (1, -4),
    (2, -3),
    (3, -2),
    (3, -1),
    (3, 0),
    (3, 1),
    (2, 2),
    (1, 3),
    (0, 3),
    (-1, 3),
    (-2, 2),
    (-3, 1),
    (-3, 0),
    (-3, -1),
    (-3, -2),
    (-2, -3),
];
/// Сколько точек пера по сторонам от стержня, снизу вверх.
const ROWS: [f32; 8] = [0., 1., 2., 2., 2., 1., 1., 0.];

/// Сачок в лапе.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Net {
    /// Смотрит вперёд и вверх.
    Raised,
    /// Только что взмахнул: сачок опущен вперёд, к птице.
    Swung,
}

fn dot(at: Vec2, side: f32) -> Rect {
    Rect::new(at.x, at.y, side, side)
}

impl Net {
    /// `held` — вещь в лапе.
    pub fn of(hero: &Hero, held: Item) -> Option<Self> {
        let swings = hero.claws > SWUNG;
        let net = if swings { Self::Swung } else { Self::Raised };
        (held == Item::NET).then_some(net)
    }

    /// Палка от лапки вперёд, на конце — обруч с сеткой.
    pub(crate) fn draw(self, canvas: &mut Canvas, pose: &Pose) {
        let paw = cat::paw(pose).rounded();
        let ahead = f64::from(pose.facing);
        let (step, hoop) = match self {
            Self::Raised => (Vec2::new(ahead, -1.), Vec2::new(ahead * 3., -3.)),
            Self::Swung => (Vec2::new(ahead, 0.), Vec2::new(ahead * 4., 0.)),
        };
        let stick = |k: i32| paw + step * f64::from(k);
        let hoop = stick(6) + hoop;
        let rim = |(x, y): (i8, i8)| hoop.offset(x.into(), y.into());
        for k in 0..7 {
            canvas.rect(dot(stick(k).offset(-1., -1.), 3.), EDGE);
        }
        for k in 0..7 {
            canvas.rect(dot(stick(k), 1.), STICK);
        }
        for place in RING {
            canvas.rect(dot(rim(place).offset(-1., -1.), 3.), EDGE);
        }
        let mesh = (-3..3).flat_map(|y| (-2..3).map(move |x| (x, y)));
        for place in mesh.filter(|(x, y)| (x + y) % 2 == 0) {
            canvas.rect(dot(rim(place), 1.), MESH);
        }
        for place in RING {
            canvas.rect(dot(rim(place), 1.), RIM);
        }
    }
}

/// Фонарик в лапе светит вперёд. Туман вдоль луча он открывает сам (`world::explore`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Flashlight {
    /// Цвет луча у самого фонарика.
    glow: Rgba,
}

impl Flashlight {
    /// `held` — вещь в лапе, `daylight` — насколько светло вокруг, под землёй ноль. `ambient` —
    /// цвет неба: луч настолько ярче, насколько небо темнее.
    pub fn of(hero: &Hero, held: Item, daylight: f64, ambient: Rgba) -> Option<Self> {
        let has_paws = !matches!(hero.shape.body, Some(Form::Snail | Form::Ball));
        let holds = held == Item::FLASHLIGHT && has_paws && !hero.is_bird();
        (holds && hero.nap.is_none()).then(|| Self::new(daylight, ambient))
    }

    pub fn new(daylight: f64, ambient: Rgba) -> Self {
        let part = |full: f64, sky: f32| (full / f64::from(sky).max(0.25)) as f32;
        let glow = Rgba::rgb(
            part(1., ambient.r),
            part(0.92, ambient.g),
            part(0.55, ambient.b),
        );
        Self {
            glow: glow.alpha(0.32 * (1. - daylight).clamp(0.12, 1.)),
        }
    }

    pub(crate) fn draw(self, canvas: &mut Canvas, pose: &Pose) {
        let paw = cat::paw(pose).rounded();
        let ahead = f64::from(pose.facing);
        let half = FLASHLIGHT_HALF_ANGLE.to_radians();
        let spread = BEAM * (sin(half) / cos(half));
        let tip = paw.offset(ahead * 4., 0.);
        let edges = [-spread, spread].map(|y| tip.offset(ahead * BEAM, y));
        canvas.cone([tip, edges[0], edges[1]], self.glow);
        let mut dots = |x: f64, y: f64, w: f32, h: f32, color| {
            let Vec2 { x, y } = paw.offset(x, y);
            canvas.rect(Rect::new(x, y, w, h), color);
        };
        dots(-2., -3., 6., 6., EDGE);
        dots(-1., -2., 4., 4., CASE);
        dots(if ahead > 0. { 1. } else { -2. }, -1., 2., 2., CORE);
        dots(-1., -5., 4., 2., EDGE);
    }
}

/// Вещь, которую видно в лапе. Остальные котик держит при себе.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Held {
    Net(Net),
    Flashlight(Flashlight),
}

impl Held {
    pub(crate) fn draw(self, canvas: &mut Canvas, pose: &Pose) {
        match self {
            Self::Net(net) => net.draw(canvas, pose),
            Self::Flashlight(light) => light.draw(canvas, pose),
        }
    }
}

/// Пёрышко над ушками, очином к макушке.
pub(crate) fn draw_feather(canvas: &mut Canvas, pose: &Pose) {
    let ahead = pose.facing as f32;
    let sway = round(sin(pose.breath * 3.)) as f32;
    let (x, y) = (ahead * 2. + sway, -SIZE.y * 0.5 - 12.);
    canvas.rect(Rect::new(x - 1., y, 3., 4.), EDGE);
    canvas.rect(Rect::new(x, y, 1., 3.), VANE);
    let rows = || {
        (0..)
            .zip(ROWS)
            .map(|(i, half)| (i, x + ahead * i as f32, y - i as f32, half))
    };
    for (_, x, y, half) in rows() {
        canvas.rect(Rect::new(x - half - 1., y - 1., half * 2. + 3., 3.), EDGE);
    }
    for (i, x, y, half) in rows() {
        let ink = if i >= 5 { TIP } else { VANE };
        canvas.rect(Rect::new(x - half, y, half * 2. + 1., 1.), ink);
    }
}
