//! Кратер и склоны (scripts/world/volcano.gd). Форма горы известна с рождения мира,
//! а всё, что мешает лаве и камням, проверяем по нынешним клеткам.
use crate::{
    body::cell_of,
    catalog::balance::VOLCANO_CRUST,
    hash,
    terrain::{
        tile::{AIR, DIRT, GRASS, LAVA, OBSIDIAN, SAND, STONE},
        HEIGHT,
    },
    world::GameWorld,
    worldgen::{
        volcano::{HALF, POOL, POOL_TOP, RIM},
        Cell, Volcano,
    },
};

impl GameWorld {
    /// В старом файле горы могло не быть, а в новом её могли срыть.
    /// Под кромкой кратера должна уцелеть хотя бы четверть породы.
    pub fn volcano_standing(&self) -> bool {
        let Some(v) = self.land.volcano else {
            return false;
        };
        let (mut have, mut all) = (0, 0);
        for dx in POOL[0] + 1..=12 {
            for x in [v.x - dx, v.x + dx] {
                for y in v.top(x)..v.peak + 9 {
                    all += 1;
                    if self.cells.solid(self.cells.tile(x, y)) {
                        have += 1;
                    }
                }
            }
        }
        have * 4 >= all
    }

    /// Вода остудила в камень хотя бы 60% озера. По часам такая гора не проснётся.
    pub fn volcano_plugged(&self) -> bool {
        let Some(v) = self.land.volcano else {
            return false;
        };
        let stone = v
            .pool()
            .filter(|c| self.cells.solid(self.cells.tile(c.x, c.y)));
        stone.count() * 10 >= v.pool().count() * 6
    }

    /// Проломы после взрыва затягиваются обычным камнем. Если выбито больше
    /// половины стенок и дна, кратер уже не починить.
    pub(super) fn mend(&mut self, v: Volcano) {
        let mut holes = v.shell();
        let size = holes.len();
        holes.retain(|c| matches!(self.cells.tile(c.x, c.y), AIR | LAVA));
        if holes.len() * 2 <= size {
            for Cell { x, y } in holes {
                self.set_tile(x, y, STONE);
            }
        }
    }

    /// Лава поднимается только в целом кратере. При пробуждении от взрыва
    /// она заодно расплавит каменную пробку.
    pub(super) fn fill(&mut self, v: Volcano) {
        let inside = |x: i32, y: i32| {
            let row = (y - v.peak - POOL_TOP) as usize;
            POOL.get(row).is_some_and(|&half| (x - v.x).abs() <= half)
        };
        for Cell { x, y } in v.pool() {
            for (u, w) in [(x - 1, y), (x + 1, y), (x, y + 1)] {
                if !inside(u, w) && !self.cells.solid(self.cells.tile(u, w)) {
                    return;
                }
            }
        }
        for Cell { x, y } in v.pool() {
            let tile = self.cells.tile(x, y);
            if tile == AIR || self.eruption.by_blast && tile == STONE {
                self.set_tile(x, y, LAVA);
            }
        }
    }

    /// На каком ряду остановится камень. Крыша и лава его тоже держат.
    pub(super) fn volcano_ground_y(&self, v: Volcano, x: i32) -> i32 {
        for y in (v.peak - 12).max(0)..HEIGHT as i32 {
            let tile = self.cells.tile(x, y);
            if tile == LAVA || self.cells.solid(tile) {
                return y;
            }
        }
        HEIGHT as i32 - 1
    }

    /// До подъёма лавы запоминаем жерло и путь потоков вправо и влево.
    /// Стена, крыша или обрыв прерывают поток.
    pub(super) fn plan_flows(&mut self, v: Volcano) {
        self.eruption.mouth_y = self.volcano_ground_y(v, v.x);
        for (i, side) in [1, -1].into_iter().enumerate() {
            self.eruption.flows[i].clear();
            let far = 8 + (hash::vector2i(self.eruption.key as i32, side) % 9) as i32;
            let mut last = self.volcano_ground_y(v, v.x + side * RIM);
            for k in 0..far {
                let x = v.x + side * (RIM + k);
                let Some(&surface) = self.land.surface.get(x as usize) else {
                    break;
                };
                let y = self.volcano_ground_y(v, x);
                if (y - last).abs() > 6 || y < i32::from(surface) - 1 {
                    break;
                }
                self.eruption.flows[i].push(y);
                last = y;
            }
        }
    }

    /// Потоки не заливают карту навсегда. После них на каждом склоне
    /// остаётся немного обсидиана на месте обычной земли.
    pub(super) fn cool(&mut self, v: Volcano) {
        if self.is_workshop() {
            return;
        }
        for (i, side) in [1, -1].into_iter().enumerate() {
            let mut left = VOLCANO_CRUST;
            for k in 0..self.eruption.flows[i].len() {
                let x = v.x + side * (RIM + k as i32);
                let y = self.eruption.flows[i][k];
                if !matches!(self.cells.tile(x, y), GRASS | DIRT | STONE | SAND)
                    || y < i32::from(self.land.surface[x as usize])
                    || self.land.is_protected(x, y)
                    || self.guards_crust(v, Cell { x, y })
                {
                    continue;
                }
                self.set_tile(x, y, OBSIDIAN);
                left -= 1;
                if left == 0 {
                    break;
                }
            }
        }
    }

    /// Опоры в квадрате Blast.guard_cells. У коровки бережём и прежнее место,
    /// и землю, на которой она стоит сейчас.
    fn guards_crust(&self, v: Volcano, cell @ Cell { x, y }: Cell) -> bool {
        if (x - v.x).abs() > HALF || (y - (v.peak + 8)).abs() > HALF {
            return false;
        }
        let above = Cell { x, y: y - 1 };
        self.building_at(above).is_some()
            || self.graves.iter().any(|g| !g.carried && g.cell == above)
            || self
                .plants
                .iter()
                .any(|p| p.alive && (p.ground == cell || cell_of(p.root) == (x, y)))
    }
}
