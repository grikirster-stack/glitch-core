//! Тень существа на земле: широкая полоска и узкая под ней (scripts/core/ground_shadow.gd).
//! В прыжке она остаётся внизу, с высотой сужается и бледнеет, у края уступа обрезана.

use crate::{
    body::{Space, TILE},
    canvas::{Canvas, Rect},
    catalog::{Rgba, Slope},
    math::{floor, round, Vec2},
};

/// Ширина тени стоящего котика.
pub const CAT: f64 = 14.;
/// Дальше стольких клеток до земли тени не видно.
const REACH: i32 = 6;
/// Нижняя полоска короче верхней.
const STEP: f64 = 4.;
/// На высоте `REACH` тень сжата и бледнее до этих долей.
const FAR_SCALE: f64 = 0.5;
const FAR_ALPHA: f64 = 0.5;
/// Ближе стольких точек до земли существо стоит на ней.
const NEAR: f64 = 2.;
const ALPHA: f32 = 0.28;

/// Куда легла тень: верх земли, её края и сила, от 1 у стоящего до 0 на высоте.
struct Cast {
    y: f64,
    strength: f64,
    left: f64,
    right: f64,
}

/// Верх земли в клетке под точкой `x`. У горки и полублока это их поверхность.
fn top(space: &Space, column: i32, row: i32, x: f64) -> f64 {
    let inside = x - f64::from(column) * TILE;
    f64::from(row + 1) * TILE - space.def(column, row).slope.height(inside)
}

/// Земля без разрыва в обе стороны от клетки, не дальше `cells`. Под стеной тени нет.
pub fn ground(space: &Space, column: i32, row: i32, cells: i32) -> Option<(f64, f64)> {
    let open = |x: &i32| {
        let above = space.def(*x, row - 1);
        space.def(*x, row).solid && !(above.solid && above.slope == Slope::Full)
    };
    open(&column).then(|| {
        let left = (column - cells..column).rev().take_while(open).last();
        let right = (column + 1..=column + cells).take_while(open).last();
        let edge = |x: i32| f64::from(x) * TILE;
        (
            edge(left.unwrap_or(column)),
            edge(right.unwrap_or(column) + 1),
        )
    })
}

fn cast(space: &Space, feet: Vec2, grounded: bool, half: f64) -> Option<Cast> {
    let cells = (half / TILE) as i32 + 2;
    let column = floor(feet.x() / TILE);
    if grounded {
        // Середина может висеть над обрывом: ищем землю и под краями тела.
        let row = floor((feet.y() + 1.) / TILE);
        let (left, right) = [0, -1, 1]
            .into_iter()
            .filter_map(|dx| ground(space, column + dx, row, cells))
            .find(|&(left, right)| left <= feet.x() + half && right >= feet.x() - half)
            // Стоит не на клетках мира, а на машине или в гондоле.
            .unwrap_or((f64::NEG_INFINITY, f64::INFINITY));
        return Some(Cast {
            y: feet.y(),
            strength: 1.,
            left,
            right,
        });
    }
    let first = floor(feet.y() / TILE);
    let (row, y) = (first..=first + REACH)
        .filter(|&row| space.def(column, row).solid)
        .map(|row| (row, top(space, column, row, feet.x())))
        .find(|&(_, y)| y >= feet.y() - NEAR)?;
    let drop = (y - feet.y()).max(0.);
    let far = f64::from(REACH) * TILE;
    // Под потолком тень ложится только на свою клетку.
    let own = (f64::from(column) * TILE, f64::from(column + 1) * TILE);
    let (left, right) = ground(space, column, row, cells).unwrap_or(own);
    (drop <= far).then_some(Cast {
        y,
        strength: 1. - drop / far,
        left,
        right,
    })
}

/// Рисует тень существа в точках мира. `feet` — низ ступней посередине тела.
pub fn draw(canvas: &mut Canvas, space: &Space, feet: Vec2, grounded: bool, width: f64) {
    strips(canvas, space, feet, grounded, width, ALPHA, 2);
}

/// То же одной полоской и своей силы: такая тень у эха.
pub fn strip(
    canvas: &mut Canvas,
    space: &Space,
    feet: Vec2,
    grounded: bool,
    width: f64,
    alpha: f32,
) {
    strips(canvas, space, feet, grounded, width, alpha, 1);
}

fn strips(
    canvas: &mut Canvas,
    space: &Space,
    feet: Vec2,
    grounded: bool,
    width: f64,
    alpha: f32,
    count: usize,
) {
    let Some(cast) = cast(space, feet, grounded, width * 0.5) else {
        return;
    };
    let fade = |far: f64| far + (1. - far) * cast.strength;
    let color = Rgba {
        a: (f64::from(alpha) * fade(FAR_ALPHA)) as f32,
        ..Rgba::rgb(0., 0., 0.)
    };
    // Чётная ширина, чтобы полоски оставались симметричными.
    let wide = (f64::from(round(width * fade(FAR_SCALE) * 0.5)) * 2.).max(4.);
    let y = cast.y as f32;
    let strips = [(wide, y), ((wide - STEP).max(2.), y + 1.)];
    for (width, y) in strips.into_iter().take(count) {
        let left = (feet.x() - width * 0.5).max(cast.left);
        let right = (feet.x() + width * 0.5).min(cast.right);
        if right - left >= 1. {
            let strip = Rect::new(left as f32, y, (right - left) as f32, 1.);
            canvas.rect(strip, color);
        }
    }
}
