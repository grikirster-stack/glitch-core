//! Голос смеси (ADR-029 §§ 26, 27) вместо импульса: тирекс рычит, и тени бегут
//! (scripts/entities/trex_roar.gd), а саламандра с пингвином чихают вперёд
//! (scripts/entities/mix_sneeze.gd). Огненный чих поджигает фитили и плавит лёд, ледяной тушит их,
//! морозит верх воды и остужает верх лавы.

use super::{GameWorld, Omen, Reply};
use crate::{
    body::{cell_of, center, TILE},
    catalog::{
        balance::{SNEEZE_CELLS, SNEEZE_R},
        Tile,
    },
    cells::WATER_FULL,
    hero::Voice,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Столько воды даёт клетка льда, и столько же, самое меньшее, замерзает.
const THAW: u8 = WATER_FULL / 2;
/// Чих расходится: на каждый пиксель вперёд — столько вверх и вниз.
const SPREAD: f64 = 0.6;

impl GameWorld {
    /// Рычит или чихает: это слышат все рядом, а чих ещё и меняет мир перед мордочкой. Возвращает, что
    /// вышло с фитилями.
    pub(super) fn speak_up(&mut self, voice: Voice) -> Option<Reply> {
        self.hero.open_mouth(voice);
        let hero = &self.hero;
        self.omens.push(Omen::Voiced {
            at: hero.position,
            facing: hero.facing,
            voice,
            by_hero: true,
        });
        self.answer_voice(voice);
        if voice == Voice::Roar {
            return None;
        }
        let reply = self.sneeze_on_fuses(voice);
        self.sneeze_on_ground(voice);
        reply
    }

    /// Заряды перед мордочкой, до которых чих долетает, а не упирается в стену.
    fn sneeze_on_fuses(&mut self, voice: Voice) -> Option<Reply> {
        let here = cell_of(self.hero.position);
        let (from, facing) = (center(here), self.hero.facing);
        let reaches = |&i: &usize| {
            let Cell { x, y } = self.buildings[i].cell;
            let to = center((x, y));
            let way = to - from;
            let ahead = way.x() * f64::from(facing);
            (x - here.0) * facing >= 0
                && way.length() <= SNEEZE_R
                && way.y().abs() <= ahead * SPREAD + TILE
                && self.is_clear(from, to)
        };
        let mut charges: Vec<usize> = self.charges().filter(reaches).collect();
        charges.sort_by_key(|&i| {
            let Cell { x, y } = self.buildings[i].cell;
            (y, x * facing)
        });
        let mut reply = None;
        for i in charges {
            let cell = self.buildings[i].cell;
            match (voice, self.is_fused(i)) {
                (Voice::Fire, false) => match self.light_fuse(i, self.uid) {
                    Ok(()) => reply = Some(Reply::Fused(cell)),
                    Err(_) if matches!(reply, Some(Reply::Fused(_))) => {}
                    Err(haven) => reply = Some(Reply::Unsafe(haven)),
                },
                (Voice::Ice, true) if !self.is_trap_of_other(i) => {
                    self.cool_charge(i);
                    reply = Some(Reply::Snuffed(cell));
                }
                _ => {}
            }
        }
        reply
    }

    /// Столбцы перед котиком, от ближнего. Стена в его рост останавливает чих, ступенька — нет.
    fn sneeze_on_ground(&mut self, voice: Voice) {
        let hero = &self.hero;
        let (facing, soles) = (hero.facing, hero.size().y() * 0.5 - 2.0);
        let (x, row) = cell_of(hero.position.offset(0.0, soles));
        for ahead in 1..=SNEEZE_CELLS {
            let x = x + ahead * facing;
            if voice == Voice::Fire {
                self.melt_column(x, row);
            } else {
                self.freeze_column(x, row);
            }
            let is_wall = |y| self.space().def(x, y).solid;
            if is_wall(row) && is_wall(row - 1) {
                return;
            }
        }
    }

    /// Лёд столбца тает: стенка — на две клетки в рост котика, пол — верхняя клетка.
    fn melt_column(&mut self, x: i32, row: i32) {
        for y in row - 1..row + 3 {
            if !self.space().def(x, y).solid {
                continue;
            }
            if self.space().tile(x, y) == Tile::ICE && self.is_loose(Cell { x, y }) {
                self.set_tile(x, y, Tile::AIR.0);
                self.pour(x, y, THAW.into());
            }
            if y >= row {
                return;
            }
        }
    }

    /// Верх воды замерзает, верх лавы каменеет. Под твёрдым верхом чиху делать нечего.
    fn freeze_column(&mut self, x: i32, row: i32) {
        for y in row - 2..row + 4 {
            let cell = Cell { x, y };
            let tile = self.space().tile(x, y);
            if self.space().def(x, y).solid {
                if y >= row - 1 {
                    return;
                }
                continue;
            } else if !tile.is_liquid() {
                continue;
            }
            let is_covered = {
                let space = self.space();
                space.def(x, y - 1).solid || space.tile(x, y - 1).is_liquid()
            };
            let corner = center((x, y)).offset(-TILE * 0.5, -TILE * 0.5);
            if is_covered || !self.is_loose(cell) || self.hero.touches(corner, TILE as f32) {
                return;
            }
            if tile == Tile::LAVA {
                self.set_tile(x, y, Tile::STONE.0);
            } else if self.cells.water_at(x, y) >= THAW && !self.is_fish_pond(cell) {
                // Вода стала льдом, а не ушла вверх, как из-под блока.
                self.cells.set_water(x, y, 0);
                self.set_tile(x, y, Tile::ICE.0);
            }
            return;
        }
    }

    /// Клетку можно трогать: она не фундамент, и постройки в ней нет.
    fn is_loose(&self, cell @ Cell { x, y }: Cell) -> bool {
        super::inside(x.into(), y.into()).is_some()
            && !self.is_protected(x, y)
            && self.building_at(cell).is_none()
    }
}
