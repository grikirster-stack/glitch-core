//! Что вокруг стен: садик, поленница, лестница, теплица, торцы брёвен, цоколь — и нора
//! разведчика целиком.

use super::{
    c,
    ledges::Ladder,
    look::{dice, Fabric, Season},
    roof::whole,
    Painter, DOOR, FRAME, OUT, STONE, WINDOW,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{sin, Vec2},
    pixels::{edge, Grid},
    rng::Rng,
    terrain::Biome,
    worldgen::house::Block,
};
use alloc::vec::Vec;
use core::f64::consts::{FRAC_PI_2, TAU};

const TULIPS: [Rgba; 4] = [c(0xED1C24), c(0xFFD84A), c(0xFF8AC0), c(0xB07AE0)];

/// Крышка колодца норы: две доски на уровне улицы. Начало координат — её левый край.
pub fn well_lid(canvas: &mut Canvas) {
    let (wood, dark) = (c(0x9A6A48), c(0x4A2F24));
    let bars = [
        (-1., -1., 34., 6., dark),
        (0., 0., 32., 4., wood),
        (16., 0., 1., 4., dark),
    ];
    for (x, y, w, h, color) in bars {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
    for x in [3., 12., 19., 28.] {
        canvas.rect(Rect::new(x, 1., 1., 1.), c(0xD8C08A));
    }
}

/// Столбик фонаря: каменная ножка, шишечка наверху и кронштейн вправо (1) или влево (-1).
/// Начало координат — земля под столбиком. Сам фонарь — клетка мира.
pub fn lamp_post(canvas: &mut Canvas, side: i32) {
    const TOP: f32 = -48.;
    let (dark, wood) = (c(0x2E2018), c(0x5E3A26));
    let (stone, pore) = (c(0x9C8E86), c(0x7E7068));
    let (from, to) = if side > 0 { (1., 16.) } else { (-17., -1.) };
    let bars = [
        (-4., -3., 8., 3., dark),
        (-3., -2., 6., 2., stone),
        (-1., -2., 1., 1., pore),
        (2., -1., 1., 1., pore),
        (-2., TOP - 5., 4., 2. - TOP, dark),
        (-1., TOP - 4., 1., 1. - TOP, wood),
        (0., TOP - 4., 1., 1. - TOP, c(0x8E623E)),
        (-3., TOP - 6., 6., 1., dark),
        (-1., TOP - 7., 2., 1., dark),
        (from, TOP - 3., to - from, 3., dark),
        (from, TOP - 2., to - from, 1., wood),
    ];
    for (x, y, w, h, color) in bars {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
}

impl Painter<'_> {
    /// Тюльпаны и заборчик. Куст и дерево — настоящие растения мира.
    pub(super) fn garden(&mut self) {
        let Some(garden) = self.house.garden else {
            return;
        };
        let (left, right) = (garden.cols.0 * 16, garden.cols.1 * 16);
        let mut rng = Rng::new(garden.tulip_seed.into());
        for _ in 0..garden.tulips {
            let x = rng.between(left as f32 + 4., right as f32 - 4.);
            let tall = rng.between(6., 11.);
            self.line(Vec2::new(x, 0.), Vec2::new(x, -tall), c(0x3E8E3A), 1);
            let flower = TULIPS[rng.int(0, 3) as usize];
            self.bar(x - 2., -tall - 3., 4., 4., edge(flower));
            self.bar(x - 1.5, -tall - 2.5, 3., 3., flower);
        }
        if garden.fence {
            let paint = c(0xFFF6EE);
            self.bars((left, 0), &[(0, -9, right - left, 2, edge(paint))]);
            for x in (left + 1..right - 2).step_by(8) {
                let board = [(0, 0), (0, -10), (2, -13), (4, -10), (4, 0)];
                let board = board.map(|(dx, y)| Vec2::new((x + dx).into(), y.into()));
                self.shape(&board, paint, None);
            }
        }
    }

    /// Что стоит у стен: плющ или снег, поленница, грибочки, сажа, вещи хозяина, лестница.
    pub(super) fn surroundings(&mut self) {
        let (house, look) = (self.house, self.look);
        let season = look.season();
        let wide = house.width();
        if house.sunflower && house.big_bush <= 0 && season != Some(Season::Winter) {
            self.sunflower(Vec2::new(wide + 8., 0.));
        }
        let side = self.free_side();
        let beside = |left: i32, right: i32| match side {
            0 => None,
            1 => Some(wide as i32 + right),
            _ => Some(left),
        };
        match season {
            Some(Season::Summer) => {
                self.eaves_ivy();
                if look.cabin.as_ref().is_some_and(|cabin| !cabin.porch) {
                    self.door_ivy();
                }
            }
            Some(Season::Winter) => {
                self.drifts();
                if let Some(x) = beside(-9, 9) {
                    self.snowman(x, -side);
                }
            }
            _ => (),
        }
        match look.biome {
            Biome::Snow if season.is_none() => self.drifts(),
            Biome::Mountains | Biome::Forest
                if season.is_some() || look.biome == Biome::Mountains =>
            {
                if let Some(x) = beside(-24, 3) {
                    self.woodpile(x);
                }
            }
            Biome::Bones => {
                if let Some(x) = beside(-14, 4) {
                    let bone = c(0xEDE2C8);
                    let bars = [
                        (-1, -4, 12, 4, c(0x4A3424)),
                        (1, -3, 8, 2, bone),
                        (0, -4, 2, 1, bone),
                        (8, -1, 2, 1, bone),
                    ];
                    self.bars((x, 0), &bars);
                }
            }
            Biome::Mushroom => {
                for x in [6., wide - 12.] {
                    if (x - house.door - DOOR * 0.5).abs() > 18. {
                        self.glow_shroom(x as i32);
                    }
                }
            }
            Biome::Hell => {
                let soot = Rgba::rgb(0.12, 0.08, 0.1).alpha(0.35);
                for window in house.windows.iter().filter(|window| !window.round) {
                    let (x, y) = (f64::from(window.x) + 2., f64::from(window.y) - 6.);
                    self.bar(x, y, window.size - 4., 2., soot);
                }
            }
            _ => (),
        }
        if let Some(cabin) = &look.cabin {
            for &(prop, x) in &cabin.props {
                self.prop(prop, x, cabin);
            }
        }
        if let Some(ladder) = &look.ladder {
            self.ladder(ladder);
        }
    }

    /// Сторона без садика и большого куста, 0 — заняты обе.
    fn free_side(&self) -> i32 {
        let garden = self.house.garden.map(|garden| garden.side);
        let is_busy = |side: i32| garden == Some(side) || self.house.big_bush == side;
        [1, -1]
            .into_iter()
            .find(|&side| !is_busy(side))
            .unwrap_or(0)
    }

    fn sunflower(&mut self, at: Vec2) {
        let green = c(0x5CB88A);
        let top = at.offset(0., -34.);
        self.line(at, top, edge(green), 3);
        self.line(at, top, green, 1);
        let center = at.offset(0., -38.);
        for k in 0..8 {
            let turn = TAU * f64::from(k) / 8.;
            let petal = Vec2::new(sin(turn + FRAC_PI_2), sin(turn)) * 6.;
            self.circle(center + petal, 3.5, c(0xFFD84A));
        }
        self.circle(center, 4., c(0x8E623E));
    }

    /// Брёвна торцами в три ряда под навесом.
    fn woodpile(&mut self, x: i32) {
        self.bars((x, 0), &[(-1, -21, 23, 3, c(0x5E6B78))]);
        for row in 0..3 {
            let shift = 1. + if row % 2 == 1 { 2.5 } else { 0. };
            for k in 0..4 - row % 2 {
                let left = f64::from(x) + shift + f64::from(k) * 5. + 2.;
                let end = Vec2::new(left, -3. - f64::from(row) * 5.);
                self.log_end(end, 2.6, 1.8);
            }
        }
    }

    /// Торец полена: кора, срез и сердцевина.
    pub(super) fn log_end(&mut self, at: Vec2, bark: f64, cut: f64) {
        self.circle(at, bark, c(0x6A4030));
        self.circle(at, cut, c(0xD8A868));
        let core = at.rounded();
        self.bar(core.x(), core.y(), 1., 1., c(0xA8703E));
    }

    /// Грибочек у стены, пятнышки ночью светятся.
    fn glow_shroom(&mut self, x: i32) {
        let (cap, spot) = (c(0xA880E0), c(0x7FE6D2));
        let bars = [
            (2, -5, 2, 5, c(0xF4EBCF)),
            (0, -8, 6, 3, cap),
            (1, -9, 4, 1, cap),
            (1, -7, 1, 1, spot),
            (4, -8, 1, 1, spot),
        ];
        self.bars((x, 0), &bars);
    }

    /// Две тетивы от земли чуть выше стены и перекладины через 8 точек, а ещё там, где стоят.
    fn ladder(&mut self, ladder: &Ladder) {
        let (wood, dark) = (c(0xB08258), c(0x6A4030));
        let (left, right) = (ladder.left, ladder.left + Ladder::WIDTH);
        let top = ladder.top - 6.;
        let mut rungs = Vec::new();
        let mut y = -6.;
        while y > top + 2. {
            rungs.push(y);
            y -= 8.;
        }
        for &rung in &ladder.rungs {
            if !rungs.contains(&rung) {
                rungs.push(rung);
            }
        }
        for y in rungs {
            self.bar(left + 1., y - 1., Ladder::WIDTH - 2., 3., OUT);
            self.bar(left + 2., y, Ladder::WIDTH - 4., 1., wood);
        }
        for x in [left, right - 3.] {
            self.bar(x, top, 3., -top, OUT);
            self.bar(x + 1., top + 1., 1., -top - 1., wood);
        }
        for x in [left, right - 3.] {
            self.bar(x, top, 3., 1., dark);
        }
    }

    /// Торцы брёвен за углами сруба. Где к стене примыкает другой блок, их нет.
    pub(super) fn log_ends(&mut self, block: &Block) {
        let wall = block.area();
        let wood = self.look.wall;
        let (rim, cut) = (edge(wood), wood.lightened(0.2));
        let (left, right) = (wall.x as i32, wall.right() as i32);
        for y in (wall.y as i32..wall.bottom() as i32)
            .rev()
            .skip(7)
            .step_by(8)
        {
            for (x, outer, body) in [(left - 4, 0, 1), (right, 3, 0)] {
                let (middle, height) = ((x + 2) as f32, (y + 3) as f32);
                let mut others = self.house.blocks.iter().filter(|other| *other != block);
                if others.any(|other| other.area().contains(middle, height)) {
                    continue;
                }
                let bars = [
                    (outer, 1, 1, 5, rim),
                    (body, 0, 3, 1, rim),
                    (body, 6, 3, 1, rim),
                    (body, 1, 3, 5, cut),
                    (body, 5, 3, 1, cut.darkened(0.12)),
                    (body + 1, 2, 1, 2, wood.darkened(0.15)),
                ];
                self.bars((x, y), &bars);
            }
        }
    }

    /// В Горах сруб стоит на каменном цоколе.
    pub(super) fn plinth(&mut self) {
        for block in self.house.blocks.iter().filter(|block| block.rows.0 == 0) {
            let wall = block.area();
            let (left, right) = (f64::from(wall.x) - 2., f64::from(wall.right()) + 2.);
            let corners = [(left, 0.), (left, -12.), (right, -12.), (right, 0.)];
            let corners = corners.map(|(x, y)| Vec2::new(x, y));
            self.shape(&corners, STONE, Some(Fabric::Stone));
        }
    }

    /// Теплица садовницы вместо бревенчатой пристройки: стекло в белом переплёте, за ним зелень.
    pub(super) fn greenhouse(&mut self, block: &Block) {
        let wall = block.area();
        let (left, right) = (f64::from(wall.x), f64::from(wall.right()));
        let (top, wide) = (f64::from(wall.y), f64::from(wall.w));
        let points = super::wall(block);
        let frame = c(0xF6F4EA);
        self.shape(&points, c(0xC4ECE2), None);
        let mut rng = dice(self.house.seed, 5);
        let mut x = left + 3.;
        while x < right - 5. {
            let tall = f64::from(rng.int(7, 20));
            let broad = f64::from(rng.int(4, 7));
            let leaf = c(0x5CB86A).darkened(rng.between(0., 0.2));
            self.bar(x, -6. - tall, broad, tall, leaf);
            self.bar(x + 1., -7. - tall, broad - 2., 1., leaf);
            self.bar(x + 1., -5. - tall, 1., 2., leaf.lightened(0.3));
            if rng.chance(0.7) {
                let flower = TULIPS[rng.int(0, 3) as usize];
                self.bar(x + whole(broad * 0.5) - 1., -8. - tall, 2., 2., flower);
            }
            x += broad + f64::from(rng.int(0, 2));
        }
        for k in 0..3 {
            let x = left + 6. + f64::from(k) * (wide - 12.) * 0.4;
            let (from, to) = (Vec2::new(x, top + 8.), Vec2::new(x + 5., top + 3.));
            self.line(from, to, Rgba::WHITE.alpha(0.6), 1);
        }
        let mut post = |x: f64| {
            let up = block.roof_line(x + 0.5);
            self.bar(x, up, 1., -6. - up, frame);
        };
        let mut x = left;
        while x <= right - 1. {
            post(x);
            x += 8.;
        }
        post(right - 1.);
        let middle = top + whole(f64::from(wall.h) * 0.45);
        self.bar(left, middle, wide, 1., frame);
        self.outline(&points, edge(frame));
        let base = self.look.wall.darkened(0.12);
        self.bar(left, -6., wide, 6., base);
        self.bar(left, -6., wide, 1., base.lightened(0.2));
        self.bar(left, -3., wide, 1., base.darkened(0.25));
    }

    /// Нора разведчика: каменная арка, круглая дверь, фонарь и кристаллы.
    pub(super) fn burrow(&mut self) {
        let wide = self.house.width();
        let arch = [
            (0., 0.),
            (0., -50.),
            (16., -72.),
            (wide - 16., -72.),
            (wide, -50.),
            (wide, 0.),
        ];
        let arch = arch.map(|(x, y)| Vec2::new(x, y));
        self.shape(&arch, self.look.wall, Some(Fabric::Stone));
        let door = self.look.door;
        let center = Vec2::new(self.house.door + 11., -18.);
        self.circle(center, 16., edge(door));
        self.circle(center, 15., door);
        let bars = [
            (-15, 0, 30, 18, door),
            (-16, 0, 1, 18, edge(door)),
            (15, 0, 1, 18, edge(door)),
            (7, 2, 4, 4, c(0xE3B341)),
        ];
        self.bars((center.x() as i32, center.y() as i32), &bars);
        self.pane(14, -52, 22);
        let lamp = Vec2::new(wide * 0.5 - 6., -44.);
        self.line(lamp.offset(0., -10.), lamp, FRAME, 1);
        self.circle(lamp, 6., Rgba::rgb(1., 0.9, 0.5).alpha(0.35));
        self.circle(lamp, 3., WINDOW);
        for x in [10., 20.] {
            let spike = |points: [(f64, f64); 3]| points.map(|(dx, y)| Vec2::new(x + dx, y));
            self.polygon(&spike([(-3., 0.), (0., -9.), (3., 0.)]), OUT);
            self.polygon(&spike([(-2., -1.), (0., -7.), (2., -1.)]), c(0x6FF5E0));
        }
    }
}
