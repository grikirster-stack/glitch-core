//! Пролом под зарядом (`Blast._rockfall`): волна отрывает породу от середины наружу, не перескакивая через
//! стены, и складывает её завалом по краям. Чему там нет места, то спрессовано о дно, а что повисло без
//! опоры — осыпается.

use super::{
    atom::{compressed, is_loose, is_meltable, Move, Plan},
    bowl::SKY,
    site::{beside, mix, nearness, AREA, SIDES},
};
use crate::{
    catalog::{
        balance::{BOMB_PRESS, BOMB_WIDE_RADIUS},
        Tile,
    },
    terrain::{HEIGHT, WIDTH},
    world::{index, inside},
    worldgen::Cell,
};
use alloc::{collections::BTreeMap, vec, vec::Vec};
use core::cmp::Reverse;

const PRESS: usize = BOMB_PRESS as usize;

/// Клетки по порядку, а с ними — какие уже взяты.
struct Found {
    list: Vec<Cell>,
    has: Vec<bool>,
}

impl Found {
    fn new() -> Self {
        Self {
            list: Vec::new(),
            has: vec![false; AREA],
        }
    }

    fn add(&mut self, cell: Cell) {
        self.has[index(cell)] = true;
        self.list.push(cell);
    }

    fn has(&self, cell: Cell) -> bool {
        inside(cell.x.into(), cell.y.into()).is_some_and(|cell| self.has[index(cell)])
    }
}

impl Plan<'_> {
    /// Рыхлая порода под волной уплотняется. Рельеф от этого не меняется.
    pub fn compact(&mut self) {
        for cell in self.oval.cells() {
            let tile = self.site.tile(cell);
            let dense = compressed(tile);
            let stays = inside(cell.x.into(), cell.y.into()).is_none()
                || dense == tile
                || self.site.guard.keeps(cell)
                || self.site.is_fenced(cell);
            if !stays {
                self.put(cell, dense);
                self.tally.compacted += 1;
            }
        }
    }

    /// Пролом с завалом. `void` — сколько пустоты уже вынула чаша: предел у них общий.
    pub fn tear(&mut self, void: i32) {
        let middle = self.oval.middle;
        let cap = self.force.torn - void;
        let air = self.air();
        if air.list.is_empty() || cap <= 0 {
            return;
        }
        let mut core = self.force.core;
        let mut banks = self.banks(core, &air);
        // В узкой пещере уменьшаем само ядро, а не обрезаем круг двумя стенами.
        let room = (banks[0].len() + banks[1].len()) as i32;
        if self.oval.across == BOMB_WIDE_RADIUS && room < cap / 3 {
            core = (core - 4).max(4);
            banks = self.banks(core, &air);
        }
        self.raise_props(core);
        let limit = core * (core + 1);
        let mut fronts: Vec<Vec<Cell>> = vec![Vec::new(); limit as usize + 1];
        fronts[0].push(middle);
        let mut seen = vec![false; AREA];
        seen[index(middle)] = true;
        let mut filled = [0; 2];
        let mut hollow = Found::new();
        let mut pressed = Vec::new();
        'front: for rank in 0..=limit {
            let mut head = 0;
            while let Some(&cell) = fronts[rank as usize].get(head) {
                head += 1;
                hollow.add(cell);
                let tile = self.site.tile(cell);
                if tile != Tile::AIR {
                    let mut side = usize::from(cell.x >= middle.x);
                    if filled[side] >= banks[side].len() {
                        side = 1 - side;
                    }
                    self.put(cell, Tile::AIR);
                    if let Some(&to) = banks[side].get(filled[side]) {
                        filled[side] += 1;
                        self.put(to, compressed(tile));
                        let from = cell;
                        self.moves.push(Move { from, to, tile });
                    } else {
                        pressed.push(cell);
                    }
                    if self.moves.len() + pressed.len() == cap as usize {
                        break 'front;
                    }
                }
                for next in SIDES.map(|way| beside(cell, way)) {
                    let is_near = (next.x - middle.x).abs() < core + 2;
                    if !is_near || inside(next.x.into(), next.y.into()).is_none() {
                        continue;
                    }
                    if seen[index(next)] || !self.oval.covers(next) {
                        continue;
                    }
                    seen[index(next)] = true;
                    let cost = self.fracture(next, core);
                    if cost <= limit && self.yields(next) {
                        fronts[rank.max(cost) as usize].push(next);
                    }
                }
            }
        }
        self.press(&pressed, &hollow);
        self.tally.pressed = pressed.len() as i32;
        self.collapse(&hollow);
        self.tally.torn = self.moves.len() as i32;
    }

    /// Пройдёт ли волна в эту клетку: сквозь воздух или через породу, которую оторвёт.
    fn yields(&self, cell: Cell) -> bool {
        let site = &self.site;
        let tile = site.tile(cell);
        if tile == Tile::AIR {
            return site.is_dry(cell) && !site.is_built(cell);
        }
        is_meltable(tile)
            && site.is_soft(tile)
            && !self.is_prop(cell)
            && !site.guard.keeps(cell)
            && !site.is_built(cell)
            && !site.is_fenced(cell)
            && site.is_dry_around(cell)
    }

    /// При равном расстоянии рыхлая порода отрывается раньше камня. Разброс по клеткам даёт сколы на
    /// кромке.
    fn fracture(&self, cell: Cell, core: i32) -> i32 {
        let (rank, ..) = nearness(cell, self.oval.middle);
        let rank = match self.site.tile(cell) {
            Tile::AIR => return rank,
            Tile::STONE => rank + 2 * core,
            Tile::SANDSTONE => rank + core,
            _ => rank - core,
        };
        (rank + (mix(cell) % 5 - 2) * (core / 3).max(1)).max(0)
    }

    /// Воздух своей пещеры или поверхности: за глухой стеной породу не складываем. Над землёй —
    /// полоса, выше которой завал не поднимется.
    fn air(&self) -> Found {
        let mut air = Found::new();
        let middle = self.oval.middle;
        let site = &self.site;
        if site.tile(middle) != Tile::AIR || !site.is_dry(middle) {
            return air;
        }
        let oval = self.oval.grown(2);
        let surface = &site.world.land.surface;
        let is_open = |cell: Cell| {
            inside(cell.x.into(), cell.y.into()).is_some()
                && cell.y >= i32::from(surface[cell.x as usize]) - SKY
                && oval.covers(cell)
                && site.tile(cell) == Tile::AIR
                && site.is_dry(cell)
        };
        air.add(middle);
        let mut head = 0;
        while let Some(&cell) = air.list.get(head) {
            head += 1;
            for next in SIDES.map(|way| beside(cell, way)) {
                if !air.has(next) && is_open(next) {
                    air.add(next);
                }
            }
        }
        air
    }

    /// Места завала слева и справа, ближние первыми: сухие плечи за ядром. У самой кромки завал низкий и
    /// поднимается на блок за столбец.
    fn banks(&self, core: i32, air: &Found) -> [Vec<Cell>; 2] {
        let middle = self.oval.middle;
        let cells = &self.site.world.cells;
        let mut banks = [Vec::new(), Vec::new()];
        for &cell in &air.list {
            let far = (cell.x - middle.x).abs() - core - 2;
            let rests = cell.y >= HEIGHT as i32 - 1 || cells.solid(cells.tile(cell.x, cell.y + 1));
            if far < 0 || !rests || !self.site.takes(cell) {
                continue;
            }
            let chance = mix(cell);
            let tall = (6 - far / 5 + chance % 3).clamp(2, 7);
            for lift in 0..tall.min(far + 1 + chance % 2) {
                let at = beside(cell, (0, -lift));
                if !air.has(at) || lift > 0 && !self.site.takes(at) {
                    break;
                }
                let rank = far * 2 + lift * 5 + (cell.y - middle.y).abs() + chance % 3;
                banks[usize::from(cell.x >= middle.x)].push((rank, at.x, Reverse(at.y)));
            }
        }
        banks.map(|mut bank| {
            bank.sort_unstable();
            let cells = bank.into_iter();
            cells.map(|(_, x, Reverse(y))| Cell { x, y }).collect()
        })
    }

    /// Под клеткой, которую берегут, пролом оставляет столбик породы до своего дна, иначе куст или сундук
    /// повис бы над воронкой. Под водой остаётся вся порода.
    fn raise_props(&mut self, core: i32) {
        let middle = self.oval.middle;
        let bottom = middle.y + self.oval.down;
        let is_near = |cell: &Cell| (cell.x - middle.x).abs() <= core + 3;
        let holds = |cell: &&Cell| {
            let Cell { x, y } = **cell;
            let cells = &self.site.world.cells;
            is_near(cell) && (y - middle.y).abs() <= self.oval.down && cells.solid(cells.tile(x, y))
        };
        let kept = self.site.guard.list.iter().filter(holds);
        let mut props = vec![false; AREA];
        let mut prop = |x: i32, y: i32| {
            if let Some(cell) = inside(x.into(), y.into()) {
                props[index(cell)] = true;
            }
        };
        for &Cell { x, y } in kept {
            for deep in 1..=bottom - y {
                let half = i32::from(deep >= 3);
                for aside in -half..=half {
                    prop(x + aside, y + deep);
                }
            }
        }
        for &Cell { x, y } in self.site.puddles.water.iter().filter(|cell| is_near(cell)) {
            for y in y + 1..=bottom {
                prop(x, y);
            }
        }
        self.props = props;
    }

    /// Блокам без места в завале лететь некуда: из каждых трёх выходит один уплотнённый, и он ложится на
    /// дно пролома.
    fn press(&mut self, pressed: &[Cell], hollow: &Found) {
        if pressed.is_empty() {
            return;
        }
        let mut floors: BTreeMap<i32, i32> = BTreeMap::new();
        for &cell in &hollow.list {
            if self.is_solid(beside(cell, (0, 1))) {
                let lowest = floors.entry(cell.x).or_insert(cell.y);
                *lowest = cell.y.max(*lowest);
            }
        }
        let middle = self.oval.middle;
        let mut heap = Vec::new();
        while heap.len() < pressed.len().div_ceil(PRESS) {
            let floor = floors.iter().map(|(&x, &y)| Cell { x, y });
            let lowest = floor.min_by_key(|&cell| (Reverse(cell.y), nearness(cell, middle)));
            let Some(cell) = lowest else {
                break;
            };
            floors.remove(&cell.x);
            if !self.site.takes(cell) {
                continue;
            }
            heap.push(cell);
            let above = beside(cell, (0, -1));
            if hollow.has(above) {
                floors.insert(above.x, above.y);
            }
        }
        for (i, &from) in pressed.iter().enumerate() {
            let to = heap.get(i / PRESS).or(heap.last());
            self.moves.push(Move {
                from,
                to: to.copied().unwrap_or(from),
                tile: self.site.tile(from),
            });
        }
        // Место в завале само могло быть оторванным блоком, поэтому пишем его после пустот.
        for (i, &cell) in heap.iter().enumerate() {
            let from = pressed[(i * PRESS).min(pressed.len() - 1)];
            self.put(cell, compressed(self.site.tile(from)));
        }
    }

    /// Над проломом ничего не висит: что не связано с остальной землёй, осыпается на дно своего столбца.
    fn collapse(&mut self, hollow: &Found) {
        let mut spans: BTreeMap<i32, (i32, i32)> = BTreeMap::new();
        for &Cell { x, y } in &hollow.list {
            let (top, bottom) = spans.entry(x).or_insert((y, y));
            (*top, *bottom) = (y.min(*top), y.max(*bottom));
        }
        let (Some((&first, _)), Some((&last, _))) =
            (spans.first_key_value(), spans.last_key_value())
        else {
            return;
        };
        let surface = &self.site.world.land.surface;
        let tops = spans
            .iter()
            .map(|(&x, &(top, _))| top.min(surface[x as usize].into()));
        let left = (first - 1).max(0);
        let right = (last + 1).min(WIDTH as i32 - 1);
        let top = (tops.min().unwrap_or(0) - 1).max(0);
        let bottom = spans.values().map(|&(_, bottom)| bottom).max();
        let bottom = (bottom.unwrap_or(0) + 1).min(HEIGHT as i32 - 1);
        // Держится всё твёрдое, что связано с боками и дном рамки вокруг пролома.
        let mut held = vec![false; AREA];
        let sides = (top..=bottom).flat_map(|y| [left, right].map(|x| Cell { x, y }));
        let floor = (left..=right).map(|x| Cell { x, y: bottom });
        let mut queue: Vec<Cell> = sides.chain(floor).collect();
        while let Some(cell) = queue.pop() {
            let is_in = (left..=right).contains(&cell.x) && (top..=bottom).contains(&cell.y);
            if is_in && !held[index(cell)] && self.is_solid(cell) {
                held[index(cell)] = true;
                queue.extend(SIDES.map(|way| beside(cell, way)));
            }
        }
        for &x in spans.keys() {
            let mut rest = None;
            for y in (top..bottom).rev() {
                let cell = Cell { x, y };
                let tile = self.tile(cell);
                if tile == Tile::AIR && self.site.is_dry(cell) {
                    if rest.is_none() && self.is_solid(Cell { x, y: y + 1 }) {
                        rest = Some(y);
                    }
                    continue;
                }
                let falls = |&to: &i32| {
                    to > y
                        && self.is_solid(cell)
                        && (self.site.is_soft(tile) || is_loose(tile))
                        && !held[index(cell)]
                        && !self.site.guard.keeps(cell)
                        && !self.is_prop(cell)
                        && !self.site.is_built(cell)
                        && !self.site.is_fenced(cell)
                        && self.site.takes(Cell { x, y: to })
                };
                rest = rest.filter(falls);
                if let Some(to) = &mut rest {
                    self.put(cell, Tile::AIR);
                    self.put(Cell { x, y: *to }, tile);
                    *to -= 1;
                }
            }
        }
    }
}
