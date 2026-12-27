//! Место взрыва: круг волны, что она обходит и что стоит вокруг. Пока план считается, мир стоит.

use super::super::{index, inside, overlap, GameWorld};
use crate::{
    body::TILE,
    catalog::{
        balance::{
            BLAST_HARD_MAX, BOMB_BOWL_DEPTH, BOMB_LAVA, BOMB_MIX_SHIFT, BOMB_NET_BOWL_DEPTH,
            BOMB_NET_LAVA, BOMB_NET_MIX_SHIFT, BOMB_NET_RADIUS, BOMB_NET_ROCKFALL,
            BOMB_NET_ROCK_CORE, BOMB_ROCKFALL, BOMB_ROCK_CORE, BOMB_WIDE_DEPTH, BOMB_WIDE_LAVA,
            BOMB_WIDE_RADIUS, BOMB_WIDE_ROCKFALL, BOMB_WIDE_ROCK_CORE,
        },
        Tile,
    },
    cells::Cells,
    hash,
    math::{floor, sqrt, Vec2},
    terrain::{HEIGHT, WIDTH},
    worldgen::{Area, Cell},
};
use alloc::{vec, vec::Vec};

pub(super) const AREA: usize = WIDTH * HEIGHT;
/// Порядок соседей решает, какой блок оторвётся раньше.
pub(super) const SIDES: [(i32, i32); 4] = [(0, -1), (0, 1), (-1, 0), (1, 0)];
/// Соль порядка клеток, «BLST».
const SALT: i64 = 0x424C_5354;
/// Настолько дальше волны план смотрит, где вода и лава.
const LOOK: i32 = 4;
/// Рост и ширина котика, а с ним теней и ниндзя.
const CAT: Vec2 = Vec2 { x: 12., y: 22. };
const FOE: Vec2 = Vec2 { x: 12., y: 16. };

pub(super) fn beside(Cell { x, y }: Cell, (right, down): (i32, i32)) -> Cell {
    Cell {
        x: x + right,
        y: y + down,
    }
}

/// Число, своё у каждой клетки: один и тот же взрыв на одном месте даёт одно и то же.
pub(super) fn mix(Cell { x, y }: Cell) -> i32 {
    (hash::vector3i(x, y, SALT) % 1_000_003) as i32
}

/// Кто ближе к точке `to`. При равенстве — кто левее, потом кто выше.
pub(super) fn nearness(Cell { x, y }: Cell, to: Cell) -> (i32, i32, i32) {
    let (right, down) = (x - to.x, y - to.y);
    (right * right + down * down, x, y)
}

/// Сила взрыва по радиусу волны.
#[derive(Clone, Copy)]
pub(super) struct Force {
    /// Докуда волна достаёт вверх и вниз. Широкая сплющена.
    pub depth: i32,
    /// Радиус пролома.
    pub core: i32,
    /// Сколько блоков она вырвет самое большее.
    pub torn: i32,
    /// Глубина чаши под зарядом. Ноль — чаши нет.
    pub bowl: i32,
    /// На сколько клеток волна сдвигает породу наружу.
    pub shift: i32,
    /// Карманов лавы на дне.
    pub lava: i32,
}

impl Force {
    pub fn of(radius: i32) -> Self {
        if radius == BOMB_WIDE_RADIUS {
            Self {
                depth: BOMB_WIDE_DEPTH,
                core: BOMB_WIDE_ROCK_CORE,
                torn: BOMB_WIDE_ROCKFALL,
                bowl: BOMB_BOWL_DEPTH,
                shift: BOMB_MIX_SHIFT,
                lava: BOMB_WIDE_LAVA,
            }
        } else if radius >= BOMB_NET_RADIUS {
            Self {
                depth: radius,
                core: BOMB_NET_ROCK_CORE,
                torn: BOMB_NET_ROCKFALL,
                bowl: BOMB_NET_BOWL_DEPTH,
                shift: BOMB_NET_MIX_SHIFT,
                lava: BOMB_NET_LAVA,
            }
        } else {
            Self {
                depth: radius,
                core: radius.min(BOMB_ROCK_CORE),
                torn: BOMB_ROCKFALL,
                bowl: 0,
                shift: 0,
                lava: BOMB_LAVA,
            }
        }
    }
}

/// Круг волны без шипов по осям.
#[derive(Clone, Copy)]
pub(super) struct Oval {
    pub middle: Cell,
    pub across: i32,
    pub down: i32,
}

impl Oval {
    pub fn new(middle: Cell, radius: i32) -> Self {
        Self {
            middle,
            across: radius,
            down: Force::of(radius).depth,
        }
    }

    /// Такой же круг, но шире на столько клеток.
    pub fn grown(self, more: i32) -> Self {
        Self {
            across: self.across + more,
            down: self.down + more,
            ..self
        }
    }

    fn squares(&self) -> (i32, i32) {
        let square = |side: i32| side * (side + 1);
        (square(self.across), square(self.down))
    }

    pub fn covers(&self, Cell { x, y }: Cell) -> bool {
        let (right, down) = (x - self.middle.x, y - self.middle.y);
        let (wide, tall) = self.squares();
        right.abs() <= self.across
            && down.abs() <= self.down
            && right * right * tall + down * down * wide <= wide * tall
    }

    /// Клетки круга: строки сверху вниз, в строке слева направо.
    pub fn cells(self) -> impl Iterator<Item = Cell> {
        let (wide, tall) = self.squares();
        (-self.down..=self.down).flat_map(move |down| {
            let row = f64::from(wide * (tall - down * down));
            let half = floor(sqrt(row / f64::from(tall))).min(self.across);
            (-half..=half).map(move |right| beside(self.middle, (right, down)))
        })
    }

    /// Рамка на столько клеток шире круга.
    pub fn area(&self, more: i32) -> Area {
        let (across, down) = (self.across + more, self.down + more);
        Area {
            x: self.middle.x - across,
            y: self.middle.y - down,
            w: across * 2 + 1,
            h: down * 2 + 1,
        }
    }
}

/// Клетки, которые взрыв не трогает, что бы в них ни стояло: опоры построек, земля под растениями и
/// могилками.
pub(in crate::world) struct Guard {
    area: Area,
    kept: Vec<bool>,
    pub list: Vec<Cell>,
}

impl Guard {
    fn new(area: Area) -> Self {
        Self {
            area,
            kept: vec![false; AREA],
            list: Vec::new(),
        }
    }

    fn keep(&mut self, cell: Cell) {
        if self.area.contains(cell.x, cell.y) {
            self.reserve(cell);
        }
    }

    /// Беречь клетку и за рамкой взрыва.
    pub fn reserve(&mut self, cell: Cell) {
        if inside(cell.x.into(), cell.y.into()).is_some() && !self.keeps(cell) {
            self.kept[index(cell)] = true;
            self.list.push(cell);
        }
    }

    pub(in crate::world) fn keeps(&self, cell: Cell) -> bool {
        inside(cell.x.into(), cell.y.into()).is_some_and(|cell| self.kept[index(cell)])
    }
}

/// Где у взрыва были вода и лава, пока он считал план.
pub(super) struct Puddles {
    area: Area,
    wet: Vec<bool>,
    /// Клетки с водой. Под ней пролом оставляет породу.
    pub water: Vec<Cell>,
}

impl Puddles {
    pub fn new(cells: &Cells, oval: &Oval) -> Self {
        let layers = cells.water().iter().zip(cells.lava());
        let area = oval.area(LOOK);
        let is_wet = |cell: &Cell| cells.water_at(cell.x, cell.y) > 0;
        let rows = (area.y..area.y + area.h).flat_map(|y| {
            let columns = area.x..area.x + area.w;
            columns.map(move |x| Cell { x, y })
        });
        Self {
            area,
            wet: layers.map(|(&water, &lava)| water | lava != 0).collect(),
            water: rows.filter(is_wet).collect(),
        }
    }

    /// Сухо ли в клетке. Внутри рамки — как было, когда считали план.
    pub fn is_dry(&self, cells: &Cells, cell @ Cell { x, y }: Cell) -> bool {
        if inside(x.into(), y.into()).is_none() {
            true
        } else if self.area.contains(x, y) {
            !self.wet[index(cell)]
        } else {
            cells.water_at(x, y) == 0 && cells.lava_at(x, y) == 0
        }
    }
}

/// Мир вокруг взрыва, каким его видит план.
pub(super) struct Site<'a> {
    pub world: &'a GameWorld,
    pub guard: &'a Guard,
    pub puddles: &'a Puddles,
    built: Vec<bool>,
}

impl<'a> Site<'a> {
    pub fn new(world: &'a GameWorld, guard: &'a Guard, puddles: &'a Puddles) -> Self {
        let mut built = vec![false; AREA];
        for building in &world.buildings {
            built[index(building.cell)] = true;
        }
        Self {
            world,
            guard,
            puddles,
            built,
        }
    }

    pub fn tile(&self, Cell { x, y }: Cell) -> Tile {
        Tile(self.world.cells.tile(x, y))
    }

    pub fn is_built(&self, cell: Cell) -> bool {
        inside(cell.x.into(), cell.y.into()).is_some_and(|cell| self.built[index(cell)])
    }

    pub fn is_dry(&self, cell: Cell) -> bool {
        self.puddles.is_dry(&self.world.cells, cell)
    }

    /// Слой вокруг воды и лавы взрыв не трогает, даже если воды там невидимая плёнка.
    pub fn is_dry_around(&self, cell: Cell) -> bool {
        let sides = (-1..=1).flat_map(|down| (-1..=1).map(move |right| (right, down)));
        sides
            .map(|way| beside(cell, way))
            .all(|cell| self.is_dry(cell))
    }

    /// Фундамент дома. В мастерской взрыв берёт и их.
    pub fn is_fenced(&self, Cell { x, y }: Cell) -> bool {
        !self.world.is_workshop() && self.world.land.is_protected(x, y)
    }

    pub fn is_soft(&self, tile: Tile) -> bool {
        tile != Tile::AIR
            && !tile.is_liquid()
            && self.world.catalog.tile(tile).hard < BLAST_HARD_MAX
    }

    /// Выбьет ли взрыв блок в этой клетке.
    pub fn breaks(&self, cell: Cell) -> bool {
        inside(cell.x.into(), cell.y.into()).is_some()
            && !self.guard.keeps(cell)
            && self.is_soft(self.tile(cell))
            && !self.is_fenced(cell)
    }

    /// Ляжет ли в клетку блок: он не засыплет ни постройку, ни воду, ни котика.
    pub fn takes(&self, cell: Cell) -> bool {
        !self.guard.keeps(cell)
            && !self.is_built(cell)
            && self.is_dry_around(cell)
            && !self.is_fenced(cell)
            && !self.is_busy(cell)
    }

    /// Стоит ли в клетке котик, тень или ниндзя.
    pub fn is_busy(&self, Cell { x, y }: Cell) -> bool {
        const GAP: Vec2 = Vec2 { x: 14., y: 14. };
        let corner = Vec2::new(f64::from(x) * TILE + 1., f64::from(y) * TILE + 1.);
        self.world.bodies().any(|body| overlap(body, (corner, GAP)))
    }
}

impl GameWorld {
    /// Котики, тени и ниндзя: левый верхний угол и размер.
    pub(super) fn bodies(&self) -> impl Iterator<Item = (Vec2, Vec2)> + '_ {
        let cats = self.cats().filter(|cat| !cat.is_dead());
        cats.map(|cat| (cat.position - CAT * 0.5, CAT))
            .chain(self.foes().map(|at| (at - FOE * 0.5, FOE)))
    }

    /// Что взрыв обходит в такой рамке.
    pub(in crate::world) fn guard(&self, area: Area) -> Guard {
        let mut guard = Guard::new(area);
        let under = |cell| beside(cell, (0, 1));
        for building in &self.buildings {
            guard.keep(under(building.cell));
        }
        for plant in self.plants.iter().filter(|plant| plant.alive) {
            // Коровка со своей клетки может уйти.
            let (x, y) = plant.stands();
            guard.keep(plant.ground);
            guard.keep(Cell { x, y });
        }
        for grave in self.graves.iter().filter(|grave| !grave.carried) {
            guard.keep(under(grave.cell));
        }
        guard
    }
}
