//! Дороги червя: как доползти до котика (`GiantWorm._find_route`) и откуда до него вообще можно доползти
//! (`Game._worm_reach`). Света он боится, поэтому сначала ищет по темноте, а через свет — в последнюю очередь.

use super::Wild;
use crate::{
    catalog::balance::{WORM_HEAR_FAR, WORM_LIGHT_FEAR},
    math::Vec2,
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
    worldgen::Cell,
    worm::Breed,
};
use alloc::{
    collections::{BTreeMap, BTreeSet},
    vec,
    vec::Vec,
};

/// Соседние клетки: сначала прямо, потом наискосок.
pub(super) const WAYS: [(i32, i32); 8] = [
    (1, 0),
    (-1, 0),
    (0, 1),
    (0, -1),
    (1, 1),
    (-1, 1),
    (1, -1),
    (-1, -1),
];
/// Дорогу ищет не дальше стольких клеток вбок и по высоте, и больше стольких клеток не смотрит.
const SPAN: (i32, i32) = (40, 28);
const ROUTE_MAX: usize = 6000;
/// Появляется в стольких клетках от котика по горизонтали и не дальше стольких по высоте. С пласта повыше
/// он тоже доползёт.
const NEAR: i32 = 15;
const FAR: i32 = 24;
const TALL: i32 = 8;
const HIGHER: i32 = 4;
const REACH_MAX: usize = 4000;

/// Окно клеток вокруг середины.
#[derive(Clone, Copy)]
struct Window {
    middle: Cell,
    span: (i32, i32),
}

impl Window {
    fn width(self) -> i32 {
        self.span.0 * 2 + 1
    }

    fn len(self) -> usize {
        (self.width() * (self.span.1 * 2 + 1)) as usize
    }

    fn index(self, cell: Cell) -> Option<usize> {
        let (dx, dy) = (cell.x - self.middle.x, cell.y - self.middle.y);
        let is_near = dx.abs() <= self.span.0 && dy.abs() <= self.span.1;
        is_near.then(|| ((dy + self.span.1) * self.width() + dx + self.span.0) as usize)
    }

    fn cell(self, index: usize) -> Cell {
        let index = index as i32;
        Cell {
            x: index % self.width() - self.span.0 + self.middle.x,
            y: index / self.width() - self.span.1 + self.middle.y,
        }
    }
}

/// Земля глазами червя. Поиск спрашивает о тысячах клеток, поэтому постройки собраны заранее.
struct Soil<'a> {
    world: &'a GameWorld,
    breed: Breed,
    built: BTreeSet<Cell>,
}

impl<'a> Soil<'a> {
    fn new(world: &'a GameWorld, window: Window) -> Self {
        let cells = world.buildings.iter().map(|building| building.cell);
        Self {
            world,
            breed: Breed::of(world.land.biome),
            built: cells.filter(|&cell| window.index(cell).is_some()).collect(),
        }
    }

    fn lets(&self, cell: Cell) -> bool {
        !self.built.contains(&cell) && self.world.suits_worm(cell, &self.breed)
    }

    fn is_lit(&self, cell: Cell, memory: &mut BTreeMap<Cell, bool>) -> bool {
        let look = || self.world.scares_worm((cell.x, cell.y));
        *memory.entry(cell).or_insert_with(look)
    }

    /// Заденет ли свет шаг в соседнюю клетку: наискосок голова касается и боковых (`GiantWorm.lit_step`).
    fn is_lit_step(&self, from: Cell, to: Cell, memory: &mut BTreeMap<Cell, bool>) -> bool {
        let sides = [Cell { x: to.x, y: from.y }, Cell { x: from.x, y: to.y }];
        let is_aslant = from.x != to.x && from.y != to.y;
        self.is_lit(to, memory)
            || is_aslant && sides.into_iter().any(|side| self.is_lit(side, memory))
    }
}

fn beside(cell: Cell) -> impl Iterator<Item = Cell> {
    WAYS.into_iter().map(move |(dx, dy)| Cell {
        x: cell.x + dx,
        y: cell.y + dy,
    })
}

impl Wild {
    /// Клетки от `to` к голове: ближняя последняя. Пусто — дороги нет или он уже там.
    pub(super) fn find_route(&mut self, world: &GameWorld, from: Cell, to: Cell) -> Vec<Cell> {
        const NOWHERE: usize = usize::MAX;
        if from == to {
            return Vec::new();
        }
        let window = Window {
            middle: from,
            span: SPAN,
        };
        let soil = Soil::new(world, window);
        let mut shy = self.shy > 0.0;
        let goal = window.index(to).unwrap_or(NOWHERE);
        if goal == NOWHERE && !shy {
            return Vec::new();
        }
        let start = window.index(from).expect("середина окна");
        // Откуда пришли в клетку.
        let mut back = vec![NOWHERE; window.len()];
        back[start] = start;
        let is_found = |back: &[usize]| goal != NOWHERE && back[goal] != NOWHERE;
        let mut queue = vec![start];
        // Шаги через свет ждут, пока не кончатся тёмные.
        let mut later: Vec<(usize, usize)> = Vec::new();
        let mut head = 0;
        while head < ROUTE_MAX && !is_found(&back) {
            let Some(&here) = queue.get(head) else {
                if later.is_empty() {
                    break;
                }
                shy = false;
                for (next, from) in later.drain(..) {
                    if back[next] == NOWHERE {
                        back[next] = from;
                        queue.push(next);
                    }
                }
                continue;
            };
            head += 1;
            let cell = window.cell(here);
            for next in beside(cell) {
                let Some(i) = window.index(next).filter(|&i| back[i] == NOWHERE) else {
                    continue;
                };
                if i != goal && !soil.lets(next) {
                    continue;
                }
                if shy && soil.is_lit_step(cell, next, &mut self.lit) {
                    later.push((i, here));
                    continue;
                }
                back[i] = here;
                if i == goal {
                    break;
                }
                queue.push(i);
            }
        }
        if !is_found(&back) {
            return Vec::new();
        }
        let steps = core::iter::successors(Some(goal), |&i| Some(back[i]));
        let steps = steps.take_while(|&i| i != start);
        steps.map(|i| window.cell(i)).collect()
    }
}

impl GameWorld {
    /// Где червю появиться рядом с котиком: откуда дорога к нему вся в темноте, а таких мест нет — откуда через
    /// свет, а нет и их — где придётся: он зашуршит за стеной.
    pub(super) fn worm_places(&self, home: Cell) -> Vec<Cell> {
        let window = Window {
            middle: home,
            span: (FAR + 2, TALL + HIGHER + 2),
        };
        let soil = Soil::new(self, window);
        let reach = reach(&soil, window);
        let (mut dark, mut lit, mut any) = (Vec::new(), Vec::new(), Vec::new());
        for dx in NEAR..=FAR {
            for side in [-1, 1] {
                for dy in -TALL - HIGHER..=TALL + HIGHER {
                    let cell @ Cell { x, y } = Cell {
                        x: home.x + dx * side,
                        y: home.y + dy,
                    };
                    let is_inside =
                        (2..=WIDTH as i32 - 3).contains(&x) && (2..=HEIGHT as i32 - 3).contains(&y);
                    // Копку котика он слышит сразу.
                    let far = Vec2::new(dx.into(), dy.into()).length() * 16.0;
                    if !is_inside || far > WORM_HEAR_FAR - 20.0 {
                        continue;
                    }
                    let found = window.index(cell).and_then(|i| reach[i]);
                    let is_dim = || self.worm_light((x, y)) <= WORM_LIGHT_FEAR;
                    match found {
                        Some(true) => dark.push(cell),
                        Some(false) => lit.push(cell),
                        None if dy.abs() <= TALL && soil.lets(cell) && is_dim() => any.push(cell),
                        None => {}
                    }
                }
            }
        }
        let mut places = [dark, lit, any].into_iter();
        places.find(|places| !places.is_empty()).unwrap_or_default()
    }
}

/// Откуда червь доползёт до середины окна. `true` — весь путь в темноте, `false` — только через свет. В самом
/// свету он не появляется.
fn reach(soil: &Soil, window: Window) -> Vec<Option<bool>> {
    let start = window.index(window.middle).expect("середина окна");
    let mut found = vec![None; window.len()];
    let mut seen = vec![false; window.len()];
    seen[start] = true;
    let mut queue = vec![start];
    let (mut lit, mut later) = (BTreeMap::<Cell, bool>::new(), Vec::new());
    let (mut head, mut is_dark) = (0, true);
    while head < REACH_MAX {
        let Some(&here) = queue.get(head) else {
            if later.is_empty() {
                break;
            }
            is_dark = false;
            for next in later.drain(..) {
                if !core::mem::replace(&mut seen[next], true) {
                    queue.push(next);
                    if !lit[&window.cell(next)] {
                        found[next] = Some(false);
                    }
                }
            }
            continue;
        };
        head += 1;
        let cell = window.cell(here);
        for next in beside(cell) {
            let Some(i) = window.index(next).filter(|&i| !seen[i]) else {
                continue;
            };
            if !soil.lets(next) {
                seen[i] = true;
                continue;
            }
            if soil.is_lit_step(cell, next, &mut lit) && is_dark {
                later.push(i);
                continue;
            }
            seen[i] = true;
            queue.push(i);
            if !lit[&next] {
                found[i] = Some(is_dark);
            }
        }
    }
    found
}
