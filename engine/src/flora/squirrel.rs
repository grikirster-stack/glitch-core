//! Белка Ёлочного леса, её запасы и путь по стволу (Plant._draw_squirrel).
use super::{tree::Tiers, Brush, Tree, OUTLINE};
use crate::{
    canvas::Canvas,
    catalog::Rgba,
    math::{move_toward, round, Vec2},
    terrain::Biome,
    worldgen::PlantKind,
};

const FUR: Rgba = Rgba::opaque(0xC8682E);
const DARK: Rgba = Rgba::opaque(0x8E4420);
const BELLY: Rgba = Rgba::opaque(0xF2D8B0);
const HUSK: Rgba = Rgba::opaque(0x8E623E);
const SPEED: f64 = 70.;

/// Одна белка на взрослой ели. Положение относительно корня остаётся между кадрами.
pub struct Squirrel {
    number: usize,
    tiers: Tiers,
    at: Option<Vec2>,
    face: f64,
    time: f64,
    moving: bool,
}

impl Squirrel {
    pub fn new(number: usize) -> Self {
        let tree = Tree::variant(PlantKind::Spruce, number, Biome::Forest);
        Self {
            number,
            tiers: tree.fir_shape(),
            at: None,
            face: 1.,
            time: 0.,
            moving: false,
        }
    }

    fn goal(&mut self, hero: Option<Vec2>, cone: bool) -> Vec2 {
        let t = &self.tiers;
        let side = if self.number % 2 == 0 { -1. } else { 1. };
        let reach = f64::from(round((t.half - t.taper) * 0.5));
        let branch = Vec2::new(side * reach, f64::from(-t.trunk - t.step - 1));
        let top = Vec2::new(side * 2., f64::from(16 - t.box_height()));
        if let Some(hero) = hero.filter(|at| at.length() < 80.) {
            if cone {
                self.face = if hero.x < 0. { -1. } else { 1. };
                return branch;
            }
            return top;
        }
        let phase = (self.time + self.number as f64 * 3.7) % 18.;
        if (7.0..13.0).contains(&phase) {
            Vec2::new(side * 9., 0.)
        } else if (13.0..15.0).contains(&phase) {
            top
        } else {
            branch
        }
    }

    /// Раз за видимый кадр. time — часы дерева, hero — от корня до котика.
    pub fn step(&mut self, time: f64, hero: Option<Vec2>, cone: bool, dt: f64) {
        self.time = time;
        let goal = self.goal(hero, cone);
        let was = self.at.unwrap_or(goal);
        let mut at = was;
        // К другому ярусу сначала бежит к середине, потом по коре, потом по ветке.
        let change_tier = (at.y() - goal.y()).abs() > 0.5;
        if change_tier && at.x().abs() > 0.5 {
            at.x = move_toward(at.x(), 0., SPEED * dt) as f32;
        } else if change_tier {
            at.y = move_toward(at.y(), goal.y(), SPEED * dt) as f32;
        } else {
            at.x = move_toward(at.x(), goal.x(), SPEED * dt) as f32;
        }
        self.moving = was.distance_to(at) > 0.01;
        if self.moving && (at.x() - was.x()).abs() > 0.01 {
            self.face = (at.x() - was.x()).signum();
        }
        self.at = Some(at);
    }

    /// Поверх шишек, под осыпающейся хвоей. Начало холста в корне ели.
    pub fn draw(&self, canvas: &mut Canvas, sway: f64) {
        let Some(at) = self.at else { return };
        let t = &self.tiers;
        let half = t.half - 2. * t.taper;
        let y = f64::from(-t.trunk - 2 * t.step - 1);
        for (x, y) in [
            (round(half * 0.8), y),
            (-round(half * 0.6), y - f64::from(t.step)),
        ] {
            let mut b = Brush(canvas, Vec2::new(f64::from(x) + sway, y));
            b.rect(-2., -3., 5., 3., OUTLINE);
            b.rect(-1., -2., 3., 1., Rgba::opaque(0x9A6A42));
            b.rect(0., 0., 1., 1., Rgba::opaque(0xE8DCC0));
        }
        let mut ground = Brush(canvas, Vec2::default());
        ground.rects(
            HUSK,
            &[(-7., -1., 2., 1.), (5., -1., 2., 1.), (9., -2., 2., 1.)],
        );

        let dx = if at.y < -4. { sway } else { 0. };
        let mut b = Brush(canvas, at.offset(dx, 0.).rounded());
        if self.moving && at.x.abs() < 0.5 {
            b.rect(-2., -8., 5., 9., OUTLINE);
            b.rect(-1., -7., 3., 7., FUR);
            b.rects(
                DARK,
                &[(-1., -9., 1., 1.), (1., -9., 1., 1.), (-1., 1., 3., 4.)],
            );
            return;
        }

        let f = self.face;
        let flick = if (self.time * 2. + self.number as f64) % 3. < 0.2 {
            1.
        } else {
            0.
        };
        let tail = -f * 5.;
        b.rect(tail - 3., -12. - flick, 6., 11., OUTLINE);
        b.rect(tail - 2., -11. - flick, 4., 9., DARK);
        b.rect(
            tail - if f > 0. { 1. } else { 2. },
            -11. - flick,
            3.,
            2.,
            FUR,
        );
        b.rect(-3., -7., 7., 7., OUTLINE);
        b.rect(-2., -6., 5., 6., FUR);
        b.rect(if f > 0. { 0. } else { -2. }, -4., 2., 4., BELLY);
        let head = f * 2.;
        b.rect(head - 2., -11., 5., 5., OUTLINE);
        b.rect(head - 1., -10., 3., 3., FUR);
        b.rect(head - 1., -12., 1., 2., DARK);
        b.rect(head + 1., -12., 1., 2., DARK);
        b.rect(head + f, -9., 1., 1., OUTLINE);
        if at.y > -2. && !self.moving {
            let nib = if (self.time * 6.) % 1. < 0.5 { 1. } else { 0. };
            b.rect(f * 4. - 1., -6. + nib, 2., 3., HUSK);
        }
    }
}
