//! Миникарта мастерской (EditorPanel._tick_map). Рельеф виден до самого дна.
//! Постройки и рамку камеры панель рисует поверх готового изображения.

use crate::{body::TILE, catalog::Tile, math::Vec2, terrain, world::GameWorld};
use alloc::{boxed::Box, vec};
use core::mem::swap;

const STEP: usize = 2;
const COLUMNS_PER_FRAME: usize = 16;
const SKY: u32 = 0x6e78a8;
const CAVE: u32 = 0x17131b;
pub const WIDTH: usize = terrain::WIDTH / STEP;
pub const HEIGHT: usize = terrain::HEIGHT / STEP;

pub struct Map {
    column: usize,
    writing: Box<[u32]>,
    ready: Box<[u32]>,
}

impl Default for Map {
    fn default() -> Self {
        let blank = || vec![CAVE; WIDTH * HEIGHT].into_boxed_slice();
        Self {
            column: 0,
            writing: blank(),
            ready: blank(),
        }
    }
}

impl Map {
    /// За кадр обновляем 16 столбцов. В конце круга новое изображение
    /// целиком заменяет предыдущее, и только тогда возвращаем true.
    pub fn tick(&mut self, world: &GameWorld) -> bool {
        let tiles = world.cells.tiles();
        let mut fresh = false;
        for _ in 0..COLUMNS_PER_FRAME {
            let x = self.column * STEP;
            let top = usize::from(world.land.surface[x]);
            for py in 0..HEIGHT {
                let y = py * STEP;
                let tile = Tile(tiles[y * terrain::WIDTH + x]);
                self.writing[py * WIDTH + self.column] = match tile {
                    Tile::AIR if y < top => SKY,
                    Tile::AIR => CAVE,
                    _ => u32::from_be_bytes(world.catalog.tile(tile).color.bytes()) >> 8,
                };
            }
            self.column += 1;
            if self.column == WIDTH {
                swap(&mut self.writing, &mut self.ready);
                self.column = 0;
                fresh = true;
            }
        }
        fresh
    }

    pub fn column(&self) -> usize {
        self.column
    }

    /// Текущий пиксель _map_img. Справа от уже обновлённых столбцов
    /// ещё виден прошлый круг, поэтому копировать его при смене буферов не нужно.
    pub fn pending_pixel(&self, x: usize, y: usize) -> u32 {
        let i = y * WIDTH + x;
        if x < self.column {
            self.writing[i]
        } else {
            self.ready[i]
        }
    }

    /// Последний готовый круг, построчно, цвет 0xRRGGBB.
    pub fn pixels(&self) -> &[u32] {
        &self.ready
    }
}

/// При перетаскивании за край миникарты камера останавливается на границе мира.
pub fn jump(point: Vec2, origin: Vec2, size: Vec2) -> Vec2 {
    let offset = point - origin;
    let scale = |d: f32, side: f32| f64::from((d / side).clamp(0., 1.));
    Vec2::new(
        scale(offset.x, size.x) * (terrain::WIDTH as f64 * TILE),
        scale(offset.y, size.y) * (terrain::HEIGHT as f64 * TILE),
    )
}
