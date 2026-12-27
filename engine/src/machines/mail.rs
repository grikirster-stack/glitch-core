//! Рисунок почтовой площадки (`MailPad._draw`): ракета на ней, в воздухе или в пути, рыбки в ящике и
//! доска с заказами краёв, которую видно вблизи.

use super::{
    plates,
    work::{FISH, FISH_D, GOLD, HULL, HULL_D, IRON, OUTLINE, RED},
    Album, Pen,
};
use crate::{
    body::{center, TILE},
    canvas::{Canvas, Rect},
    catalog::{
        balance::{MAIL_BOARD_BOT, MAIL_BOARD_CELLS},
        Rgba,
    },
    math::{round, sin},
    terrain::Biome,
    world::{
        work::{Offer, Pad},
        GameWorld,
    },
};
use alloc::{format, string::String};
use core::cmp::Ordering;

const PAPER: Rgba = Rgba::opaque(0xF4EAD8);
const FLAME: Rgba = Rgba::opaque(0xFFB24A);
const READY: Rgba = Rgba::opaque(0x5CC870);
const DEAR: Rgba = Rgba::opaque(0x3F9A52);
const CHEAP: Rgba = Rgba::opaque(0xB0503C);
const PLATE: Rgba = Rgba {
    a: 0.9,
    ..Rgba::rgb(0.13, 0.10, 0.13)
};
/// Доска: ширина, высота строки и низ — он над ракетой и ящиком.
const WIDE: f32 = 78.;
const ROW: f32 = 18.;
const LOW: f32 = -34.;
/// На столько точек ракета взлетает.
const SKY: f64 = 150.;

/// Значок края 7 × 7: `#` — его цвет, `+` — темнее, `*` — блик.
fn mark(land: Biome) -> (u32, [&'static [u8; 7]; 7]) {
    match land {
        Biome::Meadow => (
            0x7ED957,
            [
                b"..###..", b".#####.", b"#######", b".#####.", b"..###..", b"...+...", b"..+++..",
            ],
        ),
        Biome::Snow => (
            0xE8F4FF,
            [
                b"...#...", b".#.#.#.", b"..###..", b"#######", b"..###..", b".#.#.#.", b"...#...",
            ],
        ),
        Biome::Mushroom => (
            0xC78CF0,
            [
                b"..###..", b".#*###.", b"#*#####", b"#######", b"..+++..", b"..+++..", b"..+++..",
            ],
        ),
        Biome::City => (
            0xF2B866,
            [
                b"...#...", b"..###..", b".#####.", b"#######", b".#+#+#.", b".#####.", b".##+##.",
            ],
        ),
        Biome::Mountains => (
            0x9AA4B4,
            [
                b".......", b"..*....", b".*#*...", b".###.*.", b"#####*#", b"#######", b"#######",
            ],
        ),
        Biome::Hell => (
            0xF0603A,
            [
                b"...#...", b"..##...", b"..###.#", b".#####.", b"##*####", b"#**###.", b".#####.",
            ],
        ),
        Biome::Forest => (
            0x3E8A5A,
            [
                b"...#...", b"..###..", b".#*###.", b"..###..", b".#*###.", b"#######", b"...+...",
            ],
        ),
        Biome::Bones => (
            0xE2B878,
            [
                b"##.....", b"#*#....", b".###...", b"..###..", b"...###.", b"....#*#", b".....##",
            ],
        ),
    }
}

/// Нарисовать значок края с тёмным контуром, квадрат 9 × 9 (`Biomes.draw_mark`).
pub fn land_mark(canvas: &mut Canvas, (left, top): (f32, f32), land: Biome) {
    let (color, rows) = mark(land);
    let color = Rgba::opaque(color);
    let dot = |x: i32, y: i32| match usize::try_from(x).ok().zip(usize::try_from(y).ok()) {
        Some((x, y)) => rows.get(y).and_then(|row| row.get(x)).copied(),
        None => None,
    };
    let is_drawn = |x, y| dot(x, y).is_some_and(|dot| dot != b'.');
    let mut paint = |x: i32, y: i32, color| {
        let (x, y) = (left + (x + 1) as f32, top + (y + 1) as f32);
        canvas.rect(Rect::new(x, y, 1., 1.), color);
    };
    let dots = || (0..7).flat_map(|y| (0..7).map(move |x| (x, y)));
    for (x, y) in dots().filter(|&(x, y)| is_drawn(x, y)) {
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            if !is_drawn(x + dx, y + dy) {
                paint(x + dx, y + dy, OUTLINE);
            }
        }
    }
    for (x, y) in dots() {
        let color = match dot(x, y) {
            Some(b'#') => color,
            Some(b'+') => color.darkened(0.38),
            Some(b'*') => Rgba::WHITE,
            _ => continue,
        };
        paint(x, y, color);
    }
}

/// Видит ли котик доску: издали она только мешала бы. Соседи по ярмарке показывают свою вплотную.
fn has_board(world: &GameWorld, i: usize, pad: &Pad) -> bool {
    let cell = world.buildings[i].cell;
    let away = world.hero.position.distance_to(center((cell.x, cell.y)));
    let cells = if pad.is_neighbors() {
        MAIL_BOARD_BOT
    } else {
        MAIL_BOARD_CELLS
    };
    !pad.board.is_empty() && away <= f64::from(cells) * TILE
}

/// Рамка доски, под ней ящик и ракета.
fn board(pad: &Pad) -> Rect {
    let tall = ROW * pad.board.len() as f32 + 4.;
    Rect::new(-round(f64::from(WIDE) * 0.5) as f32, LOW - tall, WIDE, tall)
}

/// Табличка с рыбками в ящике и что на ней.
fn till(pad: &Pad) -> Option<(Rect, String)> {
    let words = format!("{}", pad.till);
    let wide = plates::width(&words) + 14.;
    let left = -round(f64::from(wide) * 0.5) as f32;
    (pad.till > 0).then_some((Rect::new(left, -33., wide, 14.), words))
}

/// Что висит над площадкой: клавиша E встаёт выше.
pub(super) fn signs(world: &GameWorld, i: usize, pad: &Pad) -> [Option<Rect>; 3] {
    let flies = pad.flight > 0.;
    let board = (!flies && has_board(world, i, pad)).then(|| board(pad).grow(1.));
    let rocket = (!flies && !pad.away).then(|| Rect::new(-4., -17., 8., 9.));
    [rocket, till(pad).map(|(area, _)| area), board]
}

impl Pen<'_> {
    /// Почтовая площадка мира.
    pub(super) fn postal(&mut self, world: &GameWorld, album: &Album, i: usize, pad: &Pad) {
        let flies = pad.flight > 0.;
        let share = if pad.rises {
            1. - pad.flight
        } else {
            pad.flight
        };
        let lift = if flies { share * share * SKY } else { 0. };
        self.pad();
        if flies || !pad.away {
            self.rocket(round(lift).into(), flies);
        }
        if let Some((area, words)) = till(pad) {
            self.canvas.rect(area, PLATE);
            let (x, y) = (area.x, area.y);
            self.canvas.rect(Rect::new(x + 2., y + 5., 5., 4.), FISH);
            self.canvas.rect(Rect::new(x + 7., y + 3., 2., 8.), FISH_D);
            plates::write(self.canvas, (x + 11., y + 2.), &words, GOLD);
        }
        if flies || !has_board(world, i, pad) {
            return;
        }
        let area = board(pad);
        self.canvas.rect(area.grow(1.), OUTLINE);
        self.canvas.rect(area, PAPER);
        if pad.till <= 0 {
            self.canvas
                .rect(Rect::new(-1., area.bottom() + 1., 2., 6.), OUTLINE);
        }
        for (n, offer) in pad.board.iter().enumerate() {
            let top = area.y + 2. + ROW * n as f32;
            self.offer(album, offer, (area.x, top));
        }
    }

    /// Строка доски: край, вещь и сколько её, справа рыбки. Зелёная — вещи уже в сундуке, жёлтая — они в
    /// хозяйстве, осталось донести. Цена зелёная — платят больше обычного, красная — меньше.
    fn offer(&mut self, album: &Album, offer: &Offer, (left, top): (f32, f32)) {
        let canvas = &mut *self.canvas;
        let lies = match offer {
            Offer { is_ready: true, .. } => Some(READY.alpha(0.22)),
            Offer {
                is_stored: true, ..
            } => Some(GOLD.alpha(0.3)),
            _ => None,
        };
        if let Some(color) = lies {
            canvas.rect(Rect::new(left + 1., top, WIDE - 2., ROW - 1.), color);
        }
        land_mark(canvas, (left + 2., top + 4.), offer.parcel.to);
        let place = Rect::new(left + 11., top, 16., 16.);
        let whole = Rect::new(0., 0., 16., 16.);
        canvas.region(album.icon(offer.parcel.item), place, whole, Rgba::WHITE);
        let count = format!("{}", offer.parcel.count);
        plates::write(canvas, (left + 29., top + 3.), &count, OUTLINE);
        let price = format!("{}", offer.parcel.price);
        let x = left + WIDE - 3. - plates::width(&price);
        let color = match offer.price {
            Ordering::Greater => DEAR,
            Ordering::Less => CHEAP,
            Ordering::Equal => OUTLINE,
        };
        plates::write(canvas, (x, top + 3.), &price, color);
        canvas.rect(Rect::new(x - 10., top + 6., 5., 4.), FISH);
        canvas.rect(Rect::new(x - 5., top + 4., 2., 8.), FISH_D);
    }

    /// Плита с жёлтой разметкой.
    fn pad(&mut self) {
        const SLAB: Rgba = Rgba::opaque(0x4A5262);
        self.parts(&[(SLAB, [-8, 4, 16, 4]), (IRON, [-8, 4, 16, 1])]);
        for x in [-7, -3, 1, 5] {
            self.part([x, 6, 2, 1], GOLD);
        }
    }

    /// Ракета на столько точек выше площадки. В полёте под ней пламя.
    fn rocket(&mut self, lift: f64, flies: bool) {
        for (color, [x, y, w, h]) in [
            (OUTLINE, [-4., -13., 8., 17.]),
            (HULL, [-3., -12., 6., 15.]),
            (HULL_D, [1., -12., 2., 15.]),
            (OUTLINE, [-3., -16., 6., 4.]),
            (RED, [-2., -15., 4., 3.]),
            (RED, [-1., -17., 2., 2.]),
            (OUTLINE, [-2., -8., 4., 4.]),
            (FISH, [-1., -7., 2., 2.]),
            (RED, [-6., -1., 3., 5.]),
            (RED, [3., -1., 3., 5.]),
            (PAPER, [-2., -2., 4., 3.]),
            (RED, [-1., -1., 2., 1.]),
        ] {
            self.rect(x, y - lift, w, h, color);
        }
        if flies {
            let flame = f64::from(round(sin(self.time * 30.))) + 4.;
            self.rect(-2., 4. - lift, 4., flame, FLAME);
            self.rect(-1., 4. - lift, 2., flame + 2., GOLD);
        }
    }

    /// Площадка на значке и в покое. `away` — ракета в пути.
    pub fn mail(&mut self, away: bool) {
        self.pad();
        if !away {
            self.rocket(0., false);
        }
    }
}
