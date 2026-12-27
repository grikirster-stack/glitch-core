//! Мазки и старт на карте (MapEditor, ADR-011). История принадлежит
//! одному сеансу редактирования мира и в сохранение не попадает.
mod geometry;

use super::palette::{Brush, Tools};
use crate::{
    body::center,
    catalog::Tile,
    paws,
    terrain::WIDTH,
    world::GameWorld,
    worldgen::{Cell, Terminal},
};
use alloc::{
    collections::{BTreeSet, VecDeque},
    vec::Vec,
};

const UNDO_MAX: usize = 40;
const NO_CELL: Cell = Cell { x: -1, y: -1 };

/// Один проход кисти от нажатия до отпускания. Счётчики относятся
/// ко всему сеансу, как в MapEditor, и при отмене не уменьшаются.
#[derive(Default)]
pub struct History {
    active: Draft,
    undo: VecDeque<Step>,
    redo: Vec<Step>,
    pub strokes: u64,
    pub painted: u64,
    pub erased: u64,
}

/// Мазок может затронуть одну клетку много раз. Уровень воды в соседней
/// клетке тоже может измениться, даже если на ней не было самой кисти.
#[derive(Default)]
struct Draft {
    last: Option<Cell>,
    seen: BTreeSet<u32>,
    touched: BTreeSet<u32>,
    backed: BTreeSet<u32>,
    step: Step,
    denied: Option<&'static str>,
}

#[derive(Default)]
struct Step {
    tiles: Vec<Change<Layer>>,
    backs: Vec<Change<u8>>,
    terminals: Vec<Terminal>,
    start: Option<(Option<Cell>, Option<Cell>)>,
}

struct Change<T> {
    index: u32,
    before: T,
    after: T,
}

#[derive(Clone, Copy)]
struct Layer {
    tile: Tile,
    level: u8,
}

fn index(c: Cell) -> u32 {
    (c.y as usize * WIDTH + c.x as usize) as u32
}
fn cell(i: u32) -> Cell {
    Cell {
        x: (i as usize % WIDTH) as i32,
        y: (i as usize / WIDTH) as i32,
    }
}

impl Layer {
    fn at(world: &GameWorld, Cell { x, y }: Cell) -> Self {
        let tile = Tile(world.cells.tile(x, y));
        let level = if tile == Tile::LAVA {
            world.cells.lava_at(x, y)
        } else {
            world.cells.water_at(x, y)
        };
        Self { tile, level }
    }
}

impl History {
    pub fn undo_len(&self) -> usize {
        self.undo.len()
    }
    pub fn redo_len(&self) -> usize {
        self.redo.len()
    }

    /// Один ввод. Во время движения нажатая кнопка может менять операцию.
    /// Возвращаем первое объяснение отказа за мазок, как MapEditor._deny.
    pub fn stroke_to(
        &mut self,
        world: &mut GameWorld,
        tools: &Tools,
        at: Cell,
        erase: bool,
        fresh: bool,
    ) -> Option<&'static str> {
        if !world.is_workshop() {
            return None;
        }
        let prev = self.active.last.replace(at);
        let denied = self.active.denied;
        let mut visit = |c| {
            let square = geometry::square(c, tools.size());
            if erase {
                for p in square {
                    if self.active.erase(world, p) {
                        self.erased += 1;
                    }
                }
            } else {
                match tools.brush() {
                    Some(Brush::Start) => {
                        if fresh {
                            if !world.start_fits(c) {
                                self.active.deny("Старт ставят туда, где котик может стоять: в свободную клетку над полом.");
                            } else if world.start_cell() != Some(c) {
                                self.active.set_start(world, Some(c));
                                self.painted += 1;
                            }
                        }
                    }
                    Some(Brush::Tile(tile)) => {
                        for p in square {
                            if self.active.paint(world, p, tile) {
                                self.painted += 1;
                            }
                        }
                    }
                    Some(b) if b.sheath(&world.catalog) != 0 => {
                        let code = b.sheath(&world.catalog);
                        for p in square {
                            if self.active.sheath(world, p, code) {
                                self.painted += 1;
                            }
                        }
                    }
                    None => self.active.deny("Кисть пуста: выбери блок в палитре."),
                    Some(_) => self.active.deny("Эту кисть ещё не перенесли."),
                }
            }
        };
        match prev {
            Some(from) if !fresh && from != NO_CELL => geometry::line(from, at, visit),
            _ => visit(at),
        }
        if denied.is_none() {
            self.active.denied
        } else {
            None
        }
    }

    /// Отпускание пустого мазка сохраняет возможность повторить прошлый.
    pub fn finish(&mut self, world: &GameWorld) -> bool {
        if !world.is_workshop() {
            return false;
        }
        let Some(step) = self.seal(world) else {
            return false;
        };
        if self.undo.len() == UNDO_MAX {
            self.undo.pop_front();
        }
        self.undo.push_back(step);
        self.redo.clear();
        self.strokes += 1;
        true
    }

    /// Например, сразу после касания лёг второй палец для щипка.
    pub fn cancel(&mut self, world: &mut GameWorld) {
        if world.is_workshop() {
            if let Some(step) = self.seal(world) {
                step.apply(world, true);
            }
        }
    }

    pub fn undo(&mut self, world: &mut GameWorld) -> bool {
        if !world.is_workshop() {
            return false;
        }
        self.finish(world);
        let Some(step) = self.undo.pop_back() else {
            return false;
        };
        step.apply(world, true);
        self.redo.push(step);
        true
    }

    pub fn redo(&mut self, world: &mut GameWorld) -> bool {
        if !world.is_workshop() {
            return false;
        }
        self.finish(world);
        let Some(step) = self.redo.pop() else {
            return false;
        };
        step.apply(world, false);
        self.undo.push_back(step);
        true
    }

    fn seal(&mut self, world: &GameWorld) -> Option<Step> {
        let mut step = core::mem::take(&mut self.active).step;
        if step.tiles.is_empty()
            && step.backs.is_empty()
            && step.terminals.is_empty()
            && step.start.is_none()
        {
            return None;
        }
        for change in &mut step.tiles {
            change.after = Layer::at(world, cell(change.index));
        }
        for change in &mut step.backs {
            change.after = world.backs[change.index as usize];
        }
        Some(step)
    }
}

impl Draft {
    fn set_start(&mut self, world: &mut GameWorld, at: Option<Cell>) {
        let pair = self
            .step
            .start
            .get_or_insert_with(|| (world.start_cell(), at));
        pair.1 = at;
        world.set_start(at);
    }

    fn deny(&mut self, message: &'static str) {
        self.denied.get_or_insert(message);
    }

    fn note(&mut self, i: u32, before: Layer) {
        if self.touched.insert(i) {
            self.step.tiles.push(Change {
                index: i,
                before,
                after: before,
            });
        }
    }

    fn set(&mut self, world: &mut GameWorld, c: Cell, tile: Tile) -> bool {
        let old = Layer::at(world, c);
        if old.tile == tile {
            return false;
        }
        self.note(index(c), old);
        world
            .cells
            .set_tile_observed(c.x, c.y, tile.0, |i, id, level| {
                self.note(
                    i as u32,
                    Layer {
                        tile: Tile(id),
                        level,
                    },
                );
            });
        world.notice();
        true
    }

    fn drop_terminal(&mut self, world: &mut GameWorld, c: Cell) {
        if let Some(i) = world.land.terminals.iter().position(|t| t.cell == c) {
            let mut file = world.rest.take("world");
            let chapters = world.terminal_chapters(&mut file);
            file.set("terminal_chapters", chapters);
            world.rest.set("world", file);
            self.step.terminals.push(world.land.terminals.remove(i));
        }
    }

    fn paint(&mut self, world: &mut GameWorld, c: Cell, tile: Tile) -> bool {
        if world.building_at(c).is_some() {
            return false;
        }
        if tile == Tile::VENT_GRATE && !world.land.vents.contains(&c) {
            self.deny("Решётку ставят на вентиляцию.");
            return false;
        }
        self.drop_terminal(world, c);
        self.set(world, c, tile)
    }

    fn sheath(&mut self, world: &mut GameWorld, c: Cell, code: u8) -> bool {
        let i = index(c);
        let back = &mut world.backs[i as usize];
        if *back == code {
            return false;
        }
        if self.backed.insert(i) {
            self.step.backs.push(Change {
                index: i,
                before: *back,
                after: code,
            });
        }
        *back = code;
        true
    }

    fn erase(&mut self, world: &mut GameWorld, c: Cell) -> bool {
        if !self.seen.insert(index(c)) {
            return false;
        }
        let Cell { x, y } = c;
        if world.start_cell() == Some(c) {
            self.set_start(world, None);
            return true;
        }
        // Эти объекты лежат выше блока. Пока не перенесено снятие каждого
        // из них с содержимым и откатом, нельзя протирать слой под ним.
        if world.building_at(c).is_some() || world.cable.cabin_near(center((x, y)), 0.).is_some() {
            self.deny("Ластик пока не снимает постройки и гондолы.");
            return false;
        }
        let old = Layer::at(world, c);
        if old.tile != Tile::AIR {
            self.drop_terminal(world, c);
            self.set(world, c, Tile::AIR);
            for (x, y) in paws::floating_near(&world.space(), (x, y), old.tile) {
                self.set(world, Cell { x, y }, Tile::AIR);
            }
            true
        } else if old.level != 0 {
            self.note(index(c), old);
            world.cells.set_water(x, y, 0);
            true
        } else {
            self.sheath(world, c, 0)
        }
    }
}

impl Step {
    fn apply(&self, world: &mut GameWorld, undo: bool) {
        // Порядок первой записи важен при вытеснении воды из соседних клеток.
        for change in &self.tiles {
            let Cell { x, y } = cell(change.index);
            let (to, from) = if undo {
                (change.before, change.after)
            } else {
                (change.after, change.before)
            };
            // Воду самого мазка убираем. Натёкшую после него вытеснит set_tile.
            if from.tile != Tile::LAVA
                && from.level > 0
                && world.cells.water_at(x, y) > 0
                && world.cells.solid(to.tile.0)
            {
                world.cells.set_water(x, y, 0);
            }
            world.set_tile(x, y, to.tile.0);
            match to.tile {
                Tile::WATER | Tile::AIR if world.cells.water_at(x, y) != to.level => {
                    world.cells.set_water(x, y, to.level)
                }
                Tile::LAVA if world.cells.lava_at(x, y) != to.level => {
                    world.cells.set_lava(x, y, to.level)
                }
                _ => (),
            }
        }
        for change in &self.backs {
            world.backs[change.index as usize] = if undo { change.before } else { change.after };
        }
        for &terminal in &self.terminals {
            world.land.terminals.retain(|t| t.cell != terminal.cell);
            if undo {
                world.land.terminals.push(terminal);
            }
        }
        if let Some((before, after)) = self.start {
            world.set_start(if undo { before } else { after });
        }
    }
}
