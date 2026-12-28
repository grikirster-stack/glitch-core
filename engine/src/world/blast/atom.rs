//! Атомный взрыв (`Blast.AtomJob`): чаша с валом, пролом с завалом, оплавленный след и перемешанная порода
//! вокруг. План считается по копии карты и ложится в мир за один шаг.

use super::site::{beside, nearness, Force, Oval, Puddles, Site, SIDES};
use crate::{
    catalog::{balance::BOMB_OBSIDIAN, Tile},
    terrain::{HEIGHT, WIDTH},
    world::{index, inside, place, GameWorld},
    worldgen::Cell,
};
use alloc::{boxed::Box, vec, vec::Vec};

/// Блок перелетел из клетки в клетку.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Move {
    pub from: Cell,
    pub to: Cell,
    pub tile: Tile,
}

/// Что вышло из взрыва: числа, по которым его сверяют с игрой.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tally {
    pub plants: i32,
    pub cooled: i32,
    pub bowl: i32,
    pub rim: i32,
    pub void: i32,
    pub cows: i32,
    pub compacted: i32,
    pub torn: i32,
    pub pressed: i32,
    pub melted: i32,
    pub trophies: i32,
    pub glass: i32,
    pub crystals: i32,
    pub obsidian: i32,
    pub mixed: i32,
    pub tidied: i32,
    pub pond: i32,
    pub lost: i32,
    pub sky: i32,
}

impl Tally {
    /// Числа по порядку полей.
    pub fn numbers(&self) -> [i32; 19] {
        [
            self.plants,
            self.cooled,
            self.bowl,
            self.rim,
            self.void,
            self.cows,
            self.compacted,
            self.torn,
            self.pressed,
            self.melted,
            self.trophies,
            self.glass,
            self.crystals,
            self.obsidian,
            self.mixed,
            self.tidied,
            self.pond,
            self.lost,
            self.sky,
        ]
    }
}

/// Порода, которую взрыв рвёт и плавит. Руды и стройматериалы находками не станут.
pub(super) fn is_meltable(tile: Tile) -> bool {
    matches!(
        tile,
        Tile::STONE | Tile::SANDSTONE | Tile::DIRT | Tile::GRASS | Tile::MOSS | Tile::SAND
    )
}

/// Что волна перемешивает. Зелёный верх стоит: в глубине он выглядел бы ошибкой.
pub(super) fn is_mixable(tile: Tile) -> bool {
    matches!(
        tile,
        Tile::STONE
            | Tile::SANDSTONE
            | Tile::DIRT
            | Tile::SAND
            | Tile::COAL_ORE
            | Tile::COPPER_ORE
            | Tile::IRON_ORE
            | Tile::SULFUR_ORE
            | Tile::SCRAP_ORE
            | Tile::FOSSIL
    )
}

/// Крепкое, что всё же осыпается, если повисло: это порода, а не постройка.
pub(super) fn is_loose(tile: Tile) -> bool {
    matches!(tile, Tile::CRYSTAL_ORE | Tile::OBSIDIAN)
}

pub(super) fn compressed(tile: Tile) -> Tile {
    match tile {
        Tile::DIRT | Tile::GRASS | Tile::MOSS => Tile::STONE,
        Tile::SAND => Tile::SANDSTONE,
        _ => tile,
    }
}

/// Карта, какой её оставит взрыв.
pub(super) struct Plan<'a> {
    pub site: Site<'a>,
    pub oval: Oval,
    pub force: Force,
    pub tiles: Vec<u8>,
    /// Клетки, которые план уже менял.
    pub touched: Vec<bool>,
    /// Столбики породы под клетками, которые берегут.
    pub props: Vec<bool>,
    pub moves: Vec<Move>,
    pub tally: Tally,
}

impl<'a> Plan<'a> {
    fn new(site: Site<'a>, oval: Oval, force: Force, tally: Tally) -> Self {
        let tiles = site.world.cells.tiles().to_vec();
        Self {
            touched: vec![false; tiles.len()],
            tiles,
            site,
            oval,
            force,
            props: Vec::new(),
            moves: Vec::new(),
            tally,
        }
    }

    pub fn tile(&self, cell: Cell) -> Tile {
        match inside(cell.x.into(), cell.y.into()) {
            Some(cell) => Tile(self.tiles[index(cell)]),
            None => self.site.tile(cell),
        }
    }

    pub fn is_solid(&self, cell: Cell) -> bool {
        self.site.world.cells.solid(self.tile(cell).0)
    }

    pub fn is_prop(&self, cell: Cell) -> bool {
        self.props.get(index(cell)) == Some(&true)
    }

    pub fn put(&mut self, cell: Cell, tile: Tile) {
        let i = index(cell);
        (self.tiles[i], self.touched[i]) = (tile.0, true);
    }

    /// Менял ли план эту клетку.
    pub fn is_touched(&self, cell: Cell) -> bool {
        self.touched[index(cell)]
    }

    fn changes(&self) -> Vec<(Cell, Tile)> {
        let touched = self.touched.iter().enumerate();
        let touched = touched.filter(|&(_, touched)| *touched);
        touched
            .map(|(i, _)| (place(i), Tile(self.tiles[i])))
            .collect()
    }
}

impl GameWorld {
    /// Атомный взрыв с такой волной. Соседние заряды и котика ещё не тронул.
    pub(super) fn crater(&mut self, middle: Cell, radius: i32) -> Tally {
        let (oval, force) = (Oval::new(middle, radius), Force::of(radius));
        let mut tally = Tally {
            plants: self.flatten(&oval),
            ..Tally::default()
        };
        // Земля под поваленными растениями больше не под охраной.
        let mut guard = self.guard(oval.area(2));
        let pond = self.lift_pond(&oval, force);
        // Сначала то, что меняет сам рельеф: застывшая лава и чаша с валом.
        let mut puddles = Puddles::new(&self.cells, &oval);
        let cooled = self.cool_lava(&oval, force, &mut tally);
        if !cooled.is_empty() {
            self.lay(&cooled);
            puddles = Puddles::new(&self.cells, &oval);
        }
        let bowl = Site::new(self, &guard, &puddles).dig_bowl(oval, force);
        if !bowl.cells.is_empty() {
            self.lay(&bowl.cells);
            puddles = Puddles::new(&self.cells, &oval);
        }
        tally.rim = bowl.moves.len() as i32;
        tally.bowl = bowl.cells.len() as i32 - tally.rim;
        tally.void = bowl.void;
        let hops = self.plan_hops(&oval, &mut guard);
        tally.cows = hops.len() as i32;

        let site = Site::new(self, &guard, &puddles);
        let mut plan = Plan::new(site, oval, force, tally);
        plan.compact();
        plan.tear(bowl.void);
        // Под водой карманы лавы застыли бы сразу.
        if pond.is_empty() {
            plan.melt();
        }
        plan.leave_finds();
        let laid = bowl.cells.iter().chain(&cooled).map(|&(cell, _)| cell);
        plan.mix(laid.chain(pond.iter().map(|&(cell, _)| cell)));
        plan.tidy();
        let scenery = plan.scenery(&bowl.moves, pond.iter().map(|&(cell, _)| cell));
        let (changes, mut tally) = (plan.changes(), plan.tally);

        self.lay(&changes);
        self.scenery = Some(Box::new(scenery));
        tally.pond = pond.len() as i32;
        tally.lost = self.return_pond(&pond, &oval, force);
        tally.sky = self.cut_sky(&oval, force, &puddles);
        for (cow, cell) in hops {
            self.plants[cow].hop(cell);
        }
        tally
    }

    /// Клетки взрыва ложатся в мир: вода о них не узнаёт, он её обошёл.
    pub(super) fn lay(&mut self, cells: &[(Cell, Tile)]) {
        let cells = cells.iter().map(|&(cell, tile)| (index(cell), tile.0));
        self.cells.lay(cells);
        self.notice();
    }

    /// Волна валит растения в своём круге. Возвращает, сколько упало.
    fn flatten(&mut self, oval: &Oval) -> i32 {
        let mut count = 0;
        for i in 0..self.plants.len() {
            let is_foreign = self.orchard_of(&self.plants[i]).is_some();
            let plant = &mut self.plants[i];
            let stays = !plant.alive || plant.anchor || plant.kind.is_fixed() || is_foreign;
            if !stays && oval.covers(plant.ground) {
                (plant.alive, plant.fruit) = (false, 0);
                count += 1;
            }
        }
        count
    }

    /// Лава в ядре волны застывает: ближняя к заряду — обсидианом, остальная — камнем.
    fn cool_lava(&self, oval: &Oval, force: Force, tally: &mut Tally) -> Vec<(Cell, Tile)> {
        let middle = oval.middle;
        let reach = force.core + 2;
        let tall = reach.min(oval.down);
        let is_lava = |&Cell { x, y }: &Cell| Tile(self.cells.tile(x, y)) == Tile::LAVA;
        let rows = middle.y - tall..=middle.y + tall;
        let mut molten: Vec<Cell> = rows
            .flat_map(|y| (middle.x - reach..=middle.x + reach).map(move |x| Cell { x, y }))
            .filter(|cell| is_lava(cell) && self.building_at(*cell).is_none())
            .collect();
        molten.sort_unstable_by_key(|&cell| nearness(cell, middle));
        // Лава вплотную к заряду: кольцо обсидиана заперло бы пролом, поэтому он ляжет по дальнему краю.
        if SIDES.iter().any(|&way| is_lava(&beside(middle, way))) {
            molten.reverse();
        }
        let cooled = molten.into_iter().map(|cell| {
            let tile = if cell == middle {
                Tile::AIR
            } else if tally.obsidian < BOMB_OBSIDIAN {
                tally.obsidian += 1;
                Tile::OBSIDIAN
            } else {
                Tile::STONE
            };
            (cell, tile)
        });
        let cooled: Vec<_> = cooled.collect();
        tally.cooled = cooled.len() as i32;
        cooled
    }

    /// Стена за открывшейся воронкой опускается, и над ней видно небо (`Blast.open_sky`). Возвращает,
    /// в скольких столбцах.
    fn cut_sky(&mut self, oval: &Oval, force: Force, puddles: &Puddles) -> i32 {
        /// Полоса открытых столбцов уже этого — шахта, а не воронка.
        const RUN: usize = 4;
        const DEEPER: i32 = 4;
        let middle = oval.middle;
        let half = force.core + 2;
        let lowest = HEIGHT as i32 - 2;
        let cells = &self.cells;
        let is_air = |x: i32, y: i32| Tile(cells.tile(x, y)) == Tile::AIR;
        let is_hard = |x: i32, y: i32| cells.solid(cells.tile(x, y));
        let mut open = vec![None; WIDTH];
        let columns =
            (middle.x - oval.across).max(0)..=(middle.x + oval.across).min(WIDTH as i32 - 1);
        for x in columns {
            let top = i32::from(self.walls[x as usize]);
            let is_core = (x - middle.x).abs() <= half;
            if !is_core && !is_air(x, top) {
                continue;
            }
            let bottom = if is_core {
                middle.y + half + DEEPER
            } else {
                top + force.bowl + 2
            };
            let first = if is_air(x, top) { top } else { top + 1 };
            for y in first..=bottom.min(lowest) {
                if is_air(x, y) && puddles.is_dry(cells, Cell { x, y }) {
                    if y > top {
                        open[x as usize] = Some(y);
                    }
                    continue;
                }
                // Одинокий блок над пустотой небо не закрывает.
                let is_alone =
                    is_hard(x, y) && is_air(x, y + 1) && !is_hard(x - 1, y) && !is_hard(x + 1, y);
                if !is_alone {
                    break;
                }
            }
        }
        let is_open =
            |x: i32| usize::try_from(x).is_ok_and(|x| open.get(x).is_some_and(Option::is_some));
        // Разрыв в один столбец полосу не рвёт.
        let run = |from: usize, way: i32| {
            let mut x = from as i32;
            let steps = core::iter::from_fn(|| {
                let step = [way, 2 * way].into_iter().find(|step| is_open(x + step))?;
                x += step;
                Some(())
            });
            steps.count()
        };
        let mut count = 0;
        for (x, row) in open.iter().enumerate() {
            let Some(row) = *row else { continue };
            let wall = &mut self.walls[x];
            if 1 + run(x, -1) + run(x, 1) >= RUN && row > i32::from(*wall) {
                *wall = row as u8;
                count += 1;
            }
        }
        count
    }
}
