//! Обломок воздушной почты над землёй (`SkyWreck` из scripts/autoload/world.gd). Издалека это
//! тёмный силуэт. Котик подошёл — обломок проступает.

use crate::{
    art::SIZE,
    canvas::{Canvas, Rect},
    catalog::{
        balance::{SKY_HAZE_ALPHA, SKY_REVEAL_TILES},
        Rgba,
    },
    math::{move_toward, Vec2},
    worldgen::{Cell, SkyCache},
};
use alloc::{string::String, vec::Vec};

const DARK: Rgba = Rgba::rgb(0.04, 0.05, 0.09);

pub struct Wreck {
    pub title: String,
    /// Рамка обломка в мире. Его клетки и самописец считаем от её левого верхнего угла.
    pub area: Rect,
    cells: Vec<Vec2>,
    recorder: Vec2,
    /// Насколько тёмен силуэт.
    haze: f64,
}

impl Wreck {
    pub fn new(cache: &SkyCache) -> Self {
        let parts = cache.parts().into_iter().map(|(cell, _)| cell);
        let cells: Vec<Cell> = parts.chain([cache.chest]).collect();
        let side = |axis: fn(&Cell) -> i32| {
            let low = cells.iter().map(axis).min().unwrap_or(0);
            let high = cells.iter().map(axis).max().unwrap_or(0);
            (low, (high - low + 1) * SIZE)
        };
        let ((x, w), (y, h)) = (side(|cell| cell.x), side(|cell| cell.y));
        let local = |cell: Cell| Vec2 {
            x: ((cell.x - x) * SIZE) as f32,
            y: ((cell.y - y) * SIZE) as f32,
        };
        let half = f64::from(SIZE / 2);
        Self {
            title: cache.title(),
            area: Rect::new((x * SIZE) as f32, (y * SIZE) as f32, w as f32, h as f32),
            recorder: local(cache.recorder()).offset(half, half),
            cells: cells.into_iter().map(local).collect(),
            haze: SKY_HAZE_ALPHA,
        }
    }

    /// Место самописца в мире: над ним видно название.
    pub fn recorder(&self) -> Vec2 {
        self.recorder.offset(self.area.x.into(), self.area.y.into())
    }

    /// Рядом ли котик. Рядом с ним силуэт светлеет, без него темнеет снова.
    pub fn step(&mut self, hero: Vec2, dt: f64) -> bool {
        let Rect { x, y, .. } = self.area;
        let near = Vec2 {
            x: hero.x.clamp(x, self.area.right()),
            y: hero.y.clamp(y, self.area.bottom()),
        };
        let is_near = near.distance_to(hero) < SKY_REVEAL_TILES * f64::from(SIZE);
        let haze = if is_near { 0. } else { SKY_HAZE_ALPHA };
        self.haze = move_toward(self.haze, haze, dt * 2.);
        is_near
    }

    /// Начало координат — левый верхний угол рамки.
    pub fn draw(&self, canvas: &mut Canvas) {
        let lit = 1. - self.haze / SKY_HAZE_ALPHA;
        let Vec2 { x, y } = self.recorder;
        let paint = Rgba::rgb(0.85, 0.42, 0.12).lerp(DARK, 1. - lit);
        canvas.rect(Rect::new(x - 5., y + 2., 10., 6.), paint);
        canvas.rect(
            Rect::new(x - 5., y + 4., 10., 1.),
            Rgba::rgb(0.2, 0.1, 0.05),
        );
        for cell in &self.cells {
            let cell = Rect::new(cell.x, cell.y, SIZE as f32, SIZE as f32);
            canvas.rect(cell, DARK.alpha(self.haze));
        }
    }
}
