//! Лето: плющ вьётся по карнизам, над дверью и по навесу крыльца.

use super::{c, look::dice, roof::whole, roof_line, Painter, DOOR};
use crate::{
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::Grid,
    rng::Rng,
};
use alloc::vec;
use core::f64::consts::TAU;

const STEM: Rgba = c(0x4E8E2A);
const LEAF: Rgba = c(0x86C23A);
const GLINT: Rgba = c(0xB5E61D);

impl Painter<'_> {
    /// Стебель вдоль нижнего края крыши от свеса к коньку, с него свисают пряди.
    pub(super) fn eaves_ivy(&mut self) {
        let house = self.house;
        let mut rng = Rng::new(house.seed ^ 0x1F1F);
        let depth = self.look.thickness() * 0.6 - 1.;
        for block in &house.blocks {
            let line = roof_line(house, block);
            // Скаты от свеса внутрь.
            let slopes = match line[..] {
                [left, peak, right] => vec![(left, peak), (right, peak)],
                [left, right] if left.y > right.y => vec![(left, right)],
                [left, right] => vec![(right, left)],
                _ => continue,
            };
            for (outer, inner) in slopes {
                if rng.chance(0.15) {
                    continue;
                }
                let (outer, inner) = (outer.offset(0., depth), inner.offset(0., depth));
                let tail = outer.lerp(inner, rng.between(0.45, 0.9));
                self.vine(outer, tail, &mut rng);
                self.strands(outer, tail, &mut rng);
            }
        }
    }

    /// Пряди вниз: у свеса длинные, дальше покороче. До земли и двери не достают.
    fn strands(&mut self, outer: Vec2, tail: Vec2, rng: &mut Rng) {
        let (door, above) = (self.house.door, -self.house.door_height());
        let long = outer.distance_to(tail).max(1.);
        let mut at = rng.between(0., 3.);
        while at < long {
            let share = at / long;
            let top = outer.lerp(tail, share).rounded();
            let mut length = rng.int(4, 13);
            if share < 0.2 || rng.chance(0.2) {
                length = rng.int(16, 30);
            }
            length = length.min(-round(top.y()) - 6);
            if top.x() > door - 4. && top.x() < door + DOOR + 4. {
                length = length.min(round(above - top.y()) - 4);
            }
            if length > 2 {
                self.strand(top, length, rng);
            }
            at += rng.between(3.5, 7.);
        }
    }

    /// Гирлянда над дверью и пряди по бокам.
    pub(super) fn door_ivy(&mut self) {
        let mut rng = Rng::new(self.house.seed ^ 0x2D2D);
        let y = -self.house.door_height() - 2.;
        let (left, right) = (self.house.door - 3., self.house.door + DOOR + 3.);
        self.vine(Vec2::new(left, y), Vec2::new(right, y), &mut rng);
        for (x, shortest, longest) in [(left + 1., 20, 28), (left + 5., 8, 14), (right - 2., 4, 8)]
        {
            let length = rng.int(shortest, longest);
            self.strand(Vec2::new(x, y + 1.), length, &mut rng);
        }
    }

    pub(super) fn porch_ivy(&mut self, left: f64, middle: f64, eave: f64, peak: f64) {
        let mut rng = dice(self.house.seed, 7);
        let (from, to) = (
            Vec2::new(left - 1., eave + 4.),
            Vec2::new(middle - 2., peak + 2.),
        );
        self.vine(from, to, &mut rng);
        let length = rng.int(10, 22);
        self.strand(Vec2::new(left, eave + 5.), length, &mut rng);
    }

    /// Стебель, листья через три точки то сверху, то снизу. Иногда он заползает и на крышу.
    fn vine(&mut self, from: Vec2, to: Vec2, rng: &mut Rng) {
        let count = (from.distance_to(to) as i32).max(1);
        for i in 0..=count {
            let at = from.lerp(to, f64::from(i) / f64::from(count)).rounded();
            self.dot(at, STEM);
            if i % 3 == 0 {
                let up = if i / 3 % 2 == 0 { -2. } else { 1. };
                self.leaf(at.offset(0., up), rng);
            }
            if i % 5 == 2 && rng.chance(0.5) {
                let up = -4. - f64::from(rng.int(0, 2));
                self.leaf(at.offset(1., up), rng);
            }
        }
    }

    /// Прядь вниз: чуть покачивается, листья по бокам и на кончике.
    fn strand(&mut self, top: Vec2, length: i32, rng: &mut Rng) {
        let phase = rng.between(0., TAU as f32);
        let mut at = top;
        for k in 0..length {
            let sway = whole(sin(f64::from(k) * 0.28 + phase) * 0.9);
            at = top.offset(sway, k.into());
            self.dot(at, STEM);
            if k % 3 == 2 {
                let side = if k / 3 % 2 == 0 { -2. } else { 1. };
                self.leaf(at.offset(side, 0.), rng);
            }
        }
        self.leaf(at.offset(0., 1.), rng);
    }

    fn leaf(&mut self, at: Vec2, rng: &mut Rng) {
        self.bar(at.x(), at.y(), 2., 2., LEAF);
        if rng.chance(0.35) {
            self.dot(at, GLINT);
        }
    }

    fn dot(&mut self, at: Vec2, color: Rgba) {
        self.bar(at.x(), at.y(), 1., 1., color);
    }
}
