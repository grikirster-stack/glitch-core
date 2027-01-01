//! Программный шейдер неба: те же слои и формулы, что в `SkyBackdrop.SHADER_CODE`, но по рядам.

use super::{
    far::{DARK, HILL, LIGHT, ON_DARK, OWL, SLEEPY, SPARK},
    hash, Hour, Sky, FARTHEST,
};
use crate::{
    art::pal,
    catalog::Rgba,
    math::{floor, pow, sin, smooth},
    pixels::Image,
};
use alloc::{vec, vec::Vec};
use core::array::from_fn;

/// Сторона клетки мира в пикселях.
const TILE: i32 = 16;
/// Уровень моря в пикселях мира: к нему привязан горизонт.
const SEA: f32 = 832.;
/// Доли сдвига камеры: горизонт — вверх и вниз, дали, деревья и споры — вбок.
const HORIZON: f32 = 0.3;
const FAR: f32 = 0.12;
const MIDDLE: f32 = 0.3;
const SPORES: f32 = 0.5;
/// Ступени градиента и дизеринг Байера 4 × 4 между ними, в шестнадцатых долях.
const STEPS: f32 = 7.;
const BAYER: [[u8; 4]; 4] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]];
/// Сторона квадрата, в котором плавает не больше одной споры.
const SPORE: i32 = 22;
/// Свет в окне далёкого дома.
const LAMP: Rgba = Rgba::rgb(1., 0.82, 0.44);
/// Полосы луны: чётные, нечётные и одна тёплая.
const STRIPES: [Rgba; 3] = [
    Rgba::rgb(0.851, 0.765, 0.863),
    Rgba::rgb(0.765, 0.651, 0.788),
    Rgba::rgb(0.91, 0.725, 0.659),
];

fn chance(x: i32, y: i32, salt: u32) -> f32 {
    hash(x, y, salt) as f32 / 65535.
}

/// Точка кадра 0xFFRRGGBB.
fn dot(color: Rgba) -> u32 {
    let byte = |part: f32| (part * 255. + 0.5) as u8;
    u32::from_be_bytes([255, byte(color.r), byte(color.g), byte(color.b)])
}

/// Кладёт цвет поверх точки.
pub(super) fn over(dot_below: &mut u32, color: Rgba, share: f32) {
    let below = Rgba::opaque(*dot_below & 0xff_ffff);
    *dot_below = dot(below.lerp(color, share.into()));
}

/// Звёзды неба. Место каждой от размера кадра не зависит, поэтому ищем их раз и с запасом: пока камера едет, кадр
/// меняется каждый миг.
#[derive(Default)]
pub(super) struct Stars {
    /// Место звезды и её яркость, ряд за рядом.
    all: Vec<(i32, i32, f32)>,
    /// В каком кадре их искали.
    size: (i32, i32),
}

/// У звезды число места меньше: 0,09 % точек.
const RARE: u32 = 59;
const BLOCK: usize = 16;

impl Stars {
    /// Найти звёзды кадра такого размера, если их ещё не искали.
    pub fn cover(&mut self, (width, height): (i32, i32)) {
        if width <= self.size.0 && height <= self.size.1 {
            return;
        }
        // Кадр вырос — вырастет и ещё.
        let spare = |side: i32, limit: i32| side.max((side * 2).min(limit));
        self.size = (spare(width, FARTHEST.0), spare(height, FARTHEST.1));
        self.all.clear();
        for y in 0..self.size.1 {
            for first in (0..self.size.0).step_by(BLOCK) {
                // Звезда — одна точка из тысячи. Шестнадцать соседних процессор проверяет разом.
                let near: [u32; BLOCK] = from_fn(|i| hash(first + i as i32, y, 5));
                if near.iter().fold(u32::MAX, |low, &n| low.min(n)) >= RARE {
                    continue;
                }
                let block = first..(first + BLOCK as i32).min(self.size.0);
                let stars = block.filter(|&x| hash(x, y, 5) < RARE);
                self.all
                    .extend(stars.map(|x| (x, y, 0.35 + chance(x, y, 6) * 0.65)));
            }
        }
    }

    /// Звёзды кадра такой ширины, ряд за рядом.
    fn of(&self, width: i32) -> impl Iterator<Item = &(i32, i32, f32)> {
        self.all.iter().filter(move |star| star.0 < width)
    }
}

impl Sky {
    /// Рисует верхние `rows` рядов кадра, ниже неба не видно. `corner` — левый верхний угол
    /// кадра в мире, `seconds` — время, по нему мерцают звёзды и плывут споры.
    pub fn draw(&self, pixels: &mut [u32], rows: i32, (left, top): (i32, i32), seconds: f64) {
        let (width, height) = self.size;
        let (left, top) = (left as f32, top as f32);
        let Hour { phase, colors, .. } = self.hour;
        let [_, _, _, _, hills, ..] = colors;
        let anchor = height as f32 * 0.5;
        let horizon = floor((anchor + (SEA - (top + anchor)) * HORIZON).into());
        let (far, trees) = (self.far_tones(), self.tree_tones());
        let drift = |share: f32| floor((left * share).into());
        debug_assert!(
            pixels.len() >= (width * height) as usize,
            "небо не от этого кадра"
        );
        // Косо нарисованное на миг небо лучше закрывшейся игры.
        let fits = pixels.len() as i32 / width.max(1);
        let rows = rows.clamp(0, height.min(fits));
        let mut stars = self.stars.of(width).peekable();
        let mut round = self.round.iter().peekable();
        for y in 0..rows {
            let line = &mut pixels[(y * width) as usize..][..width as usize];
            let above = horizon - y;
            if above <= 0 {
                line.fill(dot(hills));
            } else {
                let steps = self.gradient(y, horizon);
                let (fours, rest) = line.as_chunks_mut();
                fours.fill(steps);
                rest.copy_from_slice(&steps[..rest.len()]);
                while let Some(&(x, _, shine)) = stars.next_if(|star| star.1 <= y) {
                    let turn = seconds * f64::from(1. + shine) + f64::from(x) * 0.3;
                    let shine = phase[2] * shine * (0.65 + 0.35 * sin(turn) as f32);
                    if phase[2] > 0.01 {
                        over(&mut line[x as usize], Rgba::rgb(0.96, 0.9, 0.81), shine);
                    }
                }
                self.sun_row(line, y);
                match &self.murra {
                    Some(murra) => self.murra_row(line, y, murra),
                    None => self.moon_row(line, y),
                }
                while let Some(&(x, _, color, share)) = round.next_if(|dot| dot.1 <= y) {
                    over(&mut line[x as usize], color, share);
                }
            }
            // Дали стоят на горизонте, деревья чуть ниже него.
            self.far.row(line, above, drift(FAR), &far);
            self.middle.row(line, above + 6, drift(MIDDLE), &trees);
        }
        if let Some(grove) = &self.grove {
            grove.draw(pixels, rows, self.size, horizon);
        }
        self.spores(pixels, rows, (left, top), seconds);
    }

    /// Четыре соседние точки ряда: дальше узор повторяется.
    fn gradient(&self, y: i32, horizon: i32) -> [u32; 4] {
        let [top, low, ..] = self.hour.colors;
        let share = f64::from(y) / f64::from(horizon.max(1));
        let place = pow(share.clamp(0., 1.), 1.25) as f32;
        BAYER[(y & 3) as usize].map(|part| {
            let step = floor((place * STEPS + f32::from(part) / 16. - 0.5).into());
            let step = (step as f32 / STEPS).clamp(0., 1.);
            dot(top.lerp(low, step.into()))
        })
    }

    /// Белый квадратик с крестом и ступенчатым ореолом.
    fn sun_row(&self, line: &mut [u32], y: i32) {
        let (x, middle) = self.hour.sun;
        let light = 1. - self.hour.phase[2];
        let down = (y - middle).abs();
        if light <= 0. || down >= 16 {
            return;
        }
        for x in (x - 15).max(0)..(x + 16).min(line.len() as i32) {
            let across = (x - self.hour.sun.0).abs();
            let (color, share) = if across <= 2 && down <= 2 {
                (Rgba::rgb(1., 0.973, 0.91), light)
            } else if across <= 3 && down <= 1 || across <= 1 && down <= 3 {
                (Rgba::rgb(1., 0.94, 0.816), light)
            } else {
                let step = across.max(down) / 2 * 2;
                let fade = 1. - step as f32 / 16.;
                (Rgba::rgb(1., 0.95, 0.85), light * 0.32 * fade)
            };
            over(&mut line[x as usize], color, share);
        }
    }

    /// Полосатая луна во всю треть неба, клетками 2 × 2. На каждый ряд клеток — точки кадра
    /// и место первой из них.
    pub(super) fn paint_moon(&self) -> Vec<(usize, Vec<u32>)> {
        let (width, height) = (self.size.0 as f32, self.size.1 as f32);
        let (middle, radius) = ([width * 0.78, height * 0.28], height * 0.36);
        let ([day, dusk, night], sky) = (self.hour.phase, self.hour.colors[0]);
        let light = day + dusk * 0.75 + night * 0.35;
        let place = |cell: i32, middle: f32| ((cell * 2 + 1) as f32 - middle) / radius;
        let shaded = |stripe: Rgba, u: f32| {
            let mut color = stripe.lerp(sky, ((-u - 0.15) * 1.4).clamp(0., 0.8).into());
            if u > 0.55 {
                color = color.lerp(Rgba::rgb(1., 0.69, 0.478), (0.5 * dusk).into());
            }
            dot(color.lerp(sky, (1. - light).into()))
        };
        // Утром и вечером луну перерисовывают по нескольку раз в секунду, а цвет у неё зависит только от столбца
        // и полосы. Поэтому его считаем по столбцам, а не по точкам.
        let columns = (0..(self.size.0 + 1) / 2).map(|cell| (cell, place(cell, middle[0])));
        let columns = columns.filter(|(_, u)| u * u <= 1.).map(|(cell, u)| {
            let wave = sin(f64::from(u * 3.)) as f32 * 0.6;
            (cell, u * u, wave, STRIPES.map(|stripe| shaded(stripe, u)))
        });
        let columns: Vec<_> = columns.collect();
        let row = |row| {
            let v = place(row, middle[1]);
            // Круг выпуклый: его клетки в ряду идут подряд.
            let inside = |(_, square, ..): &(i32, f32, f32, [u32; 3])| square + v * v <= 1.;
            let Some(from) = columns.iter().position(inside) else {
                return (0, Vec::new());
            };
            let to = columns
                .iter()
                .rposition(inside)
                .map_or(from, |last| last + 1);
            let mut dots = vec![0; (to - from) * 2];
            let (pairs, _) = dots.as_chunks_mut::<2>();
            for (pair, (_, _, wave, colors)) in pairs.iter_mut().zip(&columns[from..to]) {
                let band = floor(((v + 1.) * 5. + wave).into());
                let stripe = match band {
                    6 => 2,
                    _ => (band % 2 != 0) as usize,
                };
                *pair = [colors[stripe]; 2];
            }
            let first = columns[from].0 * 2;
            dots.truncate((self.size.0 - first) as usize);
            (first as usize, dots)
        };
        (0..(self.size.1 + 1) / 2).map(row).collect()
    }

    fn moon_row(&self, line: &mut [u32], y: i32) {
        let (first, dots) = &self.moon.0[y as usize / 2];
        line[*first..][..dots.len()].copy_from_slice(dots);
    }

    /// Мурра на небе звезды. Днём она бледная, как луна, а ночью видно и ушки. Висит она левее карты и кнопок телефона.
    fn murra_row(&self, line: &mut [u32], y: i32, murra: &Image) {
        /// Где на ней двор котика, точек от середины, и насколько виден его свет.
        const YARD: (i32, i32) = (-9, 7);
        const GLOW: [f32; 4] = [1., 0.75, 0.3, 0.12];
        let (width, height) = (f64::from(self.size.0), f64::from(self.size.1));
        let left = floor(width * 0.65) - murra.width / 2;
        let row = y - (floor(height * 0.23) - murra.height / 2);
        if !(0..murra.height).contains(&row) {
            return;
        }
        let [day, dusk, _] = self.hour.phase;
        let share = 1. - 0.35 * day - 0.15 * dusk;
        for x in 0..murra.width {
            let color = murra.get(x, row);
            let place = usize::try_from(left + x).ok();
            if let Some(dot) = place.and_then(|x| line.get_mut(x)).filter(|_| color.a > 0.) {
                over(dot, color, share);
                let aside = (x - murra.width / 2 - YARD.0).abs();
                let gap = aside.max((row - murra.height / 2 - YARD.1).abs());
                if let Some(glow) = GLOW.get(gap as usize).filter(|_| self.yard > 0.) {
                    over(dot, LAMP, glow * self.yard);
                }
            }
        }
    }

    /// Цвет далей по тону маски. Окна города загораются в сумерках.
    fn far_tones(&self) -> Tones {
        let Hour {
            phase,
            night,
            colors: [_, _, light, dark, hills, ..],
            ..
        } = self.hour;
        let lit = (phase[2] + phase[1] * 0.7).clamp(0., 1.);
        // Сонные окна к середине ночи гаснут и под утро загораются снова.
        let awake = 1. - smooth(0.3, 0.42, night) + smooth(0.86, 0.94, night);
        let window = |wall: Rgba, lit: f32| wall.lerp(LAMP, (lit * 0.9).into());
        let mut tones = Tones::default();
        tones.set(HILL, hills);
        tones.set(LIGHT, light);
        tones.set(DARK, dark);
        tones.set(OWL, window(light, lit));
        tones.set(SLEEPY, window(light, lit * awake));
        tones.set(OWL + ON_DARK, window(dark, lit));
        tones.set(SLEEPY + ON_DARK, window(dark, lit * awake));
        tones
    }

    fn tree_tones(&self) -> Tones {
        let Hour { phase, colors, .. } = self.hour;
        let [.., tree, side] = colors;
        let mut tones = Tones::default();
        tones.set(HILL, tree);
        tones.set(LIGHT, side);
        tones.set(SPARK, tree.lerp(pal::BIO, (phase[1] + phase[2]).into()));
        tones
    }

    /// Квадратики спор медленно плывут вниз и влево, ночью светятся.
    fn spores(&self, pixels: &mut [u32], rows: i32, (left, top): (f32, f32), seconds: f64) {
        let [day, dusk, night] = self.hour.phase;
        let (width, time) = (self.size.0, seconds as f32);
        let whole = |value: f32| floor(value.into());
        let shift = [
            whole(left * SPORES) + whole(-time * 3.),
            whole(top * SPORES) + whole(time * 1.6),
        ];
        let first = shift.map(|shift| shift.div_euclid(SPORE));
        for cell_y in first[1]..=(shift[1] + rows).div_euclid(SPORE) {
            for cell_x in first[0]..=(shift[0] + width).div_euclid(SPORE) {
                let kind = chance(cell_x, cell_y, 31);
                if kind >= 0.3 {
                    continue;
                }
                let place = |salt| (chance(cell_x, cell_y, salt) * 20.) as i32 + 1;
                let sway = sin(f64::from(time * 0.7 + kind * 40.)) as f32 * 1.5;
                let inside = place(32) + whole(sway);
                let x = cell_x * SPORE + inside - shift[0];
                let y = cell_y * SPORE + place(33) - shift[1];
                // Качнулась за край своего квадрата — не видна.
                let seen = (0..SPORE).contains(&inside);
                if !seen || !(0..width).contains(&x) || !(0..rows).contains(&y) {
                    continue;
                }
                let below = &mut pixels[(y * width + x) as usize];
                over(below, Rgba::rgb(1., 0.97, 0.9), 0.55 * (day + dusk * 0.5));
                let glow = (0.55 + kind * 1.3) * (night + dusk * 0.5);
                over(below, pal::BIO, glow);
            }
        }
    }

    /// Оттенки задней стены в этот час: от основы к тени и те же в щербине.
    pub(super) fn wall_shades(&self) -> [[[u32; 2]; 256]; 3] {
        let light = self.hour.ambient;
        self.walls.map(|[base, dark]| {
            from_fn(|step| {
                let shade = base.lerp(dark, step as f64 / 255. * 0.8);
                [1., 0.7].map(|k| {
                    let [r, g, b] = [shade.r * light.r, shade.g * light.g, shade.b * light.b];
                    dot(Rgba::rgb(r * k, g * k, b * k))
                })
            })
        })
    }

    /// Задняя стена пещеры в клетке. `depth` — слой мира из `View::depth_at`.
    pub fn wall(&self, (x, y): (i32, i32), depth: usize) -> [u32; 256] {
        // Доли из шейдера в шестнадцати битах хэша: 8 % щербин, 0,3 % нитей мицелия.
        const CRACKS: u32 = 5243;
        const THREADS: u32 = 197;
        let (left, top) = (x * TILE, y * TILE);
        let shades = &self.shades[depth];
        let mut dots = [0; 256];
        for v in 0..TILE / 2 {
            for u in 0..TILE / 2 {
                let place = (left / 2 + u, top / 2 + v);
                let shade = hash(place.0 >> 1, place.1 >> 1, 241) / 257;
                let crack = hash(place.0, place.1, 242) < CRACKS;
                let color = shades[shade as usize][usize::from(crack)];
                let first = (v * 2 * TILE + u * 2) as usize;
                dots[first..first + 2].fill(color);
                dots[first + TILE as usize..][..2].fill(color);
            }
        }
        // Нити светятся сами, у поверхности их нет.
        let Some(glow) = [None, Some(pal::M_GLOW), Some(pal::D_GLOW)][depth] else {
            return dots;
        };
        for (i, dot_below) in (0..).zip(&mut dots) {
            if hash(left + i % TILE, top + i / TILE, 243) < THREADS {
                *dot_below = dot(glow);
            }
        }
        dots
    }
}

/// Цвет для каждого тона маски.
#[derive(Default)]
pub(super) struct Tones([u32; 16]);

impl Tones {
    fn set(&mut self, tone: u8, color: Rgba) {
        self.0[usize::from(tone / 20)] = dot(color);
    }
}

impl super::Mask {
    /// Ряд силуэтов в `above` точках над его подножием.
    fn row(&self, line: &mut [u32], above: i32, shift: i32, tones: &Tones) {
        if !(1..=self.height).contains(&above) {
            return;
        }
        let shift = shift.rem_euclid(self.width);
        for &(start, length, tone) in &self.runs[(self.height - above) as usize] {
            let color = tones.0[usize::from(tone / 20)];
            // Полоса повторяется, пока не кончится кадр.
            for from in (start - shift..line.len() as i32).step_by(self.width as usize) {
                let to = (from + length).clamp(0, line.len() as i32);
                line[from.clamp(0, to) as usize..to as usize].fill(color);
            }
        }
    }
}
