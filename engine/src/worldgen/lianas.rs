//! Лианы: дикие с потолков пещер у поверхности, за ними деревенские и последней — двора.

use super::village::{Liana, BURROW_LIANA, STAR_LIANA};
use super::{index, Cell, World, CAMP, H, W};
use crate::rng::Rng;
use crate::terrain::tile::*;
use alloc::vec;

const SALT: i64 = 0x4c69_616e;
const WILD: usize = 140;

impl World {
    pub(super) fn place_lianas(&mut self) {
        let mut rng = Rng::new(self.seed ^ SALT);
        let mut hung = vec![false; self.tiles.len()];
        for x in 6..W - 6 {
            if self.lianas.len() >= WILD {
                break;
            }
            if (x - CAMP).abs() <= 26 || self.beside_village(x, 3) {
                continue;
            }
            let mut y = self.top(x) + 1;
            while y < (self.top(x) + 45).min(H - 10) {
                let free = self.tile(x, y) == AIR && solid(self.tile(x, y - 1));
                // Соседний столбец не вешаем: две лианы рядом сливаются в стену.
                if free && !hung[index(x - 1, y)] {
                    let air = (0..9).take_while(|k| self.tile(x, y + k) == AIR).count() as i32;
                    if air >= 3 && rng.chance(0.06) {
                        let len = rng.int(3, 7).min(air - 1);
                        for k in 0..len {
                            hung[index(x, y + k)] = true;
                        }
                        self.lianas.push(Liana {
                            top: Cell { x, y },
                            len,
                            anchor: None,
                        });
                        y += air;
                        continue;
                    }
                }
                y += 1;
            }
        }
        // Деревенские держатся за свои сакуры. Их порядок задан при посадке.
        let village = self.lianas.len();
        self.lianas.append(&mut self.village_lianas);
        if self.village.is_some() {
            self.lianas[village + STAR_LIANA].anchor = Some(3);
            self.lianas[village + BURROW_LIANA].anchor = Some(0);
        }
        for &(liana, tree) in &self.way.lianas {
            self.lianas[village + liana].anchor = Some(self.way.plants[tree]);
        }
        // Лиана у ствола Большого дерева есть в списке всегда, а висит, пока стоит двор.
        self.lianas.push(Liana {
            top: Cell {
                x: self.camp.x - 4,
                y: self.camp.y - 15,
            },
            len: 16,
            anchor: None,
        });
    }
}
