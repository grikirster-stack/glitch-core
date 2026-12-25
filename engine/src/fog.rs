//! Исследование мира (World.reveal_*, World._explore_tick и NetWorld).
//! Карта общая, а последняя клетка и направление фонарика свои у каждого героя.
use crate::terrain::{HEIGHT, WIDTH};
use alloc::{boxed::Box, vec, vec::Vec};

pub type Cell = (i32, i32);

// Balance.FOG_*, Perks.B_EYES, Perks.SIGHT и Balance.FLASHLIGHT_*.
const UNDERGROUND: u16 = 8;
const SURFACE: u16 = 16;
const SURFACE_DEPTH: i32 = 3;
const EYES: u32 = 1 << 5;
const SIGHT: u16 = 4;
pub const REACH: u16 = 14;
// tan(28°). В игре фонарик светит строго влево или вправо.
const HALF_ANGLE_TAN: f64 = 0.5317094316614788;

/// До генерации рельефа весь мир считается поверхностью.
pub fn radius_at(surface: Option<&[u8; WIDTH]>, (x, y): Cell, perks: u32) -> u16 {
    let col = x.clamp(0, WIDTH as i32 - 1) as usize;
    if surface.is_none_or(|s| y <= i32::from(s[col]) + SURFACE_DEPTH) {
        SURFACE
    } else if perks & EYES != 0 {
        UNDERGROUND + SIGHT
    } else {
        UNDERGROUND
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Rect {
    pub x: usize,
    pub y: usize,
    pub width: usize,
    pub height: usize,
}

/// Один сигнал explored_changed. Индексы идут в порядке World.explore_new.
#[derive(Debug)]
pub struct Change<'a> {
    pub rect: Rect,
    pub indices: &'a [u32],
}

pub struct Fog {
    explored: Box<[u8]>,
    total: usize,
    new_cells: Vec<u32>,
}

impl Default for Fog {
    fn default() -> Self {
        Self::new()
    }
}

impl Fog {
    /// Пустая карта. Круг вокруг старта и списки клеток поселений задаёт мир.
    pub fn new() -> Self {
        Self {
            explored: vec![0; WIDTH * HEIGHT].into_boxed_slice(),
            total: 0,
            new_cells: Vec::new(),
        }
    }

    /// Маска World.explored в порядке y * WIDTH + x.
    pub fn mask(&self) -> &[u8] {
        &self.explored
    }

    pub fn total(&self) -> usize {
        self.total
    }

    pub fn is_explored(&self, (x, y): Cell) -> bool {
        let (x, y) = (x as usize, y as usize);
        x < WIDTH && y < HEIGHT && self.explored[y * WIDTH + x] != 0
    }

    pub fn reveal_around(&mut self, cell: Cell, radius: u16) -> Option<Change<'_>> {
        self.reveal_disk(cell, radius, |_, _| true)
    }

    /// Луч проходит сквозь породу. Нулевое направление в Godot означает вправо.
    pub fn reveal_cone(&mut self, cell: Cell, facing: i32) -> Option<Change<'_>> {
        let sign = if facing < 0 { -1 } else { 1 };
        self.reveal_disk(cell, REACH, |dx, dy| {
            dy.abs() as f64 <= (sign * dx) as f64 * HALF_ANGLE_TAN
        })
    }

    fn reveal_disk(
        &mut self,
        (x, y): Cell,
        radius: u16,
        inside: impl Fn(i64, i64) -> bool,
    ) -> Option<Change<'_>> {
        let (x, y, r) = (i64::from(x), i64::from(y), i64::from(radius));
        self.new_cells.clear();
        for row in (y - r).max(0)..=(y + r).min(HEIGHT as i64 - 1) {
            let dy = row - y;
            // Целый квадрат расстояния <= (r + 0.5)² равносилен <= r * (r + 1).
            let half = (r * (r + 1) - dy * dy).isqrt();
            for col in (x - half).max(0)..=(x + half).min(WIDTH as i64 - 1) {
                if inside(col - x, dy) {
                    self.open(col as usize, row as usize);
                }
            }
        }
        self.change()
    }

    /// Белый маяк и поселения присылают точный список, иногда с повторами.
    pub fn reveal_cells(&mut self, cells: &[Cell]) -> Option<Change<'_>> {
        self.new_cells.clear();
        for &(x, y) in cells {
            let (x, y) = (x as usize, y as usize);
            if x < WIDTH && y < HEIGHT {
                self.open(x, y);
            }
        }
        self.change()
    }

    fn open(&mut self, x: usize, y: usize) {
        let i = y * WIDTH + x;
        if self.explored[i] == 0 {
            self.explored[i] = 1;
            self.new_cells.push(i as u32);
        }
    }

    fn change(&mut self) -> Option<Change<'_>> {
        if self.new_cells.is_empty() {
            return None;
        }
        self.total += self.new_cells.len();
        let (mut left, mut top, mut right, mut bottom) = (WIDTH, HEIGHT, 0, 0);
        for &i in &self.new_cells {
            let (x, y) = (i as usize % WIDTH, i as usize / WIDTH);
            left = left.min(x);
            top = top.min(y);
            right = right.max(x);
            bottom = bottom.max(y);
        }
        Some(Change {
            rect: Rect {
                x: left,
                y: top,
                width: right - left + 1,
                height: bottom - top + 1,
            },
            indices: &self.new_cells,
        })
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Player {
    pub cell: Cell,
    pub perks: u32,
    pub flashlight: bool,
    pub facing: i32,
}

/// Создаётся заново для каждого героя при смене карты.
#[derive(Default)]
pub struct Sight {
    cell: Option<Cell>,
    beam: Option<(Cell, bool)>,
}

impl Sight {
    /// Направление активного луча для слоя тумана.
    pub fn beam_direction(&self) -> Option<i32> {
        self.beam.map(|(_, left)| if left { -1 } else { 1 })
    }

    pub fn beam_tick<'a>(
        &mut self,
        fog: &'a mut Fog,
        surface: Option<&[u8; WIDTH]>,
        player: Player,
    ) -> Option<Change<'a>> {
        if !player.flashlight || radius_at(surface, player.cell, 0) != UNDERGROUND {
            self.beam = None;
            return None;
        }
        let key = (player.cell, player.facing < 0);
        if self.beam.replace(key) == Some(key) {
            return None;
        }
        fog.reveal_cone(player.cell, player.facing)
    }

    /// Поворот на месте открывает луч. При шаге сигнал от луча идёт до круга.
    pub fn tick(
        &mut self,
        fog: &mut Fog,
        surface: Option<&[u8; WIDTH]>,
        player: Player,
        mut changed: impl FnMut(Change<'_>),
    ) {
        if let Some(change) = self.beam_tick(fog, surface, player) {
            changed(change);
        }
        if self.cell.replace(player.cell) != Some(player.cell) {
            let radius = radius_at(surface, player.cell, player.perks);
            if let Some(change) = fog.reveal_around(player.cell, radius) {
                changed(change);
            }
        }
    }
}
