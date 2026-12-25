//! Шаг 10: вентиляция на полу пещер, из неё ночью выходят фантомы.

use super::{Cell, World, H, W};
use crate::rng::Rng;
use crate::terrain::tile::*;

/// Balance.VENTS_RANDOM и VENT_MIN_GAP.
const COUNT: usize = 14;
const GAP: i32 = 16;

impl World {
    /// Первая вентиляция уже стоит у лагеря.
    pub(super) fn place_vents(&mut self, rng: &mut Rng) {
        let full = self.vents.len() + COUNT;
        for _ in 0..COUNT * 40 {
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
