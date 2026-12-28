//! Мазки и старт на карте (MapEditor, ADR-011). История принадлежит
//! одному сеансу редактирования мира и в сохранение не попадает.
pub mod area;
mod blast;
mod furniture;
mod geometry;
mod paste;
mod plants;
mod seed;
pub use paste::sketch_rect;
pub use seed::sow_cells;

use super::palette::{Brush, Tools};
use crate::{
    body::center,
    catalog::{Item, Machine, Place, Tile},
    paws,
    terrain::WIDTH,
    world::{cable::CableEdit, GameWorld, Lift},
    worldgen::{Cell, Terminal},
};
use alloc::{
    boxed::Box,
    collections::{BTreeSet, VecDeque},
    vec::Vec,
};
use blast::Blast;
use furniture::{Furniture, Turn};

const UNDO_MAX: usize = 40;
const NO_CELL: Cell = Cell { x: -1, y: -1 };

/// Один проход кисти от нажатия до отпускания. Счётчики относятся
/// ко всему сеансу, как в MapEditor, и при отмене не уменьшаются.
#[derive(Default)]
pub struct History {
    active: Draft,
    lift: Option<Lift>,
    undo: VecDeque<Step>,
    redo: Vec<Step>,
    fragments: Vec<(Cell, Machine)>,
    turn_note: Option<&'static str>,
    garden: plants::Garden,
    /// Сколько секунд открыт редактор.
    clock: f64,
    pub strokes: u64,
    pub painted: u64,
    pub erased: u64,
    pub seeded: u64,
    seed_rng: Option<crate::rng::Rng>,
    pub sketches_placed: u64,
    sketch_notes: Vec<&'static str>,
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
    removed: Vec<Furniture>,
    added: Vec<Furniture>,
    turn: Option<Turn>,
    planted: Vec<usize>,
    uprooted: Vec<usize>,
    start: Option<(Option<Cell>, Option<Cell>)>,
    blast: Option<Box<Blast>>,
    cable: Option<Box<CableEdit>>,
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
    /// Постройки, снятые мазком, отменой или повтором. Клиент
    /// показывает осколки, не вызывая тревогу и звук разрушения в игре.
    pub fn take_fragments(&mut self) -> impl Iterator<Item = (Cell, Machine)> + '_ {
        self.fragments.drain(..)
    }

    /// Подсказка про установку опоры, каната или гондолы.
    pub fn take_lift(&mut self) -> Option<Lift> {
        self.lift.take()
    }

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
        self.fragments.clear();
        if !world.is_workshop() {
            return None;
        }
        self.lift = None;
        let prev = self.active.last.replace(at);
        let denied = self.active.denied;
        let seed = tools.brush().and_then(Brush::seed_kind);
        let mut visit = |c| {
            let square = geometry::square(c, tools.size());
            if erase {
                for p in square {
                    if self
                        .active
                        .erase(world, p, &mut self.garden, &mut self.fragments)
                    {
                        self.erased += 1;
                    }
                }
            } else {
                match (tools.brush(), seed) {
                    (Some(Brush::Worker), _) => {
                        // Наём и отпуск сразу меняют хозяйство, без шага истории.
                        if fresh {
                            match world.paint_worker(c) {
                                Ok(()) => self.painted += 1,
                                Err(why) => self.active.deny(why),
                            }
                        }
                    }
                    (Some(Brush::Start), _) => {
                        if fresh {
                            if !world.start_fits(c) {
                                self.active.deny("Старт ставят туда, где котик может стоять: в свободную клетку над полом.");
                            } else if world.start_cell() != Some(c) {
                                self.active.set_start(world, Some(c));
                                self.painted += 1;
                            }
                        }
                    }
                    (Some(Brush::Tile(tile)), _) => {
                        for p in square {
                            if self.active.paint(world, p, tile) {
                                self.painted += 1;
                            }
                        }
                    }
                    (Some(b), Some(kind)) => {
                        if world.building_at(c).is_none() {
                            let signed = matches!(b, Brush::SeedDna(_));
                            match world.paint_plant(c, kind, signed) {
                                Ok(i) => {
                                    self.active.step.planted.push(i);
                                    self.painted += 1;
                                    if fresh && signed && world.sower.dna == 0 {
                                        self.garden.hint();
                                    }
                                }
                                Err(why) if fresh => self.active.deny(plants::denial(why)),
                                Err(_) => (),
                            }
                        }
                    }
                    (Some(b), _) if b.sheath(&world.catalog) != 0 => {
                        let code = b.sheath(&world.catalog);
                        for p in square {
                            if self.active.sheath(world, p, code) {
                                self.painted += 1;
                            }
                        }
                    }
                    (Some(Brush::Item(Item::GONDOLA)), _) => {
                        if fresh
                            && (c.x as usize) < WIDTH
                            && (c.y as usize) < crate::terrain::HEIGHT
                        {
                            self.lift = Some(self.hang(world, c));
                        }
                    }
                    (Some(Brush::Item(item)), _) => {
                        if let Place::Machine(kind) = world.catalog.item(item).place {
                            if self.place(world, c, kind, fresh) {
                                self.painted += 1;
                            }
                        } else {
                            self.active.deny("Эту кисть ещё не перенесли.");
                        }
                    }
                    (None, _) => self.active.deny("Кисть пуста: выбери блок в палитре."),
                    (Some(_), _) => self.active.deny("Эту кисть ещё не перенесли."),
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
        self.push(step);
        self.strokes += 1;
        true
    }

    fn hang(&mut self, world: &mut GameWorld, cell: Cell) -> Lift {
        let Some(pylon) = world.pylon_at_mast(cell) else {
            return Lift::NoPylon;
        };
        if !world.cable.tied(pylon).is_empty() && world.cable.cabin_on_line(pylon).is_none() {
            self.active.step.watch(world, pylon);
        }
        world.hang_gondola(pylon)
    }

    fn place(&mut self, world: &mut GameWorld, c: Cell, kind: Machine, fresh: bool) -> bool {
        if !self.active.place(world, c, kind, fresh) {
            return false;
        }
        if kind == Machine::Pylon {
            self.lift = Some(match world.neighbor(c) {
                Ok(end) => {
                    self.active.step.watch(world, end);
                    world.tie_pylon(c, end)
                }
                Err(why) => Lift::Loose(why),
            });
        }
        true
    }

    fn push(&mut self, step: Step) {
        if self.undo.len() == UNDO_MAX {
            self.undo.pop_front();
        }
        self.undo.push_back(step);
        self.redo.clear();
    }

    /// Например, сразу после касания лёг второй палец для щипка.
    /// Возвращает true, если живой мир уже не даёт откатить мазок.
    /// Тогда он остаётся обычным шагом и должен попасть в автосохранение.
    pub fn cancel(&mut self, world: &mut GameWorld) -> bool {
        self.fragments.clear();
        if !world.is_workshop() {
            return false;
        }
        let Some(mut step) = self.seal(world) else {
            return false;
        };
        if step.cable.as_ref().is_some_and(|edit| !edit.fits(world)) {
            self.push(step);
            self.strokes += 1;
            return true;
        }
        step.apply(world, true, &mut self.garden);
        false
    }

    pub fn undo(&mut self, world: &mut GameWorld) -> bool {
        self.fragments.clear();
        if !world.is_workshop() {
            return false;
        }
        self.finish(world);
        let Some(mut step) = self.undo.pop_back() else {
            return false;
        };
        // Если мир изменился вне редактора, нельзя ни затереть новый
        // сундук, ни записать его в повтор вместо старого.
        if !step.fits(world, true) {
            self.undo.push_back(step);
            return false;
        }
        step.apply(world, true, &mut self.garden);
        self.fragments
            .extend(step.added.iter().map(|b| (b.cell, b.kind)));
        self.redo.push(step);
        true
    }

    pub fn redo(&mut self, world: &mut GameWorld) -> bool {
        self.fragments.clear();
        if !world.is_workshop() {
            return false;
        }
        self.finish(world);
        let Some(mut step) = self.redo.pop() else {
            return false;
        };
        if !step.fits(world, false) {
            self.redo.push(step);
            return false;
        }
        step.apply(world, false, &mut self.garden);
        self.fragments
            .extend(step.removed.iter().map(|b| (b.cell, b.kind)));
        self.undo.push_back(step);
        true
    }

    /// В файл при ручной записи могут попасть и изменения ещё не
    /// отпущенной кисти. Отмена такого жеста снова изменит карту.
    pub fn pending_changes(&self) -> bool {
        let step = &self.active.step;
        !step.tiles.is_empty()
            || !step.backs.is_empty()
            || !step.terminals.is_empty()
            || !step.removed.is_empty()
            || !step.added.is_empty()
            || !step.planted.is_empty()
            || !step.uprooted.is_empty()
            || step.start.is_some()
            || step.cable.is_some()
    }

    fn seal(&mut self, world: &GameWorld) -> Option<Step> {
        if self
            .active
            .step
            .cable
            .as_mut()
            .is_some_and(|edit| !edit.seal(world))
        {
            self.active.step.cable = None;
        }
        let changed = self.pending_changes();
        let mut step = core::mem::take(&mut self.active).step;
        if !changed {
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

    fn remove_furniture(
        &mut self,
        world: &mut GameWorld,
        i: usize,
        fragments: &mut Vec<(Cell, Machine)>,
    ) -> bool {
        let c = world.buildings[i].cell;
        let kind = world.buildings[i].kind;
        let placement = world.buildings[i].placement;
        let camp = world.camp_chest() == Some(c);
        if kind == Machine::Pylon {
            if let Err(why) = world.check_eraser(i) {
                self.deny(why);
                return false;
            }
            self.step.watch(world, c);
        }
        match world.erase_furniture(i) {
            Ok(saved) => {
                if kind == Machine::Pylon {
                    world.cable.untie(c);
                }
                fragments.push((c, kind));
                // Сменили кнопку внутри мазка и тут же стёрли свою постройку.
                if let Some(i) = self.step.added.iter().position(|b| b.cell == c) {
                    self.step.added.remove(i);
                } else {
                    self.step.removed.push(Furniture {
                        cell: c,
                        kind,
                        placement,
                        camp,
                        saved: Some(saved),
                    });
                }
                true
            }
            Err(why) => {
                self.deny(why);
                false
            }
        }
    }

    fn erase(
        &mut self,
        world: &mut GameWorld,
        c: Cell,
        garden: &mut plants::Garden,
        fragments: &mut Vec<(Cell, Machine)>,
    ) -> bool {
        if !self.seen.insert(index(c)) {
            return false;
        }
        let Cell { x, y } = c;
        if world.start_cell() == Some(c) {
            self.set_start(world, None);
            return true;
        }
        if let Some(i) = world.building_at(c) {
            return self.remove_furniture(world, i, fragments);
        }
        if let Some(cabin) = world.cable.cabin_near(center((x, y)), 0.) {
            if !world.can_lift_cabin(cabin) {
                self.deny("Дождись, пока гондола освободится от груза или пассажира.");
                return false;
            }
            self.step.watch(world, cabin.span().0);
            let id = cabin.id;
            return world.cable.take(id).is_some();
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
        } else if world.backs[index(c) as usize] != 0 {
            self.sheath(world, c, 0)
        } else if let Some(i) = world.editor_trunk(c) {
            let p = &world.plants[i];
            if p.anchor || p.kind.is_fixed() {
                self.deny(plants::protected(p.kind, world.land.biome));
                return false;
            }
            garden.set_alive(world, i, false);
            self.step.uprooted.push(i);
            true
        } else {
            false
        }
    }
}

/// Клетки как до мазка (`undo`) или после него. Порядок первой записи важен при вытеснении воды
/// из соседних клеток.
fn relay(world: &mut GameWorld, tiles: &[Change<Layer>], undo: bool) {
    for change in tiles {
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
}

impl Step {
    fn watch(&mut self, world: &GameWorld, at: Cell) {
        self.cable
            .get_or_insert_with(Default::default)
            .watch(world, at);
    }

    fn apply(&mut self, world: &mut GameWorld, undo: bool, garden: &mut plants::Garden) {
        if let Some(blast) = &mut self.blast {
            return blast.swap(world, garden);
        }
        self.apply_turn(world, undo);
        let (gone, born) = if undo {
            (&mut self.added, &mut self.removed)
        } else {
            (&mut self.removed, &mut self.added)
        };
        // На прогулке игрок мог переложить вещи. Запоминаем состояние
        // непосредственно перед снятием и при отмене, и при повторе.
        for entry in gone {
            if let Some(i) = world.building_at(entry.cell) {
                if world.buildings[i].kind == entry.kind
                    && world.buildings[i].placement == entry.placement
                {
                    entry.saved = world.erase_furniture(i).ok();
                }
            }
        }
        relay(world, &self.tiles, undo);
        for change in &self.backs {
            world.backs[change.index as usize] = if undo { change.before } else { change.after };
        }
        for entry in born {
            if let Some(saved) = entry.saved.take() {
                world.restore_furniture(saved, entry.camp, entry.placement);
            }
        }
        if let Some(edit) = &mut self.cable {
            edit.swap(&mut world.cable);
        }
        for &i in &self.planted {
            garden.set_alive(world, i, !undo);
        }
        for &i in &self.uprooted {
            garden.set_alive(world, i, undo);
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
