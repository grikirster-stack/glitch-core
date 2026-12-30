//! Туман войны, как `FogLayer` из scripts/ui/fog_layer.gd: неразведанное чёрное, разведанное
//! вне круга обзора притушено. Дом на виду всегда, фонарик раздвигает туман впереди.
//! Во время извержения зарево раздвигает полутень над склонами.

use crate::{
    catalog::balance::{FLASHLIGHT_REACH, FOG_DIM, FOG_EDGE},
    math::{smooth, Vec2},
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
};

/// Сторона клетки в пикселях.
const TILE: i32 = 16;
const SIDE: f32 = TILE as f32;
/// Доля света в точках клетки.
type Cell = [[f32; TILE as usize]; TILE as usize];
const BLACK: u32 = 0xff00_0000;
/// Доля света, при которой тумана нет.
const CLEAR: u32 = 256;
/// Косинус `FLASHLIGHT_HALF_ANGLE`: точка в луче, если направление на неё отклонилось не сильнее.
const BEAM: f32 = 0.882_947_56;
/// Скорость, с которой круг догоняет новый размер у входа в пещеру, 1/с.
const GROWTH: f64 = 6.;
/// Ширина мягкого края у круга и у двора.
const EDGE: f32 = FOG_EDGE as f32 * SIDE;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Fog {
    hero: Vec2,
    /// Жерло, радиус и сила зарева. На неразведанные клетки не влияет.
    fire: Option<(Vec2, f32, f32)>,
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
        self.fire = world.eruption.light(world.land.volcano);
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
        let rim = self.rim();
        let (first, last) = (left.div_euclid(TILE), (left + width - 1).div_euclid(TILE));
        for y in top.div_euclid(TILE)..=(top + height - 1).div_euclid(TILE) {
            let rows = (y * TILE).max(top)..(y * TILE + TILE).min(top + height);
            let line = |v: i32, from: i32, to: i32| {
                let start = (v - top) * width - left;
                (start + from) as usize..(start + to) as usize
            };
            // Соседние клетки чаще всего одинаковы: чёрные, притушенные или совсем без тумана. Такие гасим одной
            // полосой. Она идёт от этой точки, и в ней осталось столько света.
            let (mut start, mut share) = (left, CLEAR);
            let lay = |pixels: &mut [u32], from: i32, to: i32, share: u32| {
                for v in rows.clone().filter(|_| share != CLEAR && from < to) {
                    let line = &mut pixels[line(v, from, to)];
                    if share == 0 {
                        line.fill(BLACK);
                        continue;
                    }
                    for dot in line {
                        *dot = dim(*dot, share);
                    }
                }
            };
            let column = |x: i32| [y - 1, y, y + 1].map(|y| f32::from(seen(explored, x, y)));
            let mut near = [column(first - 1), column(first)];
            for x in first..=last {
                // Край тумана мягкий: клетка светлеет к разведанным соседям.
                let around = [near[0], near[1], column(x + 1)];
                near = [around[1], around[2]];
                let open: f32 = around.iter().flatten().sum();
                let zone = (open > 0.).then(|| self.zone(x, y));
                let even = match zone {
                    None => Some(0),
                    Some(Zone::Even(light)) if open == 9. => Some(whole(light * 256.)),
                    _ => None,
                };
                if even == Some(share) {
                    continue;
                }
                let columns = (x * TILE).max(left)..(x * TILE + TILE).min(left + width);
                lay(pixels, start, columns.start, share);
                (start, share) = (columns.start, even.unwrap_or(CLEAR));
                let (None, Some(zone)) = (even, &zone) else {
                    continue;
                };
                start = columns.end;
                let mut light = [[0.; TILE as usize]; TILE as usize];
                self.light_cell(&mut light, (x, y), zone, &rim);
                if open < 9. {
                    soften(&mut light, &around);
                }
                let first = (rows.start - y * TILE) as usize;
                for (v, light) in rows.clone().zip(&light[first..]) {
                    let light = &light[(columns.start - x * TILE) as usize..];
                    let line = &mut pixels[line(v, columns.start, columns.end)];
                    for (dot, &light) in line.iter_mut().zip(light) {
                        *dot = dim(*dot, whole(light * 256.));
                    }
                }
            }
            lay(pixels, start, left + width, share);
        }
    }

    /// Доля света в каждой точке клетки разведанного мира.
    fn light_cell(&self, light: &mut Cell, (x, y): (i32, i32), zone: &Zone, rim: &Rim) {
        let middles = |from: i32| core::array::from_fn(|i| (from + i as i32) as f32 + 0.5);
        let xs: [f32; TILE as usize] = middles(x * TILE);
        let ys: [f32; TILE as usize] = middles(y * TILE);
        for (row, y) in light.iter_mut().zip(ys) {
            *row = match zone {
                Zone::Even(light) => [*light; TILE as usize],
                Zone::Rim => xs.map(|x| rim.at(x - self.hero.x, y - self.hero.y)),
                Zone::Mixed(near) => self.shade(xs, y, near).map(|shade| 1. - shade),
            };
        }
    }

    /// Что проходит по клетке: край круга, луч, край двора или ничего.
    fn zone(&self, x: i32, y: i32) -> Zone {
        let corner = [(x * TILE) as f32, (y * TILE) as f32];
        let hero = [self.hero.x, self.hero.y];
        // Ближайшая и дальняя точки клетки от героя.
        let near = [0, 1].map(|i| {
            (corner[i] - hero[i])
                .max(hero[i] - corner[i] - SIDE)
                .max(0.)
        });
        let far = [0, 1].map(|i| (corner[i] + SIDE - hero[i]).max(hero[i] - corner[i]));
        let square = |[x, y]: [f32; 2]| x * x + y * y;
        let radius = self.radius as f32;
        let clear = (radius - EDGE).max(0.);
        // На сколько клетка отстоит от рамки дома. Меньше нуля — она внутри рамки.
        let from_home = self.home.map(|[left, high, right, low]| {
            let across = (left - corner[0]).max(corner[0] + SIDE - right);
            let down = (high - corner[1]).max(corner[1] + SIDE - low);
            across.max(down)
        });
        if square(far) <= clear * clear || from_home.is_some_and(|gap| gap <= 0.) {
            return Zone::Even(1.);
        }
        let by_home = from_home.is_some_and(|gap| gap < EDGE + SIDE);
        let in_beam = self.beam.is_some_and(|side| {
            let ahead = (corner[0] + SIDE * 0.5 - hero[0]) * side as f32 + SIDE * 0.5;
            // Конус чуть шире половины прямого угла, запас — на его мягкий край.
            ahead > 0. && near[1] <= ahead && square(near) < beam_length() * beam_length()
        });
        let by_fire = self.fire.is_some_and(|(at, radius, _)| {
            let near = [0, 1].map(|i| {
                let p = [at.x, at.y][i];
                (corner[i] - p).max(p - corner[i] - SIDE).max(0.)
            });
            square(near) < radius * radius
        });
        if by_home || in_beam || by_fire {
            Zone::Mixed(Near {
                home: by_home,
                beam: in_beam,
                fire: by_fire,
            })
        } else if square(near) >= radius * radius {
            Zone::Even(1. - FOG_DIM as f32)
        } else {
            Zone::Rim
        }
    }

    /// Мягкий край круга по квадрату расстояния: корень в каждой точке стоил бы дорого.
    fn rim(&self) -> Rim {
        let radius = self.radius as f32;
        let clear = (radius - EDGE).max(0.);
        let (from, to) = (clear * clear, radius * radius);
        let step = (to - from) / (Rim::STEPS - 1) as f32;
        Rim {
            from,
            scale: 1. / step,
            light: core::array::from_fn(|i| {
                let away = root(from + step * i as f32);
                1. - FOG_DIM as f32 * smooth(clear, radius, away)
            }),
        }
    }

    /// Затемнение в центре разведанной клетки атласа. Смещение и радиус — в клетках.
    pub fn atlas_shade(dx: i32, dy: i32, radius: i32, beam: Option<i32>) -> f32 {
        Self {
            radius: f64::from(radius * TILE),
            beam,
            ..Self::default()
        }
        .shade([dx as f32 * SIDE], dy as f32 * SIDE, &Near::ALL)[0]
    }

    /// Насколько темно в точках ряда разведанного мира. Каждая причина света — свой цикл без ветвлений: такие ряды
    /// процессор считает пачками.
    fn shade<const N: usize>(&self, xs: [f32; N], y: f32, near: &Near) -> [f32; N] {
        let dy = y - self.hero.y;
        let ahead = xs.map(|x| x - self.hero.x);
        let away = ahead.map(|dx| root(dx * dx + dy * dy));
        let radius = self.radius as f32;
        let clear = (radius - EDGE).max(0.);
        let mut shade = away.map(|away| FOG_DIM as f32 * smooth(clear, radius, away));
        if let Some(side) = self.beam.filter(|_| near.beam) {
            let (side, edge, end) = (side as f32, BEAM, beam_length());
            for ((shade, dx), away) in shade.iter_mut().zip(ahead).zip(away) {
                let along = if away > 0.5 { dx / away * side } else { 1. };
                let lit =
                    smooth(edge - 0.06, edge + 0.02, along) * (1. - smooth(end - 40., end, away));
                *shade *= 1. - lit;
            }
        }
        if let Some([from, high, to, low]) = self.home.filter(|_| near.home) {
            let dy = (high - y).max(y - low).max(0.);
            for (shade, x) in shade.iter_mut().zip(xs) {
                let dx = (from - x).max(x - to).max(0.);
                *shade *= smooth(0., EDGE, root(dx * dx + dy * dy));
            }
        }
        if let Some((at, radius, power)) = self.fire.filter(|_| near.fire) {
            let dy = y - at.y;
            for (shade, x) in shade.iter_mut().zip(xs) {
                let dx = x - at.x;
                *shade *= 1. - power * (1. - smooth(0.6 * radius, radius, root(dx * dx + dy * dy)));
            }
        }
        shade
    }
}

fn beam_length() -> f32 {
    (FLASHLIGHT_REACH as f32 + 0.5) * SIDE
}

/// Разведана ли клетка. За краем мира неизвестность.
fn seen(explored: &[u8], x: i32, y: i32) -> bool {
    let inside = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
    inside && explored[y as usize * WIDTH + x as usize] != 0
}

/// Клетка чёрная целиком: ни она, ни её соседи не разведаны. Рисовать в ней нечего.
pub fn hides(explored: &[u8], x: i32, y: i32) -> bool {
    !(y - 1..=y + 1).any(|y| (x - 1..=x + 1).any(|x| seen(explored, x, y)))
}

/// Как освещена клетка разведанного мира.
enum Zone {
    /// Одинаково вся.
    Even(f32),
    /// По ней идёт только край круга обзора.
    Rim,
    /// Рядом край двора, луч фонарика или зарево, каждая точка считается по формуле.
    Mixed(Near),
}

/// Что из этого рядом с клеткой: остальное до неё не достаёт, и считать его незачем.
struct Near {
    home: bool,
    beam: bool,
    fire: bool,
}

impl Near {
    const ALL: Self = Self {
        home: true,
        beam: true,
        fire: true,
    };
}

struct Rim {
    from: f32,
    scale: f32,
    light: [f32; Self::STEPS],
}

impl Rim {
    const STEPS: usize = 1024;

    fn at(&self, dx: f32, dy: f32) -> f32 {
        let step = (dx * dx + dy * dy - self.from) * self.scale;
        self.light[whole(step.clamp(0., Self::STEPS as f32 - 1.)) as usize]
    }
}

/// Гасит клетку к неразведанным соседям: разведанность точки — между серединами клеток,
/// как у фильтра текстуры. `around` — столбцы слева направо, в каждом клетки сверху вниз.
fn soften(light: &mut Cell, around: &[[f32; 3]; 3]) {
    let place = |at: usize| {
        let first = at / (TILE as usize / 2);
        (first, (at as f32 + 8.5) / SIDE - first as f32)
    };
    for (v, row) in light.iter_mut().enumerate() {
        let (first, down) = place(v);
        let line = around.map(|column| {
            let [above, below] = [column[first], column[first + 1]];
            above + (below - above) * down
        });
        for (u, light) in row.iter_mut().enumerate() {
            let (first, right) = place(u);
            *light *= line[first] + (line[first + 1] - line[first]) * right;
        }
    }
}

/// Корень для рисунка: пять верных знаков без системной библиотеки.
fn root(x: f32) -> f32 {
    let mut inverse = f32::from_bits(0x5f37_59df - (x.to_bits() >> 1));
    for _ in 0..2 {
        inverse *= 1.5 - 0.5 * x * inverse * inverse;
    }
    x * inverse
}

/// Ближайшее целое к числу от нуля до двух миллионов: дробь вытесняется из f32 сложением.
/// Обычное приведение `as` проверяет края и не даёт считать точки пачками.
fn whole(x: f32) -> u32 {
    const SHIFT: f32 = 8_388_608.;
    (x + SHIFT).to_bits() - SHIFT.to_bits()
}

/// Точка кадра, в которой осталось столько света, в долях от 256.
fn dim(dot: u32, light: u32) -> u32 {
    let pair = |mask: u32, half: u32| (((dot & mask) * light + half) >> 8) & mask;
    0xff00_0000 | pair(0x00ff_00ff, 0x0080_0080) | pair(0x0000_ff00, 0x0000_8000)
}

#[test]
fn the_beam_is_as_wide_as_the_flashlight() {
    use crate::{catalog::balance::FLASHLIGHT_HALF_ANGLE, math::sin};
    let right = core::f64::consts::FRAC_PI_2;
    assert_eq!(BEAM, sin(right - FLASHLIGHT_HALF_ANGLE.to_radians()) as f32);
}
