//! Что у котика в лапе и над головой: сачок на ночных птиц и пёрышко, на котором он опускается
//! (`_draw_net_hold` и `_draw_feather_hold` из scripts/entities/player.gd, ADR-025).

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Pose},
    catalog::{Item, Rgba},
    hero::{Hero, SIZE},
    math::{round, sin, Vec2},
};

const EDGE: Rgba = Rgba::rgb(0.20, 0.16, 0.30);
const STICK: Rgba = Rgba::opaque(0x9A6A3A);
const RIM: Rgba = Rgba::opaque(0xC08A4A);
const MESH: Rgba = Rgba::opaque(0xE8D9A8);
const VANE: Rgba = Rgba::rgb(0.86, 0.84, 0.96);
const TIP: Rgba = Rgba::rgb(0.72, 0.95, 0.95);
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
        let Rect { x, y, w, h } = cat::glove(pose);
        let paw = Vec2::new((x + w * 0.5).into(), (y + h * 0.5).into()).rounded();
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
