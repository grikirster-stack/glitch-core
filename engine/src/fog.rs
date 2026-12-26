//! Туман войны, как `FogLayer` из scripts/ui/fog_layer.gd: неразведанное чёрное, разведанное
//! вне круга обзора притушено. Дом на виду всегда, фонарик раздвигает туман впереди.
//! Зарево вулкана придёт вместе с извержениями.

use crate::{
    catalog::balance::{FLASHLIGHT_HALF_ANGLE, FLASHLIGHT_REACH, FOG_DIM, FOG_EDGE},
    math::{sin, smooth, Vec2},
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
};
use core::f64::consts::FRAC_PI_2;

/// Сторона клетки в пикселях.
const TILE: i32 = 16;
const SIDE: f32 = TILE as f32;
/// Скорость, с которой круг догоняет новый размер у входа в пещеру, 1/с.
const GROWTH: f64 = 6.;
/// Ширина мягкого края у круга и у двора.
const EDGE: f32 = FOG_EDGE as f32 * SIDE;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Fog {
    hero: Vec2,
    /// Радиус круга обзора сейчас, пиксели.
    pub radius: f64,
    /// Рамка дома: левый, верхний, правый и нижний края.
    pub home: Option<[f32; 4]>,
    /// Куда светит фонарик.
    pub beam: Option<i32>,
}

impl Fog {
    pub fn step(&mut self, world: &GameWorld, seconds: f64) {
        self.hero = world.hero.position;
        self.beam = world.flashlight();
        self.home = world.home().map(|home| {
            [home.x, home.y, home.x + home.w, home.y + home.h].map(|side| (side * TILE) as f32)
        });
        let target = f64::from(world.sight() * TILE);
        let gap = target - self.radius;
        self.radius = if self.radius == 0. || gap.abs() < 0.5 {
            target
        } else {
            self.radius + gap * (seconds * GROWTH).min(1.)
        };
    }

    /// Кладёт туман на кадр. `corner` — левый верхний угол кадра в мире, `explored` — карта
    /// разведанного из `GameWorld`.
    pub fn draw(
        &self,
        pixels: &mut [u32],
        (width, height): (i32, i32),
        (left, top): (i32, i32),
        explored: &[u8],
    ) {
        let seen = |x: i32, y: i32| {
            let inside = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
            f32::from(inside && explored[y as usize * WIDTH + x as usize] != 0)
        };
        for y in top.div_euclid(TILE)..=(top + height - 1).div_euclid(TILE) {
            for x in left.div_euclid(TILE)..=(left + width - 1).div_euclid(TILE) {
                // Край тумана мягкий: клетка светлеет к разведанным соседям.
                let around = [y - 1, y, y + 1].map(|y| [x - 1, x, x + 1].map(|x| seen(x, y)));
                let open: f32 = around.iter().flatten().sum();
                let even = match open as i32 {
                    0 => Some(0.),
                    9 => self.even(x, y),
                    _ => None,
                };
                if even == Some(1.) {
                    continue;
                }
                let (from, to) = ((x * TILE).max(left), (x * TILE + TILE).min(left + width));
                for v in (y * TILE).max(top)..(y * TILE + TILE).min(top + height) {
                    let row = (v - top) * width - left;
                    let line = &mut pixels[(row + from) as usize..(row + to) as usize];
                    for (u, dot) in (from..).zip(line) {
                        let light = even.unwrap_or_else(|| {
                            let place = (u as f32 + 0.5, v as f32 + 0.5);
                            blend(&around, u - x * TILE, v - y * TILE) * (1. - self.shade(place))
                        });
                        *dot = dim(*dot, light);
                    }
                }
            }
        }
    }

    /// Доля света на всю клетку разом, если рядом с ней не проходит ни один мягкий край.
    fn even(&self, x: i32, y: i32) -> Option<f32> {
        let corner = [(x * TILE) as f32, (y * TILE) as f32];
        let (mut near, mut far, mut out, mut inside) = (0., 0., 0_f32, true);
        for (axis, at) in [(0, self.hero.x), (1, self.hero.y)] {
            let (low, high) = (corner[axis] - at, corner[axis] + SIDE - at);
            let gap = low.max(-high).max(0.);
            let reach = high.max(-low);
            near += gap * gap;
            far += reach * reach;
            if let Some(home) = self.home {
                let (before, after) = (home[axis] - corner[axis], corner[axis] - home[axis + 2]);
                out = out.max(before - SIDE).max(after);
                inside &= before <= 0. && after <= -SIDE;
            }
        }
        let clear = (self.radius as f32 - EDGE).max(0.);
        if far <= clear * clear || inside && self.home.is_some() {
            return Some(1.);
        }
        let reach = match self.beam {
            Some(_) => beam_length().max(self.radius as f32),
            None => self.radius as f32,
        };
        let past = near >= reach * reach && (self.home.is_none() || out >= EDGE);
        past.then_some(1. - FOG_DIM as f32)
    }

    /// Насколько темно в точке разведанного мира.
    fn shade(&self, (x, y): (f32, f32)) -> f32 {
        let (dx, dy) = (x - self.hero.x, y - self.hero.y);
        let away = root(dx * dx + dy * dy);
        let radius = self.radius as f32;
        let mut shade = FOG_DIM as f32 * smooth((radius - EDGE).max(0.), radius, away);
        if let Some(side) = self.beam {
            let edge = sin(FRAC_PI_2 - FLASHLIGHT_HALF_ANGLE.to_radians()) as f32;
            let along = if away > 0.5 {
                dx / away * side as f32
            } else {
                1.
            };
            let end = beam_length();
            let lit = smooth(edge - 0.06, edge + 0.02, along) * (1. - smooth(end - 40., end, away));
            shade *= 1. - lit;
        }
        if let Some([from, high, to, low]) = self.home {
            let dx = (from - x).max(x - to).max(0.);
            let dy = (high - y).max(y - low).max(0.);
            shade *= smooth(0., EDGE, root(dx * dx + dy * dy));
        }
        shade
    }
}

fn beam_length() -> f32 {
    (FLASHLIGHT_REACH as f32 + 0.5) * SIDE
}

/// Разведанность точки клетки между серединами соседних клеток, как фильтр текстуры.
fn blend(around: &[[f32; 3]; 3], u: i32, v: i32) -> f32 {
    let place = |at: i32| {
        let first = usize::from(at >= TILE / 2);
        (first, (at as f32 + 8.5) / SIDE - first as f32)
    };
    let ((column, right), (row, down)) = (place(u), place(v));
    let line = |row: usize| {
        let [a, b] = [around[row][column], around[row][column + 1]];
        a + (b - a) * right
    };
    let (above, below) = (line(row), line(row + 1));
    above + (below - above) * down
}

/// Корень для рисунка: пять верных знаков без системной библиотеки.
fn root(x: f32) -> f32 {
    let mut inverse = f32::from_bits(0x5f37_59df - (x.to_bits() >> 1));
    for _ in 0..2 {
        inverse *= 1.5 - 0.5 * x * inverse * inverse;
    }
    x * inverse
}

/// Точка кадра, в которой осталась такая доля света.
fn dim(dot: u32, light: f32) -> u32 {
    let light = (light * 256. + 0.5) as u32;
    let pair = |mask: u32, half: u32| (((dot & mask) * light + half) >> 8) & mask;
    0xff00_0000 | pair(0x00ff_00ff, 0x0080_0080) | pair(0x0000_ff00, 0x0000_8000)
}
