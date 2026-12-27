//! Оплавленный след (`Blast._melt_pockets`, `Blast.aftermath`): карманы лавы на дне пролома, а по краям
//! атомное стекло, стекло из песка, жилы кристалла и обсидиан.

use super::{
    atom::{is_meltable, Plan},
    site::{beside, mix, nearness, AREA},
};
use crate::{
    body::cell_of,
    catalog::{
        balance::{BOMB_CRYSTALS, BOMB_LAVA_CLEAR, BOMB_OBSIDIAN, BOMB_TROPHIES, BOMB_WIDE_GLASS},
        Tile,
    },
    world::{index, inside},
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Карманы и находки жмутся ко дну, которое видно из пролома, а не к самой глубокой щели.
const POCKETS: i32 = 6;
const FINDS: i32 = 7;

impl Plan<'_> {
    /// Лава встаёт только в сухой выемке, где снизу и с боков есть стенки.
    pub fn melt(&mut self) {
        let middle = self.oval.middle;
        let goal = beside(middle, (0, self.oval.down.min(POCKETS)));
        let cats = self.cat_columns();
        // Волна толкает котика прочь от заряда, поэтому лава — только по другую сторону и поодаль.
        let is_clear = |x: i32| {
            cats.iter().all(|&cat| {
                (x - cat).abs() >= BOMB_LAVA_CLEAR && (x - middle.x) * (cat - middle.x) < 0
            })
        };
        let below = self.moves.iter().map(|moved| beside(moved.from, (0, 1)));
        let mut pockets: Vec<Cell> = below
            .filter(|&cell| {
                cell.y >= middle.y
                    && is_clear(cell.x)
                    && is_meltable(self.tile(cell))
                    && is_meltable(self.site.tile(cell))
            })
            .collect();
        pockets.sort_unstable_by_key(|&cell| nearness(cell, goal));
        for cell in pockets {
            if self.tally.melted == self.force.lava {
                break;
            }
            let walled = [(0, 1), (-1, 0), (1, 0)].map(|way| beside(cell, way));
            let above = beside(cell, (0, -1));
            let is_pit = self.site.breaks(cell)
                && self.site.is_dry_around(cell)
                && !self.site.is_busy(above)
                && !self.is_solid(above)
                && walled.into_iter().all(|side| self.is_solid(side));
            if is_pit {
                self.put(cell, Tile::LAVA);
                self.tally.melted += 1;
            }
        }
    }

    /// Столбцы котиков, которые стоят в зоне волны.
    fn cat_columns(&self) -> Vec<i32> {
        let area = self.oval.area(2);
        let cats = self.site.world.cats().filter(|cat| !cat.is_dead());
        cats.map(|cat| cell_of(cat.position))
            .filter(|&(x, y)| area.contains(x, y))
            .map(|(x, _)| x)
            .collect()
    }

    /// Находки остаются на видном краю пролома, запасное место — кольцо вокруг волны.
    pub fn leave_finds(&mut self) {
        let mut exposed = vec![false; AREA];
        let mut soft = Vec::new();
        let around = self.oval.grown(1);
        for i in 0..self.moves.len() {
            let gap = self.moves[i].from;
            // Клетку занял завал: её соседи не на виду.
            if self.is_solid(gap) {
                continue;
            }
            for cell in [(0, 1), (-1, 0), (1, 0)].map(|way| beside(gap, way)) {
                let is_new = inside(cell.x.into(), cell.y.into()).is_some()
                    && !exposed[index(cell)]
                    && around.covers(cell)
                    && is_meltable(self.tile(cell))
                    && self.site.is_dry_around(cell)
                    && self.site.breaks(cell);
                if is_new {
                    exposed[index(cell)] = true;
                    soft.push(cell);
                }
            }
        }
        let is_any = !soft.is_empty();
        let ring = around.cells().filter(|&cell| {
            !self.oval.covers(cell)
                && is_meltable(self.tile(cell))
                && self.site.breaks(cell)
                && !exposed[index(cell)]
        });
        soft.extend(ring);
        let deep = if is_any {
            self.oval.down.min(FINDS)
        } else {
            self.oval.down + 1
        };
        let bottom = beside(self.oval.middle, (0, deep));
        soft.sort_unstable_by_key(|&cell| (!exposed[index(cell)], nearness(cell, bottom)));
        let (mut rock, mut rim) = (Vec::new(), Vec::new());
        for cell in soft {
            match self.site.tile(cell) {
                _ if self.tally.trophies < BOMB_TROPHIES => {
                    self.put(cell, Tile::ATOM_GLASS);
                    self.tally.trophies += 1;
                }
                Tile::SAND if self.tally.glass < BOMB_WIDE_GLASS => {
                    self.put(cell, Tile::GLASS);
                    self.tally.glass += 1;
                }
                Tile::STONE | Tile::SANDSTONE | Tile::DIRT if exposed[index(cell)] => {
                    rock.push(cell)
                }
                Tile::STONE | Tile::SANDSTONE | Tile::DIRT => rim.push(cell),
                _ => {}
            }
        }
        for part in [&mut rock, &mut rim] {
            part.sort_unstable_by_key(|&cell| (mix(cell), cell.x, cell.y));
        }
        for (i, cell) in rock.into_iter().chain(rim).enumerate() {
            if (i as i32) < BOMB_CRYSTALS {
                self.put(cell, Tile::CRYSTAL_ORE);
                self.tally.crystals += 1;
            } else if self.tally.obsidian < BOMB_OBSIDIAN {
                self.put(cell, Tile::OBSIDIAN);
                self.tally.obsidian += 1;
            } else {
                break;
            }
        }
    }
}
