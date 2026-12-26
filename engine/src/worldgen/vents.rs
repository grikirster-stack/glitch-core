//! Шаг 10: вентиляция на полу пещер, из неё ночью выходят фантомы.

use super::{Cell, World, H, W};
use crate::catalog::balance::{VENTS_RANDOM, VENT_MIN_GAP as GAP};
use crate::rng::Rng;
use crate::terrain::tile::*;

impl World {
    /// Первая вентиляция уже стоит у лагеря.
    pub(super) fn place_vents(&mut self, rng: &mut Rng) {
        let full = self.vents.len() + VENTS_RANDOM as usize;
        for _ in 0..VENTS_RANDOM * 40 {
            if self.vents.len() == full {
                break;
            }
            let x = rng.int(8, W - 8);
            let mut y = rng.int(self.top(x) + 6, H - 12);
            if self.tile(x, y) != AIR {
                continue;
            }
            while y < H - 5 && self.tile(x, y + 1) == AIR {
                y += 1;
            }
            let crowded = |v: &Cell| (v.x - x).abs() < GAP && (v.y - y).abs() < GAP;
            if solid(self.tile(x, y + 1)) && !self.vents.iter().any(crowded) {
                self.vents.push(Cell { x, y });
            }
        }
    }
}
