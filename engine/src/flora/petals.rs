//! Падающие лепестки, листья, снег, хвоя и споры (Plant._process в plant.gd).
use super::{Flora, Tree};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    dna,
    math::{round, sin, Vec2},
    rng::Rng,
    terrain::Biome,
    world::Plant,
    worldgen::PlantKind,
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

struct Petal {
    // Полёт в Godot считается в Array из float (f64). В Vector2 переходим только перед рисунком.
    x: f64,
    y: f64,
    speed: f64,
    phase: f64,
    color: Rgba,
}

/// У каждого растения свои часы и генератор случайных чисел. В сохранение не входят.
pub struct Petals {
    number: usize,
    rng: Rng,
    time: f64,
    shake: f64,
    fruit: u8,
    strikes: u8,
    falling: Vec<Petal>,
}

impl Petals {
    pub fn new(number: usize) -> Self {
        Self {
            number,
            rng: Rng::new(104729 * (number as i64 + 1)),
            time: 0.,
            shake: 0.,
            fruit: 0,
            strikes: 0,
            falling: Vec::new(),
        }
    }

    pub fn time(&self) -> f64 {
        self.time
    }

    /// Сдвиг кроны в целых точках.
    pub fn sway(&self) -> f64 {
        if self.shake == 0. {
            return 0.;
        }
        f64::from(round(sin(self.time * 30.) * self.shake * 3.))
    }

    /// Вихрь после удара или сбора вишни может превысить предел обычного листопада.
    pub fn shake(&mut self, flora: &Flora, plant: &Plant, biome: Biome) {
        self.shake = 0.6;
        if plant.kind == PlantKind::Sakura {
            let tree = Tree::variant(plant.kind, self.number, biome);
            self.spawn(flora, tree, dna::clean(plant.dna), true);
        }
    }

    /// Один кадр после шагов физики. Возраст дерева зависит от игровых часов,
    /// а движение лепестка — от времени вблизи героя или камеры редактора.
    pub fn step(
        &mut self,
        flora: &Flora,
        plant: &Plant,
        biome: Biome,
        seconds: f64,
        eye: Vec2,
        dt: f64,
    ) {
        // Удары происходят при рубке до Plant._process. Сбор замечаем по убыли плодов.
        for _ in 0..plant.strikes.wrapping_sub(self.strikes) {
            self.shake(flora, plant, biome);
        }
        self.strikes = plant.strikes;
        if eye.distance_squared_to(plant.root) >= 900. * 900. {
            return;
        }
        self.time += dt;
        self.shake = (self.shake - dt).max(0.);
        if plant.fruit < self.fruit {
            self.shake(flora, plant, biome);
        }
        self.fruit = plant.fruit;

        let Some((tree, dna)) = self.crown(plant, biome, seconds) else {
            self.falling.clear();
            return;
        };
        let rate = if plant.kind == PlantKind::Sakura {
            3.
        } else {
            1.6
        };
        // Даже под полной кроной Godot берёт следующее случайное число.
        if self.rng.chance(dt * rate) && self.falling.len() < 24 {
            self.spawn(flora, tree, dna, false);
        }
        let drift = if tree == Tree::SakuraWind { -18. } else { 0. };
        self.falling.retain_mut(|p| {
            p.y += p.speed * dt;
            p.x += (sin(self.time * 2. + p.phase) * 10. + drift) * dt;
            p.y < 0.
        });
    }

    /// Крона, с которой сыплются лепестки, листья, хвоя или споры, и её окрас. `None` — с этой ничего не падает.
    fn crown(&self, plant: &Plant, biome: Biome, seconds: f64) -> Option<(Tree, i64)> {
        use PlantKind::*;
        let dna = if plant.dna == 0 {
            0
        } else {
            dna::clean(plant.dna)
        };
        let tree = Tree::variant(plant.kind, self.number, biome);
        let sheds = match plant.kind {
            Sakura | Spruce | Mushroom => true,
            Apple => dna != 0 || tree == Tree::AppleAutumn,
            Rubber => dna != 0,
            _ => false,
        };
        (sheds && plant.is_grown(seconds)).then_some((tree, dna))
    }

    /// Дерево поклонилось: всё, что с него падает, сыплется разом.
    pub fn shed(&mut self, flora: &Flora, plant: &Plant, biome: Biome, seconds: f64) {
        if let Some((tree, dna)) = self.crown(plant, biome, seconds) {
            self.spawn(flora, tree, dna, true);
        }
    }

    fn spawn(&mut self, flora: &Flora, tree: Tree, dna: i64, burst: bool) {
        use Tree::*;
        let middle = flora.wood(tree, dna).middle;
        // Половина ширины из Plant.KINDS, а не размер картинки.
        let half = match tree {
            Sakura | SakuraWind => 40.,
            MushroomRed | MushroomViolet | MushroomAmber => 48.,
            _ => 32.,
        };
        for _ in 0..if burst { 18 } else { 1 } {
            let x = middle.x() + self.rng.between(-half, half);
            let y = middle.y() + self.rng.between(-6., 18.);
            let speed = self.rng.between(12., 22.) * if burst { 1.6 } else { 1. };
            let phase = f64::from(self.rng.randf()) * TAU;
            let color = tree.petal(dna, (phase * 10.) as usize);
            self.falling.push(Petal {
                x,
                y,
                speed,
                phase,
                color,
            });
        }
    }

    /// Поверх растения, на том же холсте с началом в корне.
    pub fn draw(&self, canvas: &mut Canvas) {
        for p in &self.falling {
            let point = Vec2::new(p.x, p.y).rounded();
            let (w, h) = if (p.phase * 7.) as usize % 2 == 0 {
                (2., 1.)
            } else {
                (1., 2.)
            };
            canvas.rect(Rect::new(point.x, point.y, w, h), p.color);
        }
    }
}
