//! Поиск пути по клеткам для теней, птиц и радужного кота. AStarGrid2D из Godot 4.7.2
//! (core/math/a_star_grid_2d.cpp) с настройками World._build_astar: по диагонали только
//! мимо свободных углов, расстояния манхэттенские.
//!
//! Равноценных дорог много, и какую выберет игра, решает порядок соседей и клеток в куче.
//! Поэтому повторяется сам алгоритм, а не только длина пути.

// AStarGrid2D © участники Godot Engine, лицензия MIT в engine/THIRD_PARTY.txt.

use crate::catalog::{Catalog, Tile};
use crate::sort::{pop, raise};
use crate::state::State;
use crate::terrain::{HEIGHT, WIDTH};
use crate::worldgen::Cell;
use alloc::{boxed::Box, vec, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;

#[derive(Clone, Copy, Default)]
struct Node {
    /// Пройдено от начала и сколько выйдет до цели.
    walked: i32,
    total: i32,
    from: u32,
    /// Номер поиска, в котором клетку открыли и закрыли.
    opened: u32,
    closed: u32,
}

/// Клетки, из которых есть дорога в одно место. Действует до следующего поиска.
#[derive(Clone, Copy, Debug)]
pub struct Reach(u32);

pub struct Paths {
    /// Стена для тени — любая твёрдая клетка и шлюз, даже открытый.
    walls: [bool; 256],
    solid: Box<[bool]>,
    nodes: Box<[Node]>,
    heap: Vec<u32>,
    search: u32,
    /// Номер связной области клетки. Пусто — стены сменились, области надо искать заново.
    zones: Vec<u32>,
}

/// В снимок идут только стены: память поиска каждый поиск начинает заново.
impl State for Paths {
    fn write(&self, out: &mut Vec<u8>) {
        self.walls.write(out);
        self.solid.write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        Some(Self::among(State::read(input)?, State::read(input)?))
    }
}

impl Paths {
    pub fn new(catalog: &Catalog, tiles: &[u8]) -> Self {
        let walls = core::array::from_fn(|id| {
            let tile = Tile(id as u8);
            catalog.tile(tile).solid || matches!(tile, Tile::AIRLOCK | Tile::AIRLOCK_OPEN)
        });
        let solid = tiles.iter().map(|&id| walls[usize::from(id)]).collect();
        Self::among(walls, solid)
    }

    fn among(walls: [bool; 256], solid: Box<[bool]>) -> Self {
        Self {
            walls,
            nodes: vec![Node::default(); solid.len()].into_boxed_slice(),
            solid,
            heap: Vec::new(),
            search: 0,
            zones: Vec::new(),
        }
    }

    /// Клетка сменилась.
    pub fn set_tile(&mut self, x: i32, y: i32, tile: u8) {
        if let Some(i) = index(Cell { x, y }) {
            let wall = self.walls[usize::from(tile)];
            if self.solid[i] != wall {
                self.solid[i] = wall;
                self.zones.clear();
            }
        }
    }

    /// За краем карты стены нет, как в is_point_solid. Проверяйте границы сами.
    pub fn is_solid(&self, cell: Cell) -> bool {
        index(cell).is_some_and(|i| self.solid[i])
    }

    /// Клетки от начала до цели включительно. Пусто — дороги нет, из стены и в стену
    /// её тоже нет.
    pub fn find(&mut self, from: Cell, to: Cell) -> Vec<Cell> {
        let (Some(start), Some(goal)) = (index(from), index(to)) else {
            return Vec::new();
        };
        if self.solid[start] || self.solid[goal] {
            return Vec::new();
        }
        if start == goal {
            return vec![from];
        }
        if !self.connects(start, goal) || !self.solve(start, goal, to) {
            return Vec::new();
        }
        let mut path = vec![to];
        let mut at = goal;
        while at != start {
            at = self.nodes[at].from as usize;
            path.push(place(at));
        }
        path.reverse();
        path
    }

    /// Отметить все клетки, из которых есть дорога в эту. Один такой обход дешевле,
    /// чем искать дорогу из каждой клетки.
    pub fn flood(&mut self, to: Cell) -> Reach {
        self.search += 1;
        self.heap.clear();
        if let Some(i) = index(to).filter(|&i| !self.solid[i]) {
            self.nodes[i].closed = self.search;
            self.heap.push(i as u32);
        }
        // По диагонали идут, только когда свободны оба угла, поэтому хватает прямых шагов.
        while let Some(i) = self.heap.pop() {
            let Cell { x, y } = place(i as usize);
            for (x, y) in [(x, y - 1), (x + 1, y), (x, y + 1), (x - 1, y)] {
                if let Some(next) = index(Cell { x, y }) {
                    if !self.solid[next] && self.nodes[next].closed != self.search {
                        self.nodes[next].closed = self.search;
                        self.heap.push(next as u32);
                    }
                }
            }
        }
        Reach(self.search)
    }

    /// То же, но дорога нигде не поднимается: по ней тень уйдёт пешком.
    pub fn flood_downhill(&mut self, to: Cell) -> Reach {
        self.search += 1;
        self.heap.clear();
        if let Some(i) = index(to).filter(|&i| !self.solid[i]) {
            self.nodes[i].closed = self.search;
            self.heap.push(i as u32);
        }
        while let Some(i) = self.heap.pop() {
            for (before, _) in self.neighbours(i as usize).into_iter().flatten() {
                let lower = before / WIDTH > i as usize / WIDTH;
                if !lower && self.nodes[before].closed != self.search {
                    self.nodes[before].closed = self.search;
                    self.heap.push(before as u32);
                }
            }
        }
        Reach(self.search)
    }

    /// Лежат ли клетки в одной области. Без этого поиск, которому дороги нет, обошёл бы весь мир.
    fn connects(&mut self, a: usize, b: usize) -> bool {
        if self.zones.is_empty() {
            self.find_zones();
        }
        self.zones[a] == self.zones[b]
    }

    fn find_zones(&mut self) {
        self.zones.resize(self.solid.len(), 0);
        self.heap.clear();
        let mut zone = 0;
        for start in 0..self.solid.len() {
            if self.solid[start] || self.zones[start] != 0 {
                continue;
            }
            zone += 1;
            self.zones[start] = zone;
            self.heap.push(start as u32);
            while let Some(i) = self.heap.pop() {
                let Cell { x, y } = place(i as usize);
                for (x, y) in [(x, y - 1), (x + 1, y), (x, y + 1), (x - 1, y)] {
                    let Some(next) = index(Cell { x, y }) else {
                        continue;
                    };
                    if !self.solid[next] && self.zones[next] == 0 {
                        self.zones[next] = zone;
                        self.heap.push(next as u32);
                    }
                }
            }
        }
    }

    /// Есть ли дорога из этой клетки туда, откуда шёл обход.
    pub fn leads(&self, reach: Reach, from: Cell) -> bool {
        debug_assert_eq!(reach.0, self.search, "обход устарел");
        index(from).is_some_and(|i| self.nodes[i].closed == reach.0)
    }

    fn solve(&mut self, start: usize, goal: usize, to: Cell) -> bool {
        self.search += 1;
        let far = |i: usize| {
            let Cell { x, y } = place(i);
            (x - to.x).abs() + (y - to.y).abs()
        };
        self.nodes[start] = Node {
            total: far(start),
            closed: self.nodes[start].closed,
            ..Node::default()
        };
        self.heap.clear();
        self.heap.push(start as u32);
        while let Some(&best) = self.heap.first() {
            let best = best as usize;
            if best == goal {
                return true;
            }
            let nodes = &self.nodes;
            pop(&mut self.heap, &|a, b| worse(nodes, *a, *b));
            self.nodes[best].closed = self.search;
            let walked = self.nodes[best].walked;
            for (next, cost) in self.neighbours(best).into_iter().flatten() {
                let node = &mut self.nodes[next];
                if node.closed == self.search {
                    continue;
                }
                let known = node.opened == self.search;
                if known && walked + cost >= node.walked {
                    continue;
                }
                node.opened = self.search;
                node.from = best as u32;
                node.walked = walked + cost;
                node.total = node.walked + far(next);
                let hole = if known {
                    let same = |&i: &u32| i as usize == next;
                    self.heap.iter().position(same).unwrap()
                } else {
                    self.heap.push(next as u32);
                    self.heap.len() - 1
                };
                let nodes = &self.nodes;
                raise(&mut self.heap, hole, 0, &|a, b| worse(nodes, *a, *b));
            }
        }
        false
    }

    /// Сначала прямые соседи — сверху, справа, снизу, слева, — потом углы между ними.
    fn neighbours(&self, i: usize) -> [Option<(usize, i32)>; 8] {
        let Cell { x, y } = place(i);
        let open = |dx: i32, dy: i32| {
            index(Cell {
                x: x + dx,
                y: y + dy,
            })
            .filter(|&i| !self.solid[i])
        };
        let straight = [open(0, -1), open(1, 0), open(0, 1), open(-1, 0)];
        let [up, right, down, left] = straight.map(|next| next.is_some());
        let corner = |free: bool, dx: i32, dy: i32| {
            let next = if free { open(dx, dy) } else { None };
            next.map(|next| (next, 2))
        };
        let [a, b, c, d] = straight.map(|next| next.map(|next| (next, 1)));
        [
            a,
            b,
            c,
            d,
            corner(left && up, -1, -1),
            corner(up && right, 1, -1),
            corner(right && down, 1, 1),
            corner(down && left, -1, 1),
        ]
    }
}

/// Хуже та клетка, через которую дальше. Из равных раньше идёт та, что дальше от начала.
fn worse(nodes: &[Node], a: u32, b: u32) -> bool {
    let (a, b) = (&nodes[a as usize], &nodes[b as usize]);
    a.total > b.total || a.total == b.total && a.walked < b.walked
}

fn index(cell: Cell) -> Option<usize> {
    let inside = (0..W).contains(&cell.x) && (0..H).contains(&cell.y);
    inside.then(|| (cell.y * W + cell.x) as usize)
}

fn place(i: usize) -> Cell {
    Cell {
        x: (i % WIDTH) as i32,
        y: (i / WIDTH) as i32,
    }
}
