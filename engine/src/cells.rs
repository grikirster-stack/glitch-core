//! Клетки мира: порода, вода и лава. Правила `set_tile` и разделов «ВОДА» и «ЛАВА»
//! из scripts/autoload/world.gd без рисования, звука и сети.
//! Порядок очередей повторяет игру: от него зависит, куда уйдёт каждая порция.

mod lava;
mod water;

use crate::{
    catalog::{Catalog, Tile},
    state::State,
    terrain::{tile::*, HEIGHT, WIDTH},
};
use alloc::{boxed::Box, vec, vec::Vec};

pub use lava::LAVA_FULL;
pub use water::{VISIBLE, WATER_FULL};

const AREA: usize = WIDTH * HEIGHT;
/// Шагов по 1/60 секунды между пересчётами: `FLUID_STEP` 0,05 с и `LAVA_STEP` 0,3 с.
const WATER_STEPS: u32 = 3;
const LAVA_STEPS: u32 = 18;

type Dir = (i32, i32);
const UP: Dir = (0, -1);
const DOWN: Dir = (0, 1);
const LEFT: Dir = (-1, 0);
const RIGHT: Dir = (1, 0);

/// Счётчики мира, по которым игра и сценарии судят о ходе симуляции.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, State)]
pub struct Stats {
    /// `fluid_ticks`: пересчётов воды с непустой очередью.
    pub water_ticks: u32,
    /// `fluid_steps`: пересчитано клеток воды.
    pub water_steps: u32,
    /// `fluid_scan_cells`: клеток просмотрено в поисках берегов.
    pub scanned: u32,
    /// `lava_ticks`: пересчётов лавы с непустой очередью.
    pub lava_ticks: u32,
    /// `lava_hisses`: клеток лавы стало твёрдыми.
    pub cooled: u32,
    /// `water_boiled`: порций воды ушло паром.
    pub boiled: u32,
}

/// Ряды, где уровень воды менялся с прошлого показа (`_water_rows`).
struct Rows([bool; HEIGHT]);

impl Default for Rows {
    /// Мир из снимка ещё не показывали.
    fn default() -> Self {
        Self([true; HEIGHT])
    }
}

#[derive(State)]
pub struct Cells {
    tiles: Box<[u8]>,
    water: Box<[u8]>,
    lava: Box<[u8]>,
    /// Твёрдость по номеру клетки. Блоки мира сервера могут её менять.
    solid: [bool; 256],
    pub stats: Stats,
    water_queue: Queue,
    lava_queue: Queue,
    water_wait: u32,
    lava_wait: u32,
    // Буферы пересчёта живут вместе с миром, чтобы шаг не выделял память.
    moved: Vec<u32>,
    front: Vec<u32>,
    #[state(skip)]
    seen: Marks,
    /// Сколько раз клетка становилась твёрдой или переставала ею быть (`solid_rev`).
    revision: u32,
    /// Для показа, миру они не нужны: у двух игроков кадры идут не в лад, а мир один.
    #[state(skip)]
    stirred: Rows,
    /// Клетки, где сменился номер тайла. Вода сюда не попадает: она не светит и луч не держит.
    changed: Vec<u32>,
    /// Клетки, где лава стала твёрдой.
    cooled: Vec<u32>,
}

impl Cells {
    /// Мир сразу после генерации: водоёмы и лава полные. Вода над пустотой
    /// ждёт пересчёта, лава стоит, пока её не потревожат.
    pub fn new(catalog: &Catalog, tiles: Box<[u8]>) -> Self {
        let water = tiles
            .iter()
            .map(|&t| if t == WATER { WATER_FULL } else { 0 })
            .collect();
        let mut cells = Self::with_water(catalog, tiles, water);
        for i in 0..AREA {
            let (x, y) = place(i);
            let below = cells.tile(x, y + 1);
            if cells.tiles[i] == WATER && below != WATER && !cells.solid(below) {
                cells.water_queue.push(i);
            }
        }
        cells
    }

    /// Мир из сохранения: уровни воды, её очередь и секунды с последнего такта
    /// (`fluid`, `fluid_queue`, `fluid_timer`). Уровней лавы в файле нет,
    /// каждая её клетка снова полная.
    pub fn restore(
        catalog: &Catalog,
        tiles: Box<[u8]>,
        water: Box<[u8]>,
        queue: &[u32],
        timer: f64,
    ) -> Self {
        let mut cells = Self::with_water(catalog, tiles, water);
        cells.water_wait = ((timer * 60.0 + 0.5) as u32).min(WATER_STEPS - 1);
        for &cell in queue {
            if (cell as usize) < AREA {
                cells.water_queue.push(cell as usize);
            }
        }
        if cells.water_queue.is_empty() {
            cells.wake_slopes();
        }
        cells
    }

    /// Секунды с последнего такта воды, как их хранит файл мира.
    pub fn water_timer(&self) -> f64 {
        f64::from(self.water_wait) / 60.0
    }

    fn with_water(catalog: &Catalog, tiles: Box<[u8]>, water: Box<[u8]>) -> Self {
        assert_eq!((tiles.len(), water.len()), (AREA, AREA));
        let lava = tiles
            .iter()
            .map(|&t| if t == LAVA { LAVA_FULL } else { 0 })
            .collect();
        Self {
            tiles,
            water,
            lava,
            solid: core::array::from_fn(|id| catalog.tile(Tile(id as u8)).solid),
            stats: Stats::default(),
            water_queue: Queue::new(),
            lava_queue: Queue::new(),
            water_wait: 0,
            lava_wait: 0,
            moved: Vec::new(),
            front: Vec::new(),
            seen: Marks::default(),
            revision: 0,
            stirred: Rows([false; HEIGHT]),
            changed: Vec::new(),
            cooled: Vec::new(),
        }
    }

    /// Один шаг симуляции, 1/60 секунды. В Godot таймеры сбрасываются без остатка,
    /// и при другой частоте кадров жидкости текут медленнее. Эталон — 60 кадров.
    pub fn step(&mut self) {
        self.changed.clear();
        self.cooled.clear();
        self.lava_wait += 1;
        if self.lava_wait == LAVA_STEPS {
            self.lava_wait = 0;
            self.flow_lava();
        }
        self.water_wait += 1;
        if self.water_wait == WATER_STEPS {
            self.water_wait = 0;
            self.flow_water();
        }
    }

    /// Черновик тех же клеток. Менять его можно как угодно, а сам он не живёт: вода и лава в нём стоят.
    pub(crate) fn draft(&self) -> Self {
        Self {
            tiles: self.tiles.clone(),
            water: self.water.clone(),
            lava: self.lava.clone(),
            solid: self.solid,
            stats: self.stats,
            water_queue: Queue::new(),
            lava_queue: Queue::new(),
            water_wait: 0,
            lava_wait: 0,
            moved: Vec::new(),
            front: Vec::new(),
            seen: Marks::default(),
            revision: self.revision,
            stirred: Rows(self.stirred.0),
            changed: Vec::new(),
            cooled: Vec::new(),
        }
    }

    /// Снова сделать черновик таким, как `cells`. Новой памяти это не просит, и делать так можно на каждом кадре.
    pub(crate) fn redraw(&mut self, cells: &Self) {
        self.tiles.copy_from_slice(&cells.tiles);
        self.water.copy_from_slice(&cells.water);
        self.lava.copy_from_slice(&cells.lava);
        (self.solid, self.stats) = (cells.solid, cells.stats);
        (self.revision, self.stirred.0) = (cells.revision, cells.stirred.0);
        self.water_queue.forget();
        self.lava_queue.forget();
        self.changed.clear();
        self.cooled.clear();
    }

    /// На экране был этот черновик. Где вода в нём стояла иначе, её пора нарисовать заново.
    pub(crate) fn wipe(&mut self, draft: &Self) {
        let rows = self.water.chunks(WIDTH).zip(draft.water.chunks(WIDTH));
        for (stirred, (now, then)) in self.stirred.0.iter_mut().zip(rows) {
            *stirred |= now != then;
        }
    }

    pub fn tiles(&self) -> &[u8] {
        &self.tiles
    }

    pub fn solid(&self, tile: u8) -> bool {
        self.solid[usize::from(tile)]
    }

    /// Твёрдость по номеру клетки целиком, для лучей и света.
    pub fn solids(&self) -> &[bool] {
        &self.solid
    }

    /// Номер растёт, когда меняется твёрдость хоть одной клетки. По нему то, что опирается
    /// на клетки, узнаёт, не пора ли проверить опору.
    pub fn revision(&self) -> u32 {
        self.revision
    }

    /// Ряды, где вода изменилась с прошлого вызова. Для рисования.
    pub fn take_stirred(&mut self) -> [bool; HEIGHT] {
        core::mem::replace(&mut self.stirred.0, [false; HEIGHT])
    }

    /// Клетки, которые с прошлого раза сменил игрок или лава. Свету и лучам надо их пересчитать.
    pub(crate) fn take_changed(&mut self) -> Vec<u32> {
        core::mem::take(&mut self.changed)
    }

    /// Клетки, где с прошлого раза остыла лава: от воды или от блока, который в неё поставили.
    pub(crate) fn take_cooled(&mut self) -> Vec<u32> {
        core::mem::take(&mut self.cooled)
    }

    /// За боковыми краями и дном мира камень, над миром воздух.
    pub fn tile(&self, x: i32, y: i32) -> u8 {
        match cell(x, y) {
            Some(i) => self.tiles[i],
            None if y < 0 && (0..WIDTH as i32).contains(&x) => AIR,
            None => BEDROCK,
        }
    }

    /// Меняет клетку и будит соседние жидкости. Твёрдый блок вытесняет воду
    /// к поверхности, новая вода и лава занимают клетку целиком.
    pub fn set_tile(&mut self, x: i32, y: i32, tile: u8) {
        self.set_tile_observed(x, y, tile, |_, _, _| {});
    }

    /// Кладёт разом клетки взрыва (`World.apply_blast_cells`). Воду они не будят: рядом с ней взрыв
    /// ничего не трогает.
    pub(crate) fn lay(&mut self, cells: impl Iterator<Item = (usize, u8)>) {
        let mut melted = Vec::new();
        for (i, tile) in cells {
            let old = core::mem::replace(&mut self.tiles[i], tile);
            if old != tile {
                self.changed.push(i as u32);
            }
            let moved = self.solid(tile) != self.solid(old);
            self.revision = self.revision.wrapping_add(moved.into());
            self.stirred.0[i / WIDTH] = true;
            if tile == LAVA || old == LAVA {
                self.lava[i] = if tile == LAVA { LAVA_FULL } else { 0 };
                melted.push(i);
            }
        }
        for i in melted {
            self.wake_lava(i);
        }
    }

    /// При вытеснении воды редактор запоминает каждую затронутую клетку
    /// до изменения, даже если изменится один уровень без смены тайла.
    pub(crate) fn set_tile_observed(
        &mut self,
        x: i32,
        y: i32,
        tile: u8,
        pushed_to: impl FnMut(usize, u8, u8),
    ) {
        let Some(i) = cell(x, y) else { return };
        let old = core::mem::replace(&mut self.tiles[i], tile);
        if old != tile {
            self.changed.push(i as u32);
        }
        let hard = self.solid(tile);
        self.revision = self.revision.wrapping_add((hard != self.solid(old)).into());
        if tile != LAVA {
            self.lava[i] = 0;
        } else if self.lava[i] == 0 {
            self.lava[i] = LAVA_FULL;
        }
        self.wake_lava(i);
        self.stirred.0[i / WIDTH] = true;
        if old == LAVA && hard {
            self.stats.cooled += 1;
            self.cooled.push(i as u32);
        }
        if tile != WATER {
            let pushed = core::mem::take(&mut self.water[i]);
            if hard {
                self.push_water_out(i, i32::from(pushed), pushed_to);
            }
        } else if self.water[i] < VISIBLE {
            self.water[i] = WATER_FULL;
        }
        self.wake_water(i, [LEFT, RIGHT, UP, DOWN]);
        // Клетка открылась — сюда стечёт и вода с края ямки: она стоит наискосок сверху.
        if matches!(tile, AIR | WATER) {
            for next in [(-1, -1), (1, -1)].into_iter().filter_map(|d| near(i, d)) {
                self.water_queue.push(next);
            }
        }
    }
}

/// Клетки, ждущие пересчёта, по порядку и без повторов.
#[derive(State)]
struct Queue {
    cells: Vec<u32>,
    waiting: Box<[bool]>,
    spare: Vec<u32>,
}

impl Queue {
    fn new() -> Self {
        Self {
            cells: Vec::new(),
            waiting: vec![false; AREA].into_boxed_slice(),
            spare: Vec::new(),
        }
    }

    fn push(&mut self, i: usize) {
        if !core::mem::replace(&mut self.waiting[i], true) {
            self.cells.push(i as u32);
        }
    }

    fn is_empty(&self) -> bool {
        self.cells.is_empty()
    }

    /// Отдаёт накопленное. Клетка вернётся в очередь только после `release`.
    fn take(&mut self) -> Vec<u32> {
        core::mem::replace(&mut self.cells, core::mem::take(&mut self.spare))
    }

    fn release(&mut self, i: usize) {
        self.waiting[i] = false;
    }

    fn recycle(&mut self, mut batch: Vec<u32>) {
        batch.clear();
        self.spare = batch;
    }

    /// Никого больше не ждать.
    fn forget(&mut self) {
        for i in self.cells.drain(..) {
            self.waiting[i as usize] = false;
        }
    }
}

/// Отметки «уже были здесь» для обходов. Новый обход не чистит всю карту.
struct Marks {
    stamps: Box<[u32]>,
    now: u32,
}

impl Default for Marks {
    fn default() -> Self {
        Self {
            stamps: vec![0; AREA].into_boxed_slice(),
            now: 0,
        }
    }
}

impl Marks {
    fn start(&mut self) {
        self.now = self.now.wrapping_add(1);
        if self.now == 0 {
            self.stamps.fill(0);
            self.now = 1;
        }
    }

    fn has(&self, i: usize) -> bool {
        self.stamps[i] == self.now
    }

    /// Возвращает `true` при первом посещении.
    fn visit(&mut self, i: usize) -> bool {
        core::mem::replace(&mut self.stamps[i], self.now) != self.now
    }
}

fn cell(x: i32, y: i32) -> Option<usize> {
    ((0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y))
        .then(|| y as usize * WIDTH + x as usize)
}

fn place(i: usize) -> (i32, i32) {
    ((i % WIDTH) as i32, (i / WIDTH) as i32)
}

fn near(i: usize, (dx, dy): Dir) -> Option<usize> {
    let (x, y) = place(i);
    cell(x + dx, y + dy)
}
