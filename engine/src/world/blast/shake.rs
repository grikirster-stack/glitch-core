//! Волна перемешивает породу вокруг пролома (`Blast._shock_mix`): по каждому лучу от середины блоки
//! сдвигаются наружу, а крайние уходят к самому пролому. Сколько было каждого блока и пустоты, столько и
//! осталось. Последним осыпается то, что повисло поодиночке (`Blast._tidy`).

use super::{
    atom::{compressed, is_loose, is_meltable, is_mixable, Plan},
    site::{beside, mix, AREA},
};
use crate::{
    body::cell_of,
    catalog::{balance::BOMB_MIX_RAYS, Tile},
    math::{round, Vec2},
    terrain::{HEIGHT, WIDTH},
    world::{index, inside, place},
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};
use core::f64::consts::{PI, TAU};

/// Последняя осыпь дальше стольких шагов не идёт.
const TIDY: usize = 60_000;
/// Осыпь ищет дно и немного ниже волны.
const BELOW: i32 = 4;

/// Природное, кроме того, что перемешивается: рядом с ним пустоту пещеры мешать можно.
fn is_natural(tile: Tile) -> bool {
    is_mixable(tile)
        || matches!(
            tile,
            Tile::AIR
                | Tile::GRASS
                | Tile::MOSS
                | Tile::CRYSTAL_ORE
                | Tile::OBSIDIAN
                | Tile::ATOM_GLASS
                | Tile::BEDROCK
                | Tile::TREE
                | Tile::LEAVES
        )
}

impl Plan<'_> {
    /// `laid` — клетки, которые этот взрыв уже положил в мир: чаша, вал и застывшая лава.
    pub fn mix(&mut self, laid: impl Iterator<Item = Cell>) {
        if self.force.shift <= 0 {
            return;
        }
        let shut = self.shut(laid);
        for (i, ray) in self.rays().into_iter().enumerate() {
            let is_free = |cell: &Cell| {
                let place = inside(cell.x.into(), cell.y.into());
                place.is_some_and(|cell| !shut[index(cell)]) && self.moves_with_wave(*cell)
            };
            let ray: Vec<(Cell, Tile)> = ray
                .into_iter()
                .filter(is_free)
                .map(|cell| (cell, self.tile(cell)))
                .collect();
            if ray.len() < 3 {
                continue;
            }
            // У соседних лучей сдвиг разный, и жилы рвутся звездой.
            let ray_number = Cell {
                x: i as i32,
                y: self.oval.across,
            };
            let share = 0.45 + 0.009 * f64::from(mix(ray_number) % 101);
            let shift = round(f64::from(self.force.shift) * share);
            let shift = (shift.max(1) as usize).min(ray.len() - 1);
            for (k, &(cell, tile)) in ray.iter().enumerate() {
                let (_, moved) = ray[(k + ray.len() - shift) % ray.len()];
                if moved != tile {
                    self.put(cell, moved);
                    self.tally.mixed += 1;
                }
            }
        }
    }

    /// Мешается порода, нетронутая или уплотнённая, и пустота пещер. Пролом, завал, находки и лава стоят.
    fn moves_with_wave(&self, cell: Cell) -> bool {
        let (was, now) = (self.site.tile(cell), self.tile(cell));
        let is_rock = is_mixable(was) && (now == was || now == compressed(was));
        (is_rock || was == Tile::AIR && now == Tile::AIR) && !self.site.is_fenced(cell)
    }

    /// Лучи круга: клетки сектора от середины к краю. Круг сплющен, поэтому расстояния и углы меряем так,
    /// будто он круглый.
    fn rays(&self) -> Vec<Vec<Cell>> {
        let across = f64::from(self.oval.across);
        let aspect = f64::from(self.oval.down) / across;
        let count = round(across * BOMB_MIX_RAYS).max(16);
        let mut rays: Vec<Vec<(i64, Cell)>> = vec![Vec::new(); count as usize];
        for cell in self.oval.cells() {
            let (right, down) = (cell.x - self.oval.middle.x, cell.y - self.oval.middle.y);
            let along = Vec2::new(f64::from(right), f64::from(down) / aspect);
            let far = (along.length() / across * 1_000_000.) as i64;
            let turn = ((along.angle() + PI) / TAU * f64::from(count)) as usize;
            rays[turn % count as usize].push((far, cell));
        }
        let sorted = rays.into_iter().map(|mut ray| {
            ray.sort_unstable_by_key(|&(far, Cell { x, y })| (far, y, x));
            ray.into_iter().map(|(_, cell)| cell).collect()
        });
        sorted.collect()
    }

    /// Клетки, которые перемешивание не трогает: у воды и лавы, у блоков игрока, под охраной, у построек,
    /// растений, вещей и котика, а ещё небо и вал над задней стеной.
    fn shut(&self, laid: impl Iterator<Item = Cell>) -> Vec<bool> {
        let world = self.site.world;
        let frame = self.oval.area(0);
        let mut shut = vec![false; AREA];
        let mut close = |Cell { x, y }: Cell, around: i32| {
            for y in (y - around).max(0)..=(y + around).min(HEIGHT as i32 - 1) {
                for x in (x - around).max(0)..=(x + around).min(WIDTH as i32 - 1) {
                    shut[index(Cell { x, y })] = true;
                }
            }
        };
        let near = self.oval.area(2);
        for y in near.y..near.y + near.h {
            for x in near.x..near.x + near.w {
                let Some(cell) = inside(x.into(), y.into()) else {
                    continue;
                };
                let tile = self.site.tile(cell);
                let is_wet = world.cells.water_at(x, y) > 0 || world.cells.lava_at(x, y) > 0;
                if tile.is_liquid() || is_wet {
                    close(cell, 2);
                } else if !is_natural(tile) {
                    close(cell, 1);
                }
            }
        }
        for i in 0..AREA {
            if self.touched[i] && Tile(self.tiles[i]).is_liquid() {
                close(place(i), 2);
            }
            if self.props.get(i) == Some(&true) {
                close(place(i), 0);
            }
        }
        for &cell in &self.site.guard.list {
            close(cell, 0);
        }
        laid.for_each(|cell| close(cell, 0));
        for cell in self.neighbors() {
            if near.contains(cell.x, cell.y) {
                close(cell, 1);
            }
        }
        for column in 0..frame.w {
            let x = frame.x + column;
            let wall = world.walls[x.clamp(0, WIDTH as i32 - 1) as usize];
            for y in frame.y..=(i32::from(wall) + 1).min(frame.y + frame.h - 1) {
                close(Cell { x, y }, 0);
            }
        }
        // У края мира ничего не мешаем.
        for i in 0..AREA {
            let Cell { x, y } = place(i);
            let is_edge = x == 0 || y == 0 || x == WIDTH as i32 - 1 || y == HEIGHT as i32 - 1;
            shut[i] |= is_edge;
        }
        shut
    }

    /// Где стоят постройки, растения, лежащие вещи, котик, тени и ниндзя.
    fn neighbors(&self) -> Vec<Cell> {
        let world = self.site.world;
        let at = |position: Vec2| {
            let (x, y) = cell_of(position);
            Cell { x, y }
        };
        let mut cells: Vec<Cell> = world.buildings.iter().map(|b| b.cell).collect();
        for plant in &world.plants {
            cells.extend([plant.ground, at(plant.root)]);
        }
        let bags = world.loot.iter().map(|loot| &loot.drop);
        let lying = world.drops.list.iter().chain(bags);
        let lying = lying.filter(|drop| !drop.stack.is_empty());
        cells.extend(lying.map(|drop| at(drop.position)));
        for (corner, size) in world.bodies() {
            let (from, to) = (at(corner), at(corner + size));
            let rows = from.y..=to.y;
            cells.extend(rows.flat_map(|y| (from.x..=to.x).map(move |x| Cell { x, y })));
        }
        cells
    }

    /// Последняя осыпь: висящая клетка падает на дно своего столбца, а верх столбика шириной в клетку
    /// съезжает туда, где ниже. Двигается только порода и то, что положил сам взрыв.
    pub fn tidy(&mut self) {
        const WIDE: usize = WIDTH;
        let is_queued = |&i: &usize| i > WIDE && i < AREA - WIDE;
        let mut queue: Vec<usize> = Vec::new();
        for i in (0..AREA).filter(|&i| self.touched[i]) {
            if Tile(self.tiles[i]) != Tile::AIR && self.site.tile(place(i)) != Tile::AIR {
                continue;
            }
            let sides = [i, i.wrapping_sub(WIDE), i + WIDE, i.wrapping_sub(1), i + 1];
            queue.extend(sides.into_iter().filter(is_queued));
        }
        queue.sort_unstable();
        queue.dedup();
        let mut head = 0;
        while let Some(&i) = queue.get(head).filter(|_| head < TIDY) {
            head += 1;
            let is_hard = |i: usize| self.site.world.cells.solid(self.tiles[i]);
            if !is_hard(i) || is_hard(i - 1) || is_hard(i + 1) || is_hard(i - WIDE) {
                continue;
            }
            let cell = place(i);
            let tile = Tile(self.tiles[i]);
            if !self.slides(cell, tile) {
                continue;
            }
            let below = i + WIDE;
            let to = if !is_hard(below) {
                self.landing(cell.x, cell.y + 1)
            } else if is_hard(below - 1) || is_hard(below + 1) {
                continue;
            } else {
                let west = self.landing(cell.x - 1, cell.y);
                let east = self.landing(cell.x + 1, cell.y);
                let depth = |to: Option<Cell>| to.map_or(-1, |to| to.y);
                let is_west = depth(west) > depth(east)
                    || depth(west) == depth(east) && mix(cell) % 2 == 0;
                if is_west {
                    west
                } else {
                    east
                }
            };
            let Some(to) = to.filter(|&to| to.y > cell.y && self.site.takes(to)) else {
                continue;
            };
            self.put(to, tile);
            self.put(cell, Tile::AIR);
            self.tally.tidied += 1;
            let there = index(to);
            queue.extend([below, there, there - 1, there + 1]);
        }
    }

    /// Сдвинет ли последняя осыпь этот блок. Доски и стекло игрока стоят.
    fn slides(&self, cell: Cell, tile: Tile) -> bool {
        let is_own = is_mixable(tile) || is_meltable(tile) || self.touched[index(cell)];
        (self.site.is_soft(tile) || is_loose(tile))
            && is_own
            && !self.site.guard.keeps(cell)
            && !self.is_prop(cell)
            && !self.site.is_built(cell)
            && !self.site.is_fenced(cell)
            && self.site.is_dry_around(cell)
    }

    /// Куда ляжет блок, падающий в столбце с этой высоты.
    fn landing(&self, x: i32, from: i32) -> Option<Cell> {
        if !(1..WIDTH as i32 - 1).contains(&x) {
            return None;
        }
        let bottom = (self.oval.middle.y + self.oval.down + BELOW).min(HEIGHT as i32 - 2);
        for y in from..=bottom {
            let cell = Cell { x, y };
            if self.is_solid(cell) || !self.site.is_dry(cell) {
                return None;
            }
            if self.is_solid(beside(cell, (0, 1))) {
                return Some(cell);
            }
        }
        None
    }
}
