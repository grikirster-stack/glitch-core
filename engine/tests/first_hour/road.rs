//! Дорога котика по клеткам: где пройти, запрыгнуть, влезть по стене или по лиане, проплыть, а где прокопаться. Ищет её самую
//! короткую, как нашёл бы и ребёнок, который видит экран.
use mur_glitch_core::{catalog::Tile, world::GameWorld, worldgen::Cell};
use std::{
    cmp::Reverse,
    collections::{BinaryHeap, HashMap, HashSet, VecDeque},
};

pub type Place = (i32, i32);

/// Выкопать клетку — как пройти столько обычных.
const DIG: u32 = 6;
/// Глубже стольких клеток не прыгают: больно. Кроме узких колодцев — там котик распирает стенки лапками.
const DEEP: u32 = 8;
const PAIN: u32 = 60;
/// Столько развилок смотрят, а дальше считают, что дороги нет.
const FORKS: usize = 150_000;
/// Полклетки воды — уже плывёт.
const WET: u8 = 100;

/// Один шаг дороги: откуда, куда, что для этого выкопать и у какой стены лезть.
#[derive(Clone, Debug, Default)]
pub struct Step {
    pub from: Place,
    pub to: Place,
    pub digs: Vec<Place>,
    pub side: i32,
}

/// Куда можно шагнуть с этого места.
struct Move {
    price: u32,
    to: Place,
    /// Эти клетки должны быть пусты: ростом котик в две.
    through: Vec<Place>,
    side: i32,
    /// Там он висит и вниз не падает.
    hangs: bool,
}

/// Место на дороге и висит ли там котик.
type Node = (Place, bool);

pub fn is_solid(world: &GameWorld, (x, y): Place) -> bool {
    world.space().def(x, y).solid
}

fn is_wet(world: &GameWorld, (x, y): Place) -> bool {
    world.cells.water_at(x, y) > WET
}

/// Клетки, где за лиану можно схватиться.
fn lianas(world: &GameWorld) -> impl Iterator<Item = Place> + '_ {
    world.land.lianas.iter().flat_map(|liana| {
        let Cell { x, y } = liana.top;
        (y - 1..y + liana.len).map(move |y| (x, y))
    })
}

/// Можно ли здесь висеть: на лиане или в воде.
pub fn holds(world: &GameWorld, cell: Place) -> bool {
    is_wet(world, cell) || lianas(world).any(|liana| liana == cell)
}

/// Место буквами: # — земля, P — её не выкопать, B — постройка, ~ — вода, ! — лава, | — лиана, K — котик, X — цель.
pub fn sketch(world: &GameWorld, from: Place, to: Place) -> String {
    let (left, top) = (from.0.min(to.0) - 6, from.1.min(to.1) - 6);
    let right = (from.0.max(to.0) + 6).min(left + 110);
    let bottom = (from.1.max(to.1) + 6).min(top + 60);
    let lianas: HashSet<Place> = lianas(world).collect();
    let sign = |cell: Place| {
        let (x, y) = cell;
        match cell {
            _ if cell == from => 'K',
            _ if cell == to => 'X',
            _ if world.building_at(Cell { x, y }).is_some() => 'B',
            _ if lianas.contains(&cell) => '|',
            _ if world.cells.tile(x, y) == Tile::LAVA.0 => '!',
            _ if is_solid(world, cell) && world.land.is_protected(x, y) => 'P',
            _ if is_solid(world, cell) => '#',
            _ if is_wet(world, cell) => '~',
            _ => '.',
        }
    };
    let row = |y| (left..=right).map(|x| sign((x, y))).collect::<String>();
    let rows = (top..=bottom).map(|y| format!("{y:4} {}", row(y)));
    format!(
        "     от x = {left}\n{}",
        rows.collect::<Vec<_>>().join("\n")
    )
}

pub struct Road<'a> {
    world: &'a GameWorld,
    lianas: HashSet<Place>,
}

impl<'a> Road<'a> {
    pub fn new(world: &'a GameWorld) -> Self {
        let lianas = lianas(world).collect();
        Self { world, lianas }
    }

    fn is_solid(&self, cell: Place) -> bool {
        is_solid(self.world, cell)
    }

    fn holds(&self, cell: Place) -> bool {
        self.lianas.contains(&cell) || is_wet(self.world, cell)
    }

    /// Во сколько обойдётся войти в эту клетку. `None` — нельзя: лава, фундамент, постройка или земля под ней.
    fn toll(&self, cell: Place) -> Option<u32> {
        let (x, y) = cell;
        let is_inside = (1..1023).contains(&x) && (2..254).contains(&y);
        if !is_inside || self.world.cells.tile(x, y) == Tile::LAVA.0 {
            return None;
        } else if !self.is_solid(cell) {
            return Some(0);
        }
        let mut posts = [y - 1, y].into_iter();
        let is_built = posts.any(|y| self.world.building_at(Cell { x, y }).is_some());
        let is_shut = is_built || self.world.land.is_protected(x, y);
        (!is_shut).then_some(2 * DIG)
    }

    /// Куда котик отсюда упадёт.
    pub fn floor(&self, (x, y): Place) -> Option<Place> {
        let stands = |&cell: &Place| self.is_solid((x, cell.1 + 1)) || self.holds(cell);
        (y..y + 60).map(|y| (x, y)).find(stands)
    }

    fn moves(&self, ((x, y), hangs): Node) -> Vec<Move> {
        let mut moves = Vec::new();
        let mut add = |price, to, through, side, hangs| {
            moves.push(Move {
                price,
                to,
                through,
                side,
                hangs,
            });
        };
        for side in [-1, 1] {
            let beside = x + side;
            add(2, (beside, y), vec![(beside, y), (beside, y - 1)], 0, false);
            if self.is_solid((beside, y)) || self.is_solid((beside, y - 1)) {
                add(3, (x, y - 1), vec![(x, y - 1), (x, y - 2)], side, true);
            }
            if hangs {
                continue;
            }
            // Запрыгнуть на выступ.
            for high in 1..=2 {
                let mut through: Vec<_> = (1..=high + 1).map(|up| (x, y - up)).collect();
                through.extend([(beside, y - high), (beside, y - high - 1)]);
                add(3 + high as u32, (beside, y - high), through, 0, false);
            }
            // Перепрыгнуть яму. За лиану он на лету схватился бы.
            for far in 2..=4 {
                let steps = (1..=far).flat_map(|step| (-2..=0).map(move |up| (step, up)));
                let mut air = steps.map(|(step, up)| (x + side * step, y + up));
                if air.all(|cell| !self.is_solid(cell) && !self.lianas.contains(&cell)) {
                    add(3 + far as u32, (x + side * far, y), Vec::new(), 0, false);
                }
            }
        }
        add(2, (x, y + 1), vec![(x, y + 1)], 0, false);
        if self.holds((x, y)) {
            let hangs = self.holds((x, y - 1));
            add(2, (x, y - 1), vec![(x, y - 1), (x, y - 2)], 0, hangs);
        }
        moves
    }

    /// Шаги от этой клетки до любой, от которой до цели не дальше одной. Пусто — котик уже на месте. `None` — дороги нет.
    pub fn find(&self, from: Place, to: Place) -> Option<VecDeque<Step>> {
        let rest = |(x, y): Place| 2 * ((x - to.0).abs() + (y - to.1).abs()) as u32;
        let start: Node = (self.floor(from).unwrap_or(from), false);
        let mut best: HashMap<Node, (u32, Node, Step)> = HashMap::new();
        let mut forks = BinaryHeap::new();
        best.insert(start, (0, start, Step::default()));
        forks.push(Reverse((rest(start.0), 0, start)));
        for _ in 0..FORKS {
            let Reverse((_, cost, node)) = forks.pop()?;
            if best[&node].0 < cost {
                continue;
            }
            let here = node.0;
            if (here.0 - to.0).abs() <= 1 && (here.1 - to.1).abs() <= 1 {
                let mut steps = VecDeque::new();
                let mut node = node;
                while node != start {
                    let (_, before, step) = &best[&node];
                    steps.push_front(step.clone());
                    node = *before;
                }
                return Some(steps);
            }
            for next in self.moves(node) {
                let tolls = next.through.iter().map(|&cell| self.toll(cell));
                let Some(tolls) = tolls.sum::<Option<u32>>() else {
                    continue;
                };
                let end = if next.hangs {
                    Some(next.to)
                } else {
                    self.floor(next.to)
                };
                let Some(end) = end else {
                    continue;
                };
                let fall = (end.1 - next.to.1) as u32;
                let is_shaft = [-1, 1].map(|side| self.is_solid((end.0 + side, end.1)));
                let pain = if fall > DEEP && is_shaft != [true; 2] {
                    PAIN
                } else {
                    0
                };
                let cost = cost + next.price + tolls + fall / 2 + pain;
                let to = (end, next.hangs);
                if best.get(&to).is_some_and(|known| known.0 <= cost) {
                    continue;
                }
                let digs = next.through.into_iter();
                let step = Step {
                    from: here,
                    to: end,
                    digs: digs.filter(|&cell| self.is_solid(cell)).collect(),
                    side: next.side,
                };
                best.insert(to, (cost, node, step));
                forks.push(Reverse((cost + rest(end), cost, to)));
            }
        }
        None
    }
}
