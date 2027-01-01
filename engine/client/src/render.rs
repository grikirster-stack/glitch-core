//! Пиксельный пейзаж Мурры. Вся анимация привязана к шагу мира, включая
//! облака, блики и огни. Два снимка в один и тот же момент совпадут.

use crate::{screen::STAGE, title, Action, BUTTONS};
use mur_glitch_core::episode::{World, AIR, CELL as TILE, COLS, DIRT, ROWS, STONE};

const INK: u32 = 0x221b36;
const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;
const IVORY: u32 = 0xfff4d0;

pub(crate) fn draw(
    scene: &mut Canvas,
    world: &World,
    pressed: impl Fn(Action) -> bool,
    message: Option<&str>,
) {
    let time = (world.tick % 65536) as i32;
    scene.sky(time);
    scene.valley(time);
    for y in 0..ROWS {
        for x in 0..COLS {
            let tile = world.tile(x, y);
            if tile != AIR {
                let top = world.tile(x, y - 1) == AIR;
                let grass = top && tile == DIRT && world.water(x, y - 1) == 0;
                scene.ground(x * TILE, y * TILE, tile, top, grass);
            } else {
                let level = world.water(x, y);
                if level != 0 {
                    let top = level != 8 || world.water(x, y - 1) == 0;
                    scene.water(x * TILE, y * TILE, level, top, time);
                }
            }
        }
    }

    let walking = pressed(Action::Left) != pressed(Action::Right);
    scene.cat(world, time, walking);
    let (x, y) = world.target();
    let target = world.tile(x, y);
    let can_place = target == AIR && world.blocks > 0;
    if target == DIRT || can_place {
        scene.sight(
            x * TILE,
            y * TILE,
            if can_place { MINT } else { GOLD },
            time,
        );
    }
    scene.counter(world.blocks);
    for (action, cx, cy) in BUTTONS {
        let color = match action {
            // Чужой файл принимает атлас.
            Action::File => continue,
            Action::Atlas => title::MINT,
            Action::Dig if target == DIRT => title::GOLD,
            Action::Place if can_place => title::MINT,
            Action::Save => match message {
                Some("OK") => title::MINT,
                Some(_) => 0xff786f,
                None => title::TEXT,
            },
            _ => title::TEXT,
        };
        scene.button(cx, cy, action, pressed(action), color, message);
    }
}

// Оттенок конкретной клетки не зависит от того, в каком порядке рисуем мир.
fn grain(x: i32, y: i32) -> i32 {
    let n = (x as u32).wrapping_mul(0x9e3779b1) ^ (y as u32).wrapping_mul(0x85ebca77);
    let m = (n ^ (n >> 16)).wrapping_mul(0xc2b2ae3d);
    ((m ^ (m >> 13)) & 0x7fff) as i32
}

pub(super) fn blend(a: u32, b: u32, k: i32) -> u32 {
    let k = k.clamp(0, 256) as u32;
    let pair = |mask| (((a & mask) * (256 - k) + (b & mask) * k) >> 8) & mask;
    pair(0xff00ff) | pair(0x00ff00)
}

/// Кадр или его часть: точки ряд за рядом. За свой край рисунок не выходит.
pub(super) struct Canvas<'a> {
    dots: &'a mut [u32],
    /// Сколько точек от ряда до ряда. У части кадра ряд в памяти длиннее её самой.
    pitch: usize,
    pub size: (i32, i32),
    pub lang: crate::tr::Lang,
}

impl<'a> Canvas<'a> {
    pub fn new(dots: &'a mut [u32], size: (i32, i32)) -> Self {
        let pitch = size.0 as usize;
        assert_eq!(dots.len(), pitch * size.1 as usize, "кадр другого размера");
        Self {
            dots,
            pitch,
            size,
            lang: Default::default(),
        }
    }

    /// Все точки кадра подряд. У части их так не взять.
    pub fn whole(&mut self) -> &mut [u32] {
        debug_assert_eq!(self.pitch, self.size.0 as usize);
        self.dots
    }

    /// Где первая точка холста лежит в памяти и через сколько точек следующий ряд: так проверки узнают, какая это
    /// часть кадра.
    #[cfg(test)]
    pub fn start(&self) -> (usize, usize) {
        (self.dots.as_ptr() as usize, self.pitch)
    }

    /// Прямоугольник кадра со своим началом. Он целиком внутри.
    pub fn part(&mut self, (x, y): (i32, i32), size: (i32, i32)) -> Canvas<'_> {
        debug_assert!(x >= 0 && y >= 0 && x + size.0 <= self.size.0 && y + size.1 <= self.size.1);
        Canvas {
            dots: &mut self.dots[y as usize * self.pitch + x as usize..],
            pitch: self.pitch,
            size,
            lang: self.lang,
        }
    }

    /// Нарисовать кусок кадра и проявить его на `share` из 256: так плашка появляется и гаснет. Чего рисунок не коснулся,
    /// остаётся как было.
    pub fn faded(
        &mut self,
        at: (i32, i32),
        size: (i32, i32),
        share: i32,
        draw: impl FnOnce(&mut Canvas<'_>),
    ) {
        let mut part = self.part(at, size);
        let mut under = Vec::new();
        if share < 256 {
            under.reserve_exact((size.0 * size.1) as usize);
            (0..size.1).for_each(|y| under.extend_from_slice(part.row(y)));
        }
        draw(&mut part);
        for (y, row) in (0..).zip(under.chunks_exact(size.0 as usize)) {
            for (dot, &old) in part.row(y).iter_mut().zip(row) {
                if *dot != old {
                    *dot = 0xff000000 | blend(old, *dot, share);
                }
            }
        }
    }

    /// Точки одного ряда. Он внутри кадра.
    pub fn row(&mut self, y: i32) -> &mut [u32] {
        let from = y as usize * self.pitch;
        &mut self.dots[from..from + self.size.0 as usize]
    }

    /// Кнопка светится под пальцем, край ярче середины. `share` — насколько, от нуля до единицы.
    pub fn shine(&mut self, (x, y, wide, tall): title::Rect, share: f32) {
        const EDGE: u32 = 0xeafff8;
        self.tint(
            (x + 1, y + 1),
            (wide - 2, tall - 2),
            title::MINT,
            0.34 * share,
        );
        // Углы у кнопок скруглены.
        for (at, size) in [
            ((x + 2, y), (wide - 4, 1)),
            ((x + 2, y + tall - 1), (wide - 4, 1)),
            ((x, y + 2), (1, tall - 4)),
            ((x + wide - 1, y + 2), (1, tall - 4)),
        ] {
            self.tint(at, size, EDGE, 0.9 * share);
        }
    }

    /// Растянуть картинку на весь кадр без сглаживания: её точка занимает `scale` точек кадра.
    pub fn stretch(&mut self, picture: &[u32], (wide, tall): (i32, i32), scale: f64) {
        let place = |at: i32, side: i32| {
            let place = (f64::from(at) + 0.5) / scale;
            (place as i32).min(side - 1) as usize
        };
        let columns: Vec<_> = (0..self.size.0).map(|x| place(x, wide)).collect();
        let mut ready = usize::MAX;
        for y in 0..self.size.1 {
            let from = place(y, tall);
            if from == ready {
                // Тот же ряд картинки, что и строкой выше.
                let above = (y - 1) as usize * self.pitch;
                self.dots
                    .copy_within(above..above + columns.len(), above + self.pitch);
                continue;
            }
            ready = from;
            let picture = &picture[from * wide as usize..][..wide as usize];
            for (dot, &column) in self.row(y).iter_mut().zip(&columns) {
                *dot = picture[column];
            }
        }
    }

    /// Нарисовать поверх вдвое более подробного кадра слой обычных точек, каждая из них — квадрат два на два.
    /// `layer` — место под слой.
    pub fn draw_coarse(&mut self, layer: &mut Vec<u32>, draw: impl FnOnce(&mut Canvas<'_>)) {
        const BLOCK: usize = 32;
        let (wide, tall) = (self.size.0 / 2, self.size.1 / 2);
        layer.resize((wide * tall) as usize, 0);
        // Сквозь полупрозрачную плашку виден мир: от каждого квадрата берём по точке. Рисунок ставит точки
        // непрозрачными, а у этих верхнего байта нет — по нему и видно, чего он не коснулся.
        for (y, line) in (0..).zip(layer.chunks_exact_mut(wide as usize)) {
            let (squares, _) = self.row(2 * y).as_chunks::<2>();
            for (dot, [corner, _]) in line.iter_mut().zip(squares) {
                *dot = corner & 0xff_ffff;
            }
        }
        let mut canvas = Canvas::new(layer, (wide, tall));
        canvas.lang = self.lang;
        draw(&mut canvas);
        for (y, line) in (0..).zip(layer.chunks_exact(wide as usize)) {
            for (x, block) in (0..).step_by(2 * BLOCK).zip(line.chunks(BLOCK)) {
                // Плашки и кнопки занимают малую часть кадра. Где их нет, мир уже на месте.
                if block.iter().fold(0, |all, dot| all | dot) >> 24 == 0 {
                    continue;
                }
                for v in [2 * y, 2 * y + 1] {
                    let (squares, _) = self.row(v)[x..].as_chunks_mut::<2>();
                    for (square, &dot) in squares.iter_mut().zip(block) {
                        if dot >> 24 != 0 {
                            *square = [dot; 2];
                        }
                    }
                }
            }
        }
    }
}

impl Canvas<'_> {
    pub(super) fn rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: u32) {
        #[cfg(test)]
        crate::text::Label::cover((self.start(), (x, y, w, h)));
        let left = x.max(0);
        let right = (x + w).min(self.size.0);
        if left >= right {
            return;
        }
        for row in y.max(0)..(y + h).min(self.size.1) {
            self.row(row)[left as usize..right as usize].fill(color | 0xff000000);
        }
    }

    fn oval(&mut self, x: i32, y: i32, rx: i32, ry: i32, color: u32) {
        for j in -ry..=ry {
            let span = ((ry * ry - j * j) * rx * rx).isqrt() / ry;
            self.rect(x - span, y + j, 2 * span + 1, 1, color);
        }
    }

    pub(super) fn spark(&mut self, x: i32, y: i32, color: u32) {
        self.rect(x - 2, y, 5, 1, color);
        self.rect(x, y - 2, 1, 5, color);
    }

    fn glow(&mut self, x: i32, y: i32, r: i32) {
        let across = (x - r).max(0)..(x + r + 1).min(self.size.0);
        for v in (y - r).max(0)..(y + r + 1).min(self.size.1) {
            let row = self.row(v);
            for u in across.clone() {
                let d = (x - u).pow(2) + (y - v).pow(2);
                if d < r * r {
                    let k = 12 - (12 * d) / (r * r);
                    let p = &mut row[u as usize];
                    *p = 0xff000000 | blend(*p, GOLD, k * k);
                }
            }
        }
    }

    fn sky(&mut self, t: i32) {
        let (wide, tall) = STAGE.size;
        for y in (0..tall).step_by(2) {
            let ink = if y < 100 {
                blend(0x392f73, 0xcd769a, y * 256 / 100)
            } else {
                blend(0xcd769a, 0xffcb8b, (y - 100) * 3)
            };
            self.rect(0, y, wide, 2, ink);
        }
        for i in 0..94 {
            let x = grain(i, 14) % wide;
            let y = grain(i, 24) % 108;
            if (i + t / 17) % 17 == 0 {
                self.spark(x, y, IVORY);
            } else {
                self.rect(x, y, 1 + i % 2, 1 + i % 2, 0xf5c1ce);
            }
        }

        // Газовый гигант. Ветры в соседних широтах идут волнами.
        let (cx, cy, r): (i32, i32, i32) = (472, 78, 57);
        for dy in (-r..=r).step_by(2) {
            let w = (r * r - dy * dy).isqrt();
            for dx in (-w..=w).step_by(2) {
                let band = (dy + (dx * dx / 460) - dx / 8).rem_euclid(39);
                let shade = match band {
                    0..=3 => 0xffcdac,
                    4..=13 => 0xee9eb3,
                    14..=20 => 0xfcb8ab,
                    21..=25 => 0xe589ac,
                    _ => 0xf6acb4,
                };
                let wash = (dx - dy + 17).max(0);
                self.rect(cx + dx, cy + dy, 2, 2, blend(shade, 0x8c5795, wash * 2));
            }
        }
        self.oval(391, 51, 9, 9, 0xc189af);
        self.oval(389, 49, 7, 7, 0xffcba6);
        for i in 0..15 {
            let x = (grain(i, 1) + t / 16 * (1 + i % 2)) % 800 - 120;
            let y = 64 + grain(i, 2) % 82;
            let color = blend(0xc47aa1, 0xffc099, (y - 64) * 3);
            self.rect(x, y, 39 + i % 6 * 11, 3, color);
            self.rect(x + 11, y - 3, 24 + i % 5 * 7, 3, color);
            self.rect(x + 22, y - 6, 13 + i % 4 * 5, 3, color);
            self.rect(x - 10, y + 5, 28, 1, color);
        }
    }

    fn valley(&mut self, t: i32) {
        // Ближние откосы темнее. Силуэт холма рисуем полосами в два пикселя.
        for (layer, base, shade) in [(0, 167, 0xc77f92), (1, 195, 0x965c82), (2, 222, 0x594773)] {
            let height = |n| grain(n + 17, layer + 71) % 32;
            for x in (0..STAGE.size.0).step_by(2) {
                let p = x / 64;
                let h = (height(p) * (64 - x % 64) + height(p + 1) * (x % 64)) / 64;
                let y = base - h - grain(x / 4, layer) % 3;
                self.rect(x, y, 2, STAGE.size.1 - y, shade);
                if x % 18 == 0 && layer > 0 {
                    let r = 3 + grain(x, layer) % 7;
                    self.rect(x - 1, y - r * 2, 3, r * 2 + 4, shade);
                    self.oval(x, y - r * 2, r + 2, r, shade);
                }
            }
        }
        self.tower(t);
        // Группы деревьев на берегу оставляют просвет в центре сцены.
        for x in [9, 40, 65, 161, 185, 201, 426, 454, 543, 574, 598, 633] {
            let r = 10 + grain(x, 45) % 20;
            let y = 216 - r * 2;
            let shade = 0x493961;
            self.rect(x - 3, y, 6, 252 - y, shade);
            for (dx, dy) in [(r / 2, 2), (-r / 2, 1), (0, -r / 3)] {
                self.oval(x + dx, y + dy, r * 2 / 3, r * 2 / 3, shade);
            }
            self.oval(x - r / 4, y - r / 2, r / 3, r / 4, 0x58416b);
            for i in 0..4 {
                let lx = x + grain(x, i) % (r * 2) - r;
                let ly = y + grain(i, x) % r - r / 2;
                let lit = (i + t / 20) % 4 == 0;
                self.glow(lx, ly, if lit { 7 } else { 4 });
                self.rect(lx - 1, ly - 1, 2, 2, if lit { IVORY } else { GOLD });
            }
        }
    }

    fn tower(&mut self, t: i32) {
        let dark = 0x55395f;
        let edge = 0x74476b;
        let side = 0xa96078;
        // Крыша почты и свет в окнах у подножия башни.
        self.rect(78, 176, 77, 43, dark);
        self.rect(81, 176, 34, 27, edge);
        for i in 0..5 {
            self.rect(74 + i * 2, 176 - i * 2, 42 - i * 2, 2, dark);
        }
        for i in 0..4 {
            self.rect(84 + i * 8, 182, 4, 7, GOLD);
            self.rect(84 + i * 8, 185, 4, 1, dark);
        }
        for i in 0..4 {
            self.rect(116 - i * 2, 120 + i * 15, 20 + i * 4, 25, dark);
            self.rect(121 - i * 2, 120 + i * 15, 14 + i * 4, 15, edge);
            self.rect(132 + i * 2, 120 + i * 15, 4, 15, side);
            self.rect(
                124,
                125 + i * 15,
                3,
                6,
                if i % 2 == 0 { GOLD } else { dark },
            );
        }
        self.rect(124, 79, 2, 24, dark);
        self.rect(126, 81, 12, 6, 0xc55170);
        self.rect(138, 83, 7, 6, 0xe56470);
        self.rect(113, 101, 26, 18, dark);
        self.rect(108, 115, 36, 5, dark);
        self.rect(108, 115, 36, 1, side);
        for i in 0..7 {
            self.rect(110 + i * 2, 101 - i * 2, 32 - i * 4, 2, dark);
            self.rect(124, 101 - i * 2, 18 - i * 2, 2, edge);
        }
        self.rect(117, 104, 18, 10, 0xf2996a);
        self.glow(126, 109, 23 + (t / 12) % 3);
        self.rect(120, 104, 12, 10, GOLD);
        self.rect(124, 105, 4, 8, IVORY);
        // Пунктир световой почты.
        for i in 0..9 {
            let x = 143 + i * 8;
            let y = 107 - i * 2;
            if i == (t / 8) % 9 {
                self.spark(x, y, IVORY);
            } else {
                self.rect(x, y, 2, 1, 0xffcc98);
            }
        }
    }

    fn ground(&mut self, x: i32, y: i32, tile: u8, top: bool, grass: bool) {
        let n = grain(x, y);
        let stone = tile == STONE;
        let (base, shadow, light) = if stone {
            (0x4e456b, 0x332e4e, 0x736283)
        } else {
            (0xa35d59, 0x733e50, 0xd78b68)
        };
        let depth = (y - 230).max(0);
        let shade = |color| blend(color, INK, depth);
        self.rect(x, y, TILE, TILE, shade(blend(base, shadow, n % 70)));
        if stone {
            // Отдельные сколы на плите, швы вразбежку.
            let seam = 4 + n % 11;
            self.rect(x, y, 20, 2, shade(shadow));
            self.rect(x + seam, y, 2, 9, shade(shadow));
            self.rect(x + seam + 2, y + 2, 15 - seam, 1, shade(light));
            self.rect(x + seam - 3, y + 8, 4, 2, shade(shadow));
            self.rect(x + seam - 4, y + 10, 2, 8, shade(shadow));
            self.rect(x + 1, y + 2, seam - 2, 1, shade(light));
        }
        for i in 0..6 {
            let k = grain(x + i, y + 9);
            let u = x + 1 + k % 13;
            let v = y + 2 + grain(y + i, x) % 15;
            self.rect(u, v, 2 + k % 4, 1 + k % 2, shade(shadow));
            self.rect(u + 1, v + 2, 1 + k % 3, 1, shade(light));
        }
        if top {
            self.rect(x, y, TILE, 2, shade(light));
        }
        if grass {
            for i in (0..TILE).step_by(2) {
                let k = grain(x + i, y);
                let h = 3 + k % 4;
                self.rect(x + i, y, 2, h + 2, 0x5a3848);
                self.rect(x + i, y, 2, h, 0x297266);
                self.rect(x + i, y, 2, h - 2, 0x46aa76);
                self.rect(x + i, y, 2, 1 + k % 2, 0xb7e67b);
                if k % 4 == 0 {
                    self.rect(x + i, y - 3, 1, 4, 0x74cd76);
                    self.rect(x + i + 1, y - 4, 1, 2, 0xb7e67b);
                }
            }
            if n % 4 == 1 {
                self.rect(x + 10, y - 7, 1, 7, 0x39a56a);
                self.rect(x + 7, y - 4, 3, 2, 0x86d571);
                self.rect(x + 11, y - 6, 3, 2, 0x77bd6b);
                self.oval(
                    x + 10,
                    y - 9,
                    3,
                    2,
                    if n % 3 == 0 { 0xff807b } else { GOLD },
                );
                self.rect(x + 9, y - 10, 2, 2, IVORY);
            }
        }
    }

    fn water(&mut self, x: i32, y: i32, level: u8, top: bool, t: i32) {
        let h = (i32::from(level) * TILE + 4) / 8;
        let surface = y + TILE - h;
        let water = blend(0x298fc1, 0x283963, (y - 205) * 3);
        self.rect(x, surface, TILE, h, water);
        for i in 0..3 {
            let depth = grain(x + i, y) % h;
            let dx = (grain(y, x + i) + t / 12) % 14;
            self.rect(x + dx, surface + depth, 3 + i, 1, blend(water, MINT, 65));
        }
        if top {
            self.rect(x, surface, TILE, 2, 0x5ddde0);
            let dx = (x * 3 + t / 6) % 18;
            self.rect(x + dx, surface, (20 - dx).min(7), 1, 0xe4ffff);
            if h > 4 {
                self.rect(x, surface + 2, TILE, 2, 0x33b8d5);
            }
        }
    }

    fn cat(&mut self, world: &World, t: i32, walking: bool) {
        let (x, y) = (world.x, world.y);
        let jumping = !world.grounded;
        let step = if walking && !jumping {
            [0, 2, 0, -2][(t / 6 % 4) as usize]
        } else {
            0
        };
        let bob = i32::from(step != 0 || (!jumping && t % 180 < 15));
        let fur = 0xfff6df;
        let spot = 0xb4663f;
        let flip = world.facing;
        if !jumping {
            self.oval(x, y, 11, 2, 0x40394c);
        }
        // Координаты позы даны относительно лап. Влево отражается вся фигура.
        let mut part = |dx: i32, dy: i32, w: i32, h: i32, color: u32| {
            let px = if flip < 0 { -dx - w } else { dx };
            self.rect(x + px, y + dy, w, h, color);
        };
        // Загнутый хвост и маленький рюкзак.
        let tip = if jumping { -2 } else { (t / 17) % 3 - 1 };
        part(-13, -7, 11, 5, INK);
        part(-15, -12 + tip, 5, 9 - tip, INK);
        part(-12, -6, 8, 3, spot);
        part(-14, -11 + tip, 3, 7 - tip, spot);
        part(-14, -11 + tip, 3, 3, fur);
        part(-8, -13 - bob, 6, 9, INK);
        part(-7, -12 - bob, 4, 7, 0xa35a39);
        part(-7, -11 - bob, 3, 2, GOLD);
        let stride = if jumping { 2 } else { step };
        for (dx, lift) in [
            (-4 - stride, i32::from(step < 0)),
            (1 + stride, i32::from(step > 0)),
        ] {
            part(dx, -7 - bob, 5, 7 + bob - lift, INK);
            part(dx + 1, -6 - bob, 3, 5 + bob - lift, fur);
            part(dx + 1, -3 - lift, 3, 2, spot);
        }
        part(-5, -14 - bob, 11, 10, INK);
        part(-4, -13 - bob, 9, 8, fur);
        part(-4, -11 - bob, 3, 4, 0xefbc94);
        part(4, -11 - bob, 4, 6, INK);
        part(5, -10 - bob, 2, 4, fur);
        part(-6, -14 - bob, 13, 3, 0xd73548);
        part(-5, -14 - bob, 9, 1, 0xff6a4d);
        part(2, -13 - bob, 3, 3, GOLD);
        part(2, -13 - bob, 2, 1, IVORY);

        // Маска головы Пятныша. Размер пикселя не зависит от масштаба окна.
        for (row, line) in HEAD.iter().enumerate() {
            for (col, b) in line.bytes().enumerate() {
                let ink = match b {
                    b'#' => INK,
                    b'o' => spot,
                    b'w' => fur,
                    b't' => 0xf5c6a9,
                    b'b' => 0x3d83ab,
                    b'p' => 0xff8192,
                    b'.' => continue,
                    _ => unreachable!(),
                };
                part(col as i32 - 9, row as i32 - 30 - bob, 1, 1, ink);
            }
        }
        if t % 213 >= 207 {
            for dx in [-2, 4] {
                part(dx, -23 - bob, 4, 5, fur);
                part(dx, -20 - bob, 4, 1, INK);
            }
        }
    }

    fn sight(&mut self, x: i32, y: i32, color: u32, t: i32) {
        for (dx, dy) in [(0, 0), (0, 1), (1, 0), (1, 1)] {
            let u = x + dx * 16 - 1;
            let v = y + dy * 16 - 1;
            self.rect(u - 1, v + dy * 4 - 1, 8, 4, INK);
            self.rect(u + dx * 4 - 1, v - 1, 4, 8, INK);
            self.rect(u, v + dy * 4, 6, 2, color);
            self.rect(u + dx * 4, v, 2, 6, color);
        }
        let bounce = [0, 1, 2, 1][(t / 10 % 4) as usize];
        for i in 0..4 {
            self.rect(x + 5 + i, y - 10 + i - bounce, 10 - 2 * i, 4, INK);
            self.rect(x + 6 + i, y - 9 + i - bounce, 8 - 2 * i, 2, color);
        }
    }

    fn counter(&mut self, n: u16) {
        let digits = n.checked_ilog10().unwrap_or(0) as i32 + 1;
        let width = 42 + digits * 12;
        title::panel(self, (10, 11, width, 31), title::BORDER, title::INK);
        self.ground(16, 16, DIRT, true, true);
        let mut num = n;
        for i in 0..digits {
            let code = DIGITS[(num % 10) as usize];
            num /= 10;
            for k in 0..15 {
                if code & (1 << (14 - k)) != 0 {
                    self.rect(
                        42 + (digits - i - 1) * 12 + k % 3 * 3,
                        19 + k / 3 * 3,
                        3,
                        3,
                        title::TEXT,
                    );
                }
            }
        }
    }

    pub(super) fn button(
        &mut self,
        x: i32,
        y: i32,
        action: Action,
        down: bool,
        color: u32,
        message: Option<&str>,
    ) {
        let y = if down { y + 2 } else { y };
        let face = title::shade(down, down);
        title::panel(
            self,
            (x - 22, y - 22, 44, 44),
            if down { title::MINT } else { title::BORDER },
            face,
        );
        let mut bar = |u: i32, v: i32, w: i32, h: i32| self.rect(x + u, y + v, w, h, color);
        match action {
            Action::Left | Action::Right | Action::Jump => {
                let upright = action == Action::Jump;
                let sign = if action == Action::Right { 1 } else { -1 };
                if upright {
                    bar(-3, -8, 6, 19);
                } else {
                    bar(-10, -3, 20, 6);
                }
                for i in -4i32..=4 {
                    let head = (8 - i.abs() * 2) * sign;
                    if upright {
                        bar(i * 2 - 1, head - 3, 2, 6);
                    } else {
                        bar(head - 3, i * 2 - 1, 6, 2);
                    }
                }
            }
            Action::Dig => {
                // Кирка
                for i in 0..8 {
                    bar(i * 2 - 11, 7 - i * 2, 4, 4);
                }
                for i in 0..5 {
                    bar(i * 3 - 5, i * 3 - 10, 4, 5);
                    bar(i * 3 - 3, i * 3 - 8, 4, 5);
                }
                bar(-9, -11, 6, 3);
                bar(8, 4, 3, 6);
            }
            Action::Place => {
                bar(-11, -5, 16, 3);
                bar(-11, 8, 16, 3);
                bar(-11, -5, 3, 16);
                bar(2, -5, 3, 16);
                bar(4, -13, 3, 11);
                bar(0, -9, 11, 3);
            }
            Action::Save => match message {
                Some("OK") => {
                    for i in 0..4 {
                        bar(i * 2 - 11, i * 2 - 1, 4, 4);
                    }
                    for i in 0..8 {
                        bar(i * 2 - 5, 5 - i * 2, 4, 4);
                    }
                }
                Some(_) => {
                    bar(-2, -11, 5, 14);
                    bar(-2, 6, 5, 5);
                }
                None => {
                    bar(-11, -11, 18, 3);
                    bar(-11, -8, 21, 19);
                    self.rect(x - 6, y - 9, 11, 7, face);
                    self.rect(x + 1, y - 9, 2, 5, color);
                    self.rect(x - 7, y + 2, 13, 9, face);
                    self.rect(x - 5, y + 5, 9, 2, color);
                }
            },
            Action::Atlas => {
                // Складки бумажной карты и метка маршрута.
                for i in 0..8 {
                    self.rect(x - 12 + i, y - 8 - i / 2, 1, 18, IVORY);
                    self.rect(x - 4 + i, y - 11 + i / 2, 1, 18, 0xd29b79);
                    self.rect(x + 4 + i, y - 8 - i / 2, 1, 18, IVORY);
                }
                self.rect(x - 10, y + 2, 5, 3, 0x37988c);
                self.rect(x - 5, y - 1, 8, 3, 0x37988c);
                self.rect(x + 3, y - 4, 4, 3, 0x37988c);
                self.rect(x + 5, y - 7, 5, 5, 0xe94e67);
            }
            // Этих действий на экране нет.
            Action::Reset
            | Action::Close
            | Action::Up
            | Action::Down
            | Action::Bag
            | Action::Pulse
            | Action::Rocket
            | Action::Journal
            | Action::Schemes
            | Action::Skills
            | Action::Gift
            | Action::RollCall
            | Action::Chat
            | Action::Sprint
            | Action::Shift
            | Action::Use
            | Action::Take
            | Action::WorkshopClock
            | Action::Editor
            | Action::ZoomIn
            | Action::ZoomOut
            | Action::Control
            | Action::File
            | Action::Enter => {}
        }
    }
}

const HEAD: [&str; 17] = [
    ".###...........###.",
    ".#ww#.........#oo#.",
    ".#www#.......#ooo#.",
    ".#wwww#######oooo#.",
    ".#wtwwwooowoowtoo#.",
    ".#ttwwwowoowwwtto#.",
    ".#wwwwwwwwwwwwwww#.",
    ".#wwwwww##wwww##w#.",
    ".#wwwww#w##ww#w###.",
    "#oowwww####ww####w#",
    "#ooowww#bb#ww#bb#w#",
    "#oowwww#bb#ww#bb#w#",
    "#wwwwwtttwwwppwwww#",
    ".#wwwwwwwwww#wwww#.",
    ".#wwwwwwwwwwwwwww#.",
    "..##wwwttttttww##..",
    "....###########....",
];

/// Цифры 3 × 5 точек, бит на точку.
pub(super) const DIGITS: [u16; 10] = [
    0b111_101_101_101_111,
    0b010_110_010_010_111,
    0b111_001_111_100_111,
    0b111_001_111_001_111,
    0b101_101_111_001_001,
    0b111_100_111_001_111,
    0b111_100_111_101_111,
    0b111_001_010_010_010,
    0b111_101_111_101_111,
    0b111_101_111_001_111,
];
