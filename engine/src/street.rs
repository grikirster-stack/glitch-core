//! Что стоит на улице, во дворе и в диких местах: таблички, указатель и колокольчик, фонтан,
//! мачты и канатка, скелет мурозавра, стойки курорта. Это рисунки, а не клетки: лапы, луч
//! и вода их не замечают.
//!
//! У каждого рисунка своё начало координат, как место узла в сцене Godot.

mod bones;
mod cableway;
mod fountain;
mod things;
mod wreck;

pub use crate::yard_sign::Board;
pub use bones::Skeleton;
pub use cableway::{cabin, cabin_front, rope, CabinLook};
pub use fountain::Fountain;
pub use things::{Street, Thing};
pub use wreck::Wreck;

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, Vec2},
    terrain::tile::{AIR, STONE},
    worldgen::Resort,
};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Контур мелких вещей двора.
const OUT: Rgba = c(0x2A1E24);
const POST: Rgba = c(0x7B4D33);
const POST_LIGHT: Rgba = c(0x9A6A48);
const STEEL: Rgba = c(0x5E6B78);
const STEEL_LIGHT: Rgba = c(0x8C97AA);
const STEEL_DARK: Rgba = c(0x3A3F4A);

/// Прямоугольники подряд: место, ширина, высота и цвет.
fn bars(canvas: &mut Canvas, bars: &[(f32, f32, f32, f32, Rgba)]) {
    for &(x, y, w, h, color) in bars {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
}

/// Столбик с дощечкой у руин, деревни и лавок. Начало координат — середина клетки.
pub fn sign(canvas: &mut Canvas) {
    let (post, board) = (Rgba::rgb(0.35, 0.33, 0.3), Rgba::rgb(0.55, 0.52, 0.45));
    let words = Rgba::rgb(0.25, 0.24, 0.22);
    let picture = [
        (-1., -3., 2., 11., post),
        (-7., -9., 14., 7., board),
        (-6., -8., 12., 1., words),
        (-6., -5., 9., 1., words),
    ];
    bars(canvas, &picture);
}

/// Указатель двора: столбик с дощечками-стрелками. Начало координат — земля под ним.
pub fn signpost(canvas: &mut Canvas, boards: &[Board]) {
    let picture = [
        (-2., -24., 4., 24., OUT),
        (-1., -23., 2., 23., POST),
        (-1., -23., 1., 23., POST_LIGHT),
    ];
    bars(canvas, &picture);
    let wood = c(0xC89A62);
    let mut y = -22.;
    for board in boards {
        let (left, tip, side) = if board.to_right {
            (-3., 10., 1.)
        } else {
            (-10., -10., -1.)
        };
        let tip = |canvas: &mut Canvas, margin: f32, long: f32, color| {
            let point = |x: f32, y: f32| Vec2 { x: tip + x, y };
            let corners = [
                point(0., y - margin),
                point(long * side, y + 2.5),
                point(0., y + 5. + margin),
            ];
            canvas.triangle(corners, color);
        };
        bars(canvas, &[(left - 1., y - 1., 15., 7., OUT)]);
        tip(canvas, 1., 5., OUT);
        bars(canvas, &[(left, y, 13., 5., wood)]);
        tip(canvas, 0., 3.5, wood);
        bars(canvas, &[(left, y, 13., 1., c(0xE2BC88))]);
        y += 9.;
    }
}

/// Колокольчик двора на перекладине столбика. Начало координат — настил под столбиком.
pub fn bell(canvas: &mut Canvas) {
    let picture = [
        (-2., -17., 4., 17., OUT),
        (-1., -16., 2., 16., POST),
        (-1., -16., 1., 16., POST_LIGHT),
        (-2., -19., 10., 3., OUT),
        (-1., -18., 8., 1., POST_LIGHT),
        // Шнурок.
        (5., -16., 1., 2., OUT),
    ];
    bars(canvas, &picture);
    // Купол рядами: левый край, верх и ширина. Сначала обводка целиком, последней — юбочка.
    let dome = [
        (4., -14., 3.),
        (3., -13., 5.),
        (2., -12., 7.),
        (2., -11., 7.),
        (1., -10., 9.),
    ];
    for (left, y, wide) in dome {
        bars(canvas, &[(left - 1., y, wide + 2., 1., OUT)]);
    }
    bars(canvas, &[(0., -9., 11., 1., OUT)]);
    let (brass, shine, hem) = (c(0xE8B84A), c(0xFFE08A), c(0xB0822E));
    for ((left, y, wide), color) in dome.into_iter().zip([brass, brass, brass, brass, hem]) {
        bars(canvas, &[(left, y, wide, 1., color)]);
    }
    let picture = [
        (4., -13., 1., 2., shine),
        (3., -11., 1., 1., shine),
        (5., -8., 1., 2., OUT),
    ];
    bars(canvas, &picture);
}

/// Мачта городской канатки высотой `height`: решётчатый столб, кверху он сходится. Начало
/// координат — мостовая под ней.
pub fn mast(canvas: &mut Canvas, height: f64) {
    bars(canvas, &[(-7., -3., 14., 3., STEEL_DARK)]);
    let half = |y: f64| f64::from(round(5. - 3. * (y / height)));
    let mut leans_left = true;
    let mut y = 0.;
    while y < height {
        let next = height.min(y + 12.);
        let (low, high) = (half(y), half(next));
        let point = |x: f64, y: f64| Vec2::new(x, -y);
        let brace = if leans_left {
            (low, -high)
        } else {
            (-low, high)
        };
        for (from, to, color) in [
            ((-low, y), (-high, next), STEEL),
            ((low, y), (high, next), STEEL_DARK),
            ((brace.0, y), (brace.1, next), STEEL_LIGHT),
            ((-high, next), (high, next), STEEL),
        ] {
            canvas.stroke(point(from.0, from.1), point(to.0, to.1), 1., color);
        }
        leans_left = !leans_left;
        y = next;
    }
}

/// Башня лифта у конца линии: гондола ходит внутри, внизу проём.
pub fn lift(canvas: &mut Canvas, height: f64) {
    const HALF: f64 = 11.;
    for (x, color) in [(-HALF, STEEL), (HALF, STEEL_DARK)] {
        bars(canvas, &[(x as f32 - 2., -3., 4., 3., STEEL_DARK)]);
        canvas.stroke(Vec2::new(x, 0.), Vec2::new(x, -height), 1., color);
    }
    let mut leans_left = true;
    let mut y = height.min(44.);
    while y < height {
        let next = height.min(y + 16.);
        let side = if leans_left { HALF } else { -HALF };
        canvas.stroke(Vec2::new(-HALF, -y), Vec2::new(HALF, -y), 1., STEEL);
        let (from, to) = (Vec2::new(side, -y), Vec2::new(-side, -next));
        canvas.stroke(from, to, 1., STEEL_LIGHT);
        leans_left = !leans_left;
        y = next;
    }
    let (left, right) = (Vec2::new(-HALF, -height), Vec2::new(HALF, -height));
    canvas.stroke(left, right, 1., STEEL);
}

/// Стальные стойки под каменными столбами курорта. Стойка видна, пока проход под столбом
/// пуст, а камень над ним цел. Рисуем в координатах мира, за клетками.
pub fn ski_posts(
    canvas: &mut Canvas,
    resort: &Resort,
    frame: Rect,
    tile: impl Fn(i32, i32) -> u8,
    solid: impl Fn(i32, i32) -> bool,
) {
    let (steel, dark) = (c(0x7E8CA4), c(0x5E6B78));
    for post in Resort::POSTS {
        let (x, floor) = (resort.x + post, resort.floor);
        let top = floor - Resort::ARCH;
        let (left, foot) = ((x * 16) as f32, (floor * 16) as f32);
        let high = (Resort::ARCH * 16) as f32;
        let is_seen = Rect::new(left, foot - high, 16., high).intersects(frame);
        let is_whole = is_seen && tile(x, top - 1) == STONE && solid(x, floor);
        if !is_whole || (top..floor).any(|y| tile(x, y) != AIR) {
            continue;
        }
        let pillars = [
            (left + 3., foot - high, 2., high, steel),
            (left + 11., foot - high, 2., high, dark),
        ];
        bars(canvas, &pillars);
        let mut y = foot - 7.;
        while y > foot - high + 3. {
            bars(canvas, &[(left + 5., y, 6., 1., steel.lightened(0.15))]);
            y -= 6.;
        }
        let ends = [
            (left + 1., foot - high, 14., 2., dark),
            (left + 1., foot - 3., 14., 3., c(0x2A2E38)),
        ];
        bars(canvas, &ends);
    }
}
