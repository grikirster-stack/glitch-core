//! Кто с кем связан в хозяйстве (scripts/ui/farm_links.gd, ADR-007): откуда постройка берёт, куда кладёт и в каком
//! квадрате ищет сундуки. Рисует это клиент.

use super::{Building, Cell, GameWorld, Work};
use crate::catalog::{
    balance::{BASKET_REACH, CART_REACH, LUMBER_REACH, PET_LINK_CELLS, WORK_CHEST_CELLS},
    Machine as Kind,
};
use alloc::vec::Vec;

/// Сундук в лапе, а рядом никого: место, которому он нужен, ищем не дальше стольких клеток.
const FAR: i32 = 24;

/// Рамка вокруг клетки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Reach {
    /// Здесь постройка ищет сундуки, а нора — ящик и кормушку.
    Chests,
    /// Здесь — деревья.
    Trees,
    /// Вот кому нужен сундук из лапы.
    Needs,
}

/// Стрелка показывает, куда едут вещи.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Flow {
    /// Постройка их берёт.
    Takes,
    /// Постройка их кладёт.
    Puts,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Links {
    /// Вокруг какой клетки и на сколько клеток в каждую сторону.
    pub frames: Vec<(Cell, i32, Reach)>,
    /// Из клетки в клетку.
    pub lines: Vec<(Cell, Cell, Flow)>,
}

/// Из каких построек она берёт и в какие кладёт.
type Ties = (Vec<usize>, Vec<usize>);

/// Рамки постройки. Квадрат деревьев, который совпал с квадратом сундуков, второй раз не нужен.
fn frames(kind: Kind, cell: Cell) -> Vec<(Cell, i32, Reach)> {
    let chests = match kind {
        Kind::Cart => 0,
        Kind::WormBurrow => PET_LINK_CELLS,
        _ => WORK_CHEST_CELLS,
    };
    let trees = match kind {
        Kind::Basket => BASKET_REACH,
        Kind::Lumber => LUMBER_REACH,
        _ => 0,
    };
    let mut frames = Vec::new();
    if chests > 0 {
        frames.push((cell, chests, Reach::Chests));
    }
    if trees > 0 && trees != chests {
        frames.push((cell, trees, Reach::Trees));
    }
    frames
}

/// Берёт ли такая постройка из сундуков рядом.
fn takes(kind: Kind) -> bool {
    matches!(kind, Kind::Stall | Kind::Mail | Kind::Bench)
}

/// Кладёт ли она в них.
fn puts(kind: Kind) -> bool {
    matches!(kind, Kind::Basket | Kind::Lumber | Kind::Bench | Kind::Oven)
}

/// Видны ли связи такой постройки ещё в лапе.
pub fn plans(kind: Kind) -> bool {
    matches!(kind, Kind::Chest | Kind::OrderBox) || takes(kind) || puts(kind)
}

impl GameWorld {
    /// Есть ли что показать у постройки: сундук это или хозяйство.
    pub fn has_links(&self, i: usize) -> bool {
        let Building { kind, chest, .. } = &self.buildings[i];
        chest.is_some()
            || takes(*kind)
            || puts(*kind)
            || matches!(kind, Kind::Cart | Kind::WormBurrow)
    }

    /// Рамки и стрелки постройки. У сундука это стрелки всех, кто с ним работает.
    pub fn links(&self, i: usize) -> Links {
        let Building { kind, cell, .. } = self.buildings[i];
        if self.buildings[i].chest.is_some() {
            return self.chest_links(i);
        }
        let Some((from, into)) = self.ties(i) else {
            return Links::default();
        };
        let at = |n: usize| self.buildings[n].cell;
        let from = from.into_iter().map(|n| (at(n), cell, Flow::Takes));
        let into = into.into_iter().map(|n| (cell, at(n), Flow::Puts));
        Links {
            frames: frames(kind, cell),
            lines: from.chain(into).collect(),
        }
    }

    fn chest_links(&self, chest: usize) -> Links {
        let cell = self.buildings[chest].cell;
        let mut lines = Vec::new();
        for n in self.built_around(cell, CART_REACH) {
            let building = &self.buildings[n];
            let ties = self.ties(n).filter(|_| building.chest.is_none());
            let Some((from, into)) = ties else {
                continue;
            };
            if from.contains(&chest) {
                lines.push((cell, building.cell, Flow::Takes));
            }
            if into.contains(&chest) {
                lines.push((building.cell, cell, Flow::Puts));
            }
        }
        let frames = if lines.is_empty() {
            Vec::new()
        } else {
            frames(Kind::Chest, cell)
        };
        Links { frames, lines }
    }

    fn ties(&self, i: usize) -> Option<Ties> {
        let Building {
            kind, cell, work, ..
        } = &self.buildings[i];
        let one = |found: Option<usize>| Vec::from_iter(found);
        Some(match kind {
            Kind::Cart => (one(self.cart_source(i)), one(self.cart_target(i))),
            Kind::Bench => (self.stores(i), self.own_chests(i)),
            Kind::Basket | Kind::Lumber => (Vec::new(), self.own_chests(i)),
            Kind::Stall => (self.shelves(i), Vec::new()),
            Kind::Mail => {
                let Work::Mail(pad) = work else {
                    return None;
                };
                let owner = pad.owner.unwrap_or(self.uid);
                (self.open_stores(*cell, owner), Vec::new())
            }
            Kind::Oven => (Vec::new(), self.oven_chests(i)),
            Kind::WormBurrow => (one(self.worm_feeder(i)), one(self.worm_box(i))),
            _ => return None,
        })
    }

    /// Сундуки рядом с этой клеткой, кроме запаса соседа по миру.
    fn free_chests(&self, cell: Cell) -> Vec<usize> {
        let mut near = self.chests_near(cell);
        near.retain(|&n| !self.is_neighbors(&self.buildings[n]));
        near
    }

    /// Сундуки, в которые печка кладёт выпечку (`FarmLinks.oven_chests`).
    pub(in crate::world) fn oven_chests(&self, i: usize) -> Vec<usize> {
        let mut near = self.free_chests(self.buildings[i].cell);
        near.retain(|&n| !self.is_stranger(i, n));
        near
    }

    /// С кем постройка из лапы работала бы здесь. Сундуку, рядом с которым никого, показываем, кому он нужен.
    pub fn links_ahead(&self, kind: Kind, cell: Cell) -> Links {
        let mut frames = frames(kind, cell);
        let mut lines = Vec::new();
        if !matches!(kind, Kind::Chest | Kind::OrderBox) {
            for n in self.free_chests(cell) {
                let at = self.buildings[n].cell;
                if takes(kind) {
                    lines.push((at, cell, Flow::Takes));
                }
                if puts(kind) {
                    lines.push((cell, at, Flow::Puts));
                }
            }
            return Links { frames, lines };
        }
        for n in self.built_around(cell, WORK_CHEST_CELLS) {
            let Building { kind, cell: at, .. } = self.buildings[n];
            if !self.wants_chests(n) {
                continue;
            }
            if takes(kind) {
                lines.push((cell, at, Flow::Takes));
            }
            if puts(kind) {
                lines.push((at, cell, Flow::Puts));
            }
        }
        if lines.is_empty() {
            let needy = self.needy(kind, cell);
            frames.extend(needy.map(|at| (at, WORK_CHEST_CELLS, Reach::Needs)));
        }
        Links { frames, lines }
    }

    /// Ближняя постройка котика, у которой ещё нет сундука. Ящик заказа подойдёт любой, кто делает или собирает.
    fn needy(&self, kind: Kind, cell: Cell) -> Option<Cell> {
        let mine = (0..self.buildings.len()).filter(|&n| self.wants_chests(n));
        let lacks = mine.filter(|&n| {
            let Building {
                kind: own, cell, ..
            } = self.buildings[n];
            if kind == Kind::OrderBox {
                puts(own) && own != Kind::Oven
            } else {
                self.chests_near(cell).is_empty()
            }
        });
        let away = lacks.map(|n| (apart(self.buildings[n].cell, cell), self.buildings[n].cell));
        let near = away.filter(|&(away, _)| away <= FAR);
        near.min_by_key(|&(away, _)| away).map(|(_, at)| at)
    }

    /// Работает ли эта постройка с сундуками и слушается ли котика. Печка — общая.
    fn wants_chests(&self, n: usize) -> bool {
        let kind = self.buildings[n].kind;
        (takes(kind) || puts(kind)) && (kind == Kind::Oven || self.is_mine(n))
    }

    /// Постройки в квадрате вокруг клетки, сверху вниз и слева направо.
    fn built_around(&self, cell: Cell, side: i32) -> Vec<usize> {
        let at = |n: usize| self.buildings[n].cell;
        let all = 0..self.buildings.len();
        let mut near: Vec<_> = all.filter(|&n| apart(at(n), cell) <= side).collect();
        near.sort_by_key(|&n| (at(n).y, at(n).x));
        near
    }
}

fn apart(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs().max((a.y - b.y).abs())
}
