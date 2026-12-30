//! Свои блоки мира сервера в породе и на поверхности (`World._place_pack_blocks`): где и как часто, говорит `gen` в файле
//! мира. У каждого блока свои числа, поэтому остальной мир от них не сдвигается.
use super::{World, CAMP, H, W};
use crate::{
    catalog::{Spot, Tile},
    rng::Rng,
    terrain::{
        tile::{AIR, DIRT, GRASS, SAND, STONE},
        Noise,
    },
};

const SALT: i64 = 0x5_b10c;
/// Ближе стольких столбцов к лагерю ничего не рассыпают.
const CLEAR: i32 = 22;

impl World {
    pub(super) fn spread_blocks(&mut self) {
        for slot in 0..self.blocks.len() {
            let Some((spot, chance)) = self.blocks[slot].spread else {
                continue;
            };
            if chance > 0. {
                self.spread_block(slot as i32, spot, chance);
            }
        }
    }

    fn spread_block(&mut self, slot: i32, spot: Spot, chance: f64) {
        let tile = Tile::CUSTOM_0.0 + slot as u8;
        let mut rng = Rng::new(self.seed ^ (SALT + i64::from(slot) * 7919));
        let salt = 211 + slot * 13;
        let noise = Noise::new((self.seed as i32).wrapping_add(salt), 0.14, 2, false);
        let threshold = 0.78 - chance * 1.6;
        for x in (4..W - 4).filter(|x| (x - CAMP).abs() > CLEAR) {
            let top = self.top(x);
            let ground = self.tile(x, top);
            match spot {
                Spot::Surface => {
                    let is_free = matches!(ground, GRASS | SAND) && self.tile(x, top - 1) == AIR;
                    if is_free && f64::from(rng.randf()) < chance {
                        self.set(x, top - 1, tile);
                    }
                }
                Spot::Ground => {
                    let is_spot = f64::from(noise.line(x as f32)) > threshold;
                    if is_spot && matches!(ground, GRASS | SAND | DIRT) {
                        self.set(x, top, tile);
                    }
                }
                Spot::Cave | Spot::Deep => {
                    let depths = if spot == Spot::Cave {
                        0.1..=0.5
                    } else {
                        0.5..=1.
                    };
                    for y in top + 3..H - 3 {
                        let depth = f64::from(y - top) / f64::from(H - top);
                        if depths.contains(&depth)
                            && self.tile(x, y) == STONE
                            && f64::from(noise.at(x as f32, y as f32)) > threshold
                        {
                            self.set(x, y, tile);
                        }
                    }
                }
            }
        }
    }
}
