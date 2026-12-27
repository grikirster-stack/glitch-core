//! Взрыв под редактором — шаг отмены (`MapEditor.note_blast`, `_swap_blast`): карту строят часами, поэтому
//! «Отменить» возвращает породу, воду, поваленные деревья, небо и сам заряд с погашенным фитилём.
use super::{cell, index, plants::Garden, relay, Change, History, Layer, Step};
use crate::{
    catalog::Tile,
    godot::Variant,
    math::Vec2,
    terrain::{HEIGHT, WIDTH},
    world::{blast_depth, GameWorld, Omen, STEP},
    worldgen::{Area, Cell},
};
use alloc::{boxed::Box, collections::BTreeMap, vec, vec::Vec};

/// Взрывы чаще этого отменяются разом: ряд зарядов хлопает по очереди.
const JOIN: f64 = 2.5;
/// Настолько дальше круга взрыв меняет карту: сбоку и снизу утекает вода, сверху осыпается порода.
const MARGIN: i32 = 8;
const ABOVE: i32 = 34;

/// Карта до взрывов. После отмены здесь лежит то, что было после них.
pub(super) struct Blast {
    map: Map,
    areas: Vec<Area>,
    charges: Charges,
    /// Когда гремело в последний раз.
    at: f64,
}

/// Заряды по клеткам. `None` — на этой карте заряда в клетке нет.
type Charges = BTreeMap<u32, Option<Cold>>;

/// Заряд с погашенным фитилём.
struct Cold {
    saved: Variant,
    placement: u64,
}

struct Map {
    tiles: Vec<u8>,
    water: Vec<u8>,
    lava: Vec<u8>,
    alive: Vec<bool>,
    /// С какой строки в каждом столбце начинается задняя стена.
    walls: [u8; WIDTH],
}

impl Map {
    fn of(world: &GameWorld) -> Self {
        Self {
            tiles: world.cells.tiles().to_vec(),
            water: world.cells.water().to_vec(),
            lava: world.cells.lava().to_vec(),
            alive: world.plants.iter().map(|plant| plant.alive).collect(),
            walls: world.walls,
        }
    }

    fn layer(&self, i: usize) -> Layer {
        let tile = Tile(self.tiles[i]);
        let level = if tile == Tile::LAVA {
            self.lava[i]
        } else {
            self.water[i]
        };
        Layer { tile, level }
    }

    fn differs(&self, other: &Self, i: usize) -> bool {
        self.tiles[i] != other.tiles[i]
            || self.water[i] != other.water[i]
            || self.lava[i] != other.lava[i]
    }
}

fn cold(world: &GameWorld, i: usize) -> Cold {
    Cold {
        saved: world.cold_charge(i),
        placement: world.buildings[i].placement,
    }
}

/// Где взрыв с таким кругом мог изменить карту.
fn reach(Cell { x, y }: Cell, radius: i32) -> Area {
    let (side, depth) = (radius + MARGIN, blast_depth(radius));
    Area {
        x: x - side,
        y: y - depth - ABOVE,
        w: side * 2 + 1,
        h: depth * 2 + ABOVE + MARGIN + 1,
    }
}

impl History {
    /// Шаг мира под редактором. `true` — взорвался заряд: это шаг отмены, и карту пора записать.
    pub fn live(&mut self, world: &mut GameWorld, center: Vec2) -> bool {
        self.clock += STEP;
        if !world.blast_is_near() {
            world.step_editing(center);
            return false;
        }
        // Начатый мазок закончился до взрыва, дальше идёт следующий.
        self.finish(world);
        let map = Map::of(world);
        let charges: Vec<_> = world
            .charges()
            .map(|i| (world.buildings[i].cell, cold(world, i)))
            .collect();
        let alive = world.plants.iter().enumerate();
        let alive = alive.filter(|(_, plant)| plant.alive);
        let fruit: Vec<_> = alive.map(|(i, plant)| (i, plant.fruit)).collect();
        world.step_editing(center);
        let areas: Vec<_> = world
            .omens
            .iter()
            .filter_map(|omen| match *omen {
                Omen::Blast { cell, radius } => Some(reach(cell, radius)),
                _ => None,
            })
            .collect();
        if areas.is_empty() {
            return false;
        }
        for (i, fruit) in fruit {
            self.garden.remember(i, fruit);
        }
        let is_fresh = |step: &Step| {
            let last = step.blast.as_ref().map(|blast| blast.at);
            last.is_some_and(|at| self.clock - at <= JOIN)
        };
        if !(self.redo.is_empty() && self.undo.back().is_some_and(is_fresh)) {
            let blast = Box::new(Blast {
                map,
                areas: Vec::new(),
                charges: Charges::new(),
                at: 0.,
            });
            self.push(Step {
                blast: Some(blast),
                ..Step::default()
            });
        }
        let last = self.undo.back_mut().and_then(|step| step.blast.as_mut());
        if let Some(blast) = last {
            blast.at = self.clock;
            for (at, charge) in charges {
                if areas.iter().any(|area| area.contains(at.x, at.y)) {
                    blast.charges.insert(index(at), Some(charge));
                }
            }
            blast.areas.extend(areas);
        }
        true
    }
}

impl Blast {
    /// Чем эта карта вокруг взрывов отличается от нынешней.
    fn changes(&self, now: &Map) -> Vec<Change<Layer>> {
        let mut seen = vec![false; now.tiles.len()];
        let mut changes = Vec::new();
        for area in &self.areas {
            let rows = area.y.max(0)..(area.y + area.h).min(HEIGHT as i32);
            let columns = area.x.max(0)..(area.x + area.w).min(WIDTH as i32);
            for i in rows.flat_map(|y| columns.clone().map(move |x| index(Cell { x, y }))) {
                let place = i as usize;
                if self.map.differs(now, place) && !core::mem::replace(&mut seen[place], true) {
                    changes.push(Change {
                        index: i,
                        before: now.layer(place),
                        after: self.map.layer(place),
                    });
                }
            }
        }
        changes
    }

    /// Не засыплет ли порода постройку, которую поставили на прогулке.
    pub(super) fn fits(&self, world: &GameWorld) -> bool {
        let foreign = |i: u32| {
            let here = world.building_at(cell(i));
            here.is_some_and(|here| world.charge_at(here).is_none())
        };
        let buried = |change: &Change<Layer>| {
            world.cells.solid(change.after.tile.0) && foreign(change.index)
        };
        let returns = |(&i, kept): (&u32, &Option<Cold>)| kept.is_some() && foreign(i);
        !self.changes(&Map::of(world)).iter().any(buried) && !self.charges.iter().any(returns)
    }

    /// Поменять местами карту вокруг взрывов и запомненную.
    pub(super) fn swap(&mut self, world: &mut GameWorld, garden: &mut Garden) {
        let now = Map::of(world);
        let changes = self.changes(&now);
        let mut charges = Charges::new();
        for (&at, kept) in &self.charges {
            let here = world.building_at(cell(at));
            let here = here.filter(|&i| world.charge_at(i).is_some());
            charges.insert(at, here.map(|i| cold(world, i)));
            if let Some(i) = here {
                world.cool_charge(i);
                if kept.is_none() {
                    // Заряд ластик снимает всегда.
                    drop(world.erase_furniture(i));
                }
            }
        }
        relay(world, &changes, false);
        for (at, kept) in core::mem::replace(&mut self.charges, charges) {
            let gone = world.building_at(cell(at)).is_none();
            if let Some(Cold { saved, placement }) = kept.filter(|_| gone) {
                world.restore_furniture(saved, false, placement);
            }
        }
        for (i, &alive) in self.map.alive.iter().enumerate() {
            if now.alive.get(i).is_some_and(|&now| now != alive) {
                garden.set_alive(world, i, alive);
            }
        }
        world.walls = self.map.walls;
        self.map = now;
        // Следующий взрыв — уже новый шаг.
        self.at = f64::NEG_INFINITY;
    }
}
