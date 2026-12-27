//! Чаша воронки (`Blast._bowl`): волна, дошедшая до поверхности, выбрасывает грунт из середины круга на
//! вал по краям. Вещей тут не выпадает: часть грунта ложится на вал, остальное утрамбовано.

use super::{
    atom::{is_meltable, Move},
    site::{Force, Oval, Site},
};
use crate::{
    catalog::{
        balance::{BOMB_BOWL_INNER, BOMB_BOWL_RIM_SHARE},
        Tile,
    },
    math::{fine_sin, floor, round, sqrt},
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};
use core::{cmp::Reverse, f64::consts::PI};

/// Настолько выше рельефа ищем землю: там мог лечь вал прошлого взрыва.
pub(super) const SKY: i32 = 9;
/// Столбец не трогаем, если в стольких клетках над землёй растение, постройка или могилка.
const TALL: i32 = 12;
/// Столько раз вал осыпается самое большее.
const SETTLES: usize = 12;

/// Что чаша сделает с картой.
#[derive(Default)]
pub(super) struct Bowl {
    pub cells: Vec<(Cell, Tile)>,
    /// Какой блок лёг на вал.
    pub moves: Vec<Move>,
    /// Сколько клеток опустело насовсем.
    pub void: i32,
}

/// Блок, который чаша снимет, и как глубоко под поверхностью он лежал.
struct Dug {
    cell: Cell,
    tile: Tile,
    deep: i32,
}

/// Столбец вала: сколько блоков лежит и где теперь его верх.
struct Heap {
    x: i32,
    top: i32,
    cells: Vec<Cell>,
}

struct Digger<'a> {
    site: &'a Site<'a>,
    oval: Oval,
    force: Force,
    /// Докуда от середины идёт чаша, дальше — вал.
    inner: i32,
    /// Столбцы, где есть что беречь.
    kept: Vec<bool>,
}

impl Site<'_> {
    pub fn dig_bowl(&self, oval: Oval, force: Force) -> Bowl {
        let mut bowl = Bowl::default();
        let inner = round(f64::from(oval.across) * BOMB_BOWL_INNER).max(1);
        if force.bowl <= 0 || inner >= oval.across {
            return bowl;
        }
        let mut kept = vec![false; WIDTH];
        let built = self.world.buildings.iter().map(|building| building.cell);
        for cell in self.guard.list.iter().copied().chain(built) {
            kept[cell.x as usize] = true;
        }
        let digger = Digger {
            site: self,
            oval,
            force,
            inner,
            kept,
        };
        for side in [-1, 1] {
            let mut hole = digger.hollow_out(side);
            if hole.is_empty() {
                continue;
            }
            let placed = digger.throw_up(side, hole.len());
            digger.shorten(&mut hole, placed.len());
            bowl.void += hole.len() as i32 - placed.len() as i32;
            bowl.cells
                .extend(hole.iter().map(|dug| (dug.cell, Tile::AIR)));
            // Ближняя к центру порода летит на ближний склон вала.
            for (i, &to) in placed.iter().enumerate() {
                let source = (i * hole.len() / placed.len()).min(hole.len() - 1);
                let Dug { cell, tile, .. } = hole[source];
                bowl.cells.push((to, tile));
                bowl.moves.push(Move {
                    from: cell,
                    to,
                    tile,
                });
            }
        }
        bowl
    }
}

impl Digger<'_> {
    /// Блоки, которые волна снимет с этой стороны.
    fn hollow_out(&self, side: i32) -> Vec<Dug> {
        let Self { site, oval, .. } = self;
        let mut hole = Vec::new();
        for away in i32::from(side < 0)..=self.inner {
            let x = oval.middle.x + side * away;
            let Some(top) = self.ground(x) else {
                continue;
            };
            // Чем дальше поверхность от заряда по вертикали, тем слабее волна её достаёт.
            let far = f64::from((top - oval.middle.y).abs()) / f64::from(oval.down + 1);
            let part = f64::from(away) / f64::from(self.inner + 1);
            let deep = f64::from(self.force.bowl) * (1. - part * part) * sqrt((1. - far).max(0.));
            let deep = round(deep);
            if deep <= 0 || self.keeps(x, top, deep) {
                continue;
            }
            let column = (0..deep).map(|deep| Dug {
                cell: Cell { x, y: top + deep },
                tile: site.tile(Cell { x, y: top + deep }),
                deep,
            });
            hole.extend(column.take_while(|&Dug { cell, tile, .. }| {
                is_meltable(tile)
                    && site.breaks(cell)
                    && !site.is_built(cell)
                    && site.is_dry_around(cell)
            }));
        }
        hole
    }

    /// Вал из стольких снятых блоков: горб на внешней части круга, выше всего посередине между чашей
    /// и краем волны. Возвращает его клетки.
    fn throw_up(&self, side: i32, dug: usize) -> Vec<Cell> {
        let Self { oval, inner, .. } = self;
        let quota = f64::from(round(dug as f64 * BOMB_BOWL_RIM_SHARE));
        let hump = |away: i32| {
            fine_sin(PI * f64::from(away - inner) / f64::from(oval.across - inner + 1))
        };
        let rim = inner + 1..=oval.across;
        let whole: f64 = rim.clone().map(hump).sum();
        let mut heaps = Vec::new();
        let mut carry = 0.;
        for away in rim {
            let x = oval.middle.x + side * away;
            carry += quota * hump(away) / whole;
            let height = floor(carry);
            carry -= f64::from(height);
            let Some(top) = self.ground(x).filter(|&top| !self.keeps(x, top, 1)) else {
                continue;
            };
            let above = (1..=height).map(|up| Cell { x, y: top - up });
            let cells: Vec<Cell> = above.take_while(|&cell| self.is_vacant(cell)).collect();
            heaps.push(Heap {
                x,
                top: cells.last().map_or(top, |cell| cell.y),
                cells,
            });
        }
        self.settle(&mut heaps);
        heaps.into_iter().flat_map(|heap| heap.cells).collect()
    }

    /// Блок вала, торчащий над соседним столбцом на две клетки, съезжает на него.
    fn settle(&self, heaps: &mut [Heap]) {
        for _ in 0..SETTLES {
            let mut moved = false;
            for i in 0..heaps.len() {
                let Heap { x, top, .. } = heaps[i];
                if heaps[i].cells.is_empty() {
                    continue;
                }
                for x in [x - 1, x + 1] {
                    let Some(next) = heaps.iter().position(|heap| heap.x == x) else {
                        continue;
                    };
                    let y = heaps[next].top - 1;
                    if y + 1 - top < 2 || !self.is_vacant(Cell { x, y }) {
                        continue;
                    }
                    heaps[i].cells.pop();
                    heaps[i].top += 1;
                    heaps[next].cells.push(Cell { x, y });
                    heaps[next].top = y;
                    moved = true;
                    break;
                }
            }
            if !moved {
                return;
            }
        }
    }

    /// Пустота чаши и пролома — из одного предела: чаше две трети, на сторону половина. Сверх него
    /// чаша не углубляется: самые глубокие клетки остаются, и столбцы сплошные.
    fn shorten(&self, hole: &mut Vec<Dug>, placed: usize) {
        let budget = (self.force.torn * 2 / 3 / 2) as usize;
        let extra = hole.len().saturating_sub(placed + budget);
        let mut order: Vec<usize> = (0..hole.len()).collect();
        order.sort_by_key(|&i| (Reverse(hole[i].deep), i));
        let mut stays = vec![false; hole.len()];
        for &i in order.iter().take(extra) {
            stays[i] = true;
        }
        let mut stays = stays.into_iter();
        hole.retain(|_| !stays.next().unwrap_or(false));
    }

    fn is_vacant(&self, cell: Cell) -> bool {
        self.site.tile(cell) == Tile::AIR && self.site.takes(cell)
    }

    /// Верхняя твёрдая клетка столбца, если волна до неё достаёт.
    fn ground(&self, x: i32) -> Option<i32> {
        if !(1..WIDTH as i32 - 1).contains(&x) {
            return None;
        }
        let Oval { middle, down, .. } = self.oval;
        let world = self.site.world;
        let surface = i32::from(world.land.surface[x as usize]);
        let mut rows = (surface - SKY).max(1)..=(middle.y + down).min(HEIGHT as i32 - 2);
        rows.find(|&y| world.cells.solid(world.cells.tile(x, y)))
            .filter(|y| (y - middle.y).abs() <= down)
    }

    /// Есть ли у поверхности столбца растение, постройка или могилка: иначе куст повис бы над чашей
    /// или ушёл под вал.
    fn keeps(&self, x: i32, top: i32, deep: i32) -> bool {
        let mut rows = top - TALL..=top + deep;
        self.kept[x as usize]
            && rows.any(|y| {
                let cell = Cell { x, y };
                self.site.guard.keeps(cell) || self.site.is_built(cell)
            })
    }
}
