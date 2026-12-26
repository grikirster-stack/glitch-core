//! Ореолы вокруг света и споры на шляпках свечников (`WorldFX._draw_glows`
//! из scripts/ui/world_fx.gd).

use crate::{
    art::pal,
    canvas::{Canvas, Rect},
    catalog::{Rgba, Tile},
    light::{Light, Lights},
    math::{floor, Vec2},
    sort::sort_custom,
};
use alloc::vec::Vec;

/// Ореолов в кадре не больше стольких, дальние от его середины отпадают.
const LIMIT: usize = 48;
const SPORES: usize = 24;
/// Источник виден, пока до кадра не больше полутора его радиусов.
const MARGIN: f64 = 1.5;
/// Самый широкий источник, которого ждут у кадра.
const WIDEST: f64 = 128.;
/// Плотность ореола, ночью она меньше: темнота его не гасит.
const DAY: f64 = 0.55;
const NIGHT: f64 = 0.7;
const LAMP: Rgba = Rgba::opaque(0xffe7a0);
const ATOM: Rgba = Rgba::opaque(0xa6f060);
/// Картинка ореола сама тёплая, и её тон с цвета источника снимают.
const TONE: [f32; 3] = [1., 234. / 255., 183. / 255.];
const COOL: [f32; 3] = [1., (1. / 0.92) as f32, (1. / 0.72) as f32];

/// Рисует ореолы кадра `view`. Они лежат поверх мира, под лучами. `tile` — что стоит
/// в клетке, `night` — доля ночи.
pub fn glows(
    canvas: &mut Canvas,
    lights: &Lights,
    tile: impl Fn(i32, i32) -> u8,
    night: f32,
    view: Rect,
) {
    let dense = (1. + (NIGHT - 1.) * f64::from(night)) * DAY;
    let query = view.grow((MARGIN * WIDEST) as f32);
    let frame = [query.x, query.y, query.right(), query.bottom()].map(f64::from);
    let seen = |light: &&Light| {
        let near = view.grow((MARGIN * light.radius) as f32);
        near.contains(light.x, light.y)
    };
    let mut near: Vec<_> = lights.near(frame).filter(seen).collect();
    if near.len() > LIMIT {
        let middle = Vec2 {
            x: view.x + view.w * 0.5,
            y: view.y + view.h * 0.5,
        };
        let gap = |light: &Light| {
            let (dx, dy) = (light.x - middle.x, light.y - middle.y);
            dx * dx + dy * dy
        };
        sort_custom(&mut near, |a, b| gap(a) < gap(b));
        near.truncate(LIMIT);
    }
    for light in near {
        let reach = light.radius as f32;
        let at = Rect::new(
            light.x - reach * 0.9,
            light.y - reach * 0.9,
            reach * 1.8,
            reach * 1.8,
        );
        let color = color(tile(light.x as i32 / 16, light.y as i32 / 16));
        canvas.glow(at, tinted(color, COOL).alpha(light.power * dense));
    }
    let color = pal::BIO.alpha(DAY * dense);
    let cell = |edge: f32| floor(f64::from(edge) / 16.);
    let last = |edge: f32| -cell(-edge) + 1;
    let caps = (cell(view.y) - 1..=last(view.bottom()))
        .flat_map(|y| (cell(view.x) - 1..=last(view.right())).map(move |x| (x, y)))
        .filter(|&(x, y)| tile(x, y) == Tile::LEAVES.0);
    for (x, y) in caps.take(SPORES) {
        let at = Rect::new((x * 16 + 2) as f32, (y * 16 - 3) as f32, 12., 12.);
        canvas.glow(at, color);
    }
}

/// Сторона картинки ореола в точках.
pub const SIDE: usize = 64;

/// Плотность ореола в точке его картинки, 0..=255: к краю гаснет по квадрату
/// (`DB._build_glow`).
pub fn fade(column: usize, row: usize) -> u8 {
    let middle = Vec2::new(32., 32.);
    let point = Vec2::new(column as f64 + 0.5, row as f64 + 0.5);
    let inside = (1. - point.distance_to(middle) / 32.).max(0.);
    ((inside * inside) as f32 * 255.) as u8
}

/// Цвет, который ореол кладёт на мир: тон картинки вместе с цветом команды.
pub fn warm(color: Rgba) -> Rgba {
    tinted(color, TONE)
}

fn tinted(color: Rgba, by: [f32; 3]) -> Rgba {
    Rgba {
        r: color.r * by[0],
        g: color.g * by[1],
        b: color.b * by[2],
        a: color.a,
    }
}

/// Ореол цветом того, что светит.
fn color(tile: u8) -> Rgba {
    match Tile(tile) {
        Tile::LAVA => pal::LAVA,
        Tile::CRYSTAL_ORE | Tile::CRYSTAL_BLOCK => pal::CRYSTAL,
        Tile::ATOM_GLASS => ATOM,
        Tile::RELAY_CORE => pal::BIO,
        Tile::TERMINAL => pal::SCREEN_HI,
        _ => LAMP,
    }
}
