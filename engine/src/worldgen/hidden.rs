//! Где мир прячет Мурград. Пока нужно только место небесного острова:
//! ложбина под ним срежет землю, и руины обходят её заранее.

use super::{CAMP, W};
use crate::rng::Rng;
use crate::terrain::{Biome, WIDTH};
use alloc::vec::Vec;

const SALT: i64 = 0x4849_4445;
const HALF: i32 = 50;
/// Дальние сдвиги от лагеря, с которого деревню не видно. Берём оба знака.
const OFFSETS: [i32; 10] = [110, 125, 140, 155, 170, 185, 200, 215, 230, 245];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Place {
    Surface,
    Sky,
    Deep,
}

/// Столбцы под островом и ряд новой травы на дне ложбины.
#[derive(Clone, Copy)]
pub(super) struct Hollow {
    pub left: i32,
    pub right: i32,
    pub ground: i32,
}

/// Кампания идёт на сиде 31337, её главы стоят у деревни на траве.
pub(super) fn place(seed: i64, biome: Biome) -> Place {
    if seed == 31337 {
        return Place::Surface;
    }
    let [surface, sky, deep] = match biome {
        Biome::Meadow => [0.4, 0.3, 0.3],
        Biome::Snow => [0.25, 0.25, 0.5],
        Biome::Mushroom => [0.3, 0.3, 0.4],
        Biome::City => [1.0, 0.0, 0.0],
        Biome::Mountains | Biome::Hell => [0.2, 0.5, 0.3],
        Biome::Forest => [0.5, 0.2, 0.3],
        Biome::Bones => [0.3, 0.2, 0.5],
    };
    let roll = f64::from(Rng::new(seed ^ SALT).randf());
    if roll < surface {
        Place::Surface
    } else if roll < surface + sky {
        Place::Sky
    } else if roll < surface + sky + deep {
        Place::Deep
    } else {
        Place::Surface
    }
}

fn candidates(seed: i64) -> Vec<i32> {
    let mut offsets: Vec<i32> = OFFSETS.into_iter().flat_map(|x| [x, -x]).collect();
    Rng::new(seed ^ (SALT + 1)).shuffle(&mut offsets);
    offsets
        .into_iter()
        .map(|x| CAMP + x)
        .filter(|&x| x - HALF - 4 >= 4 && x + HALF + 4 <= W - 5)
        .collect()
}

/// Середина острова и ряд его травы. Остров встаёт там, где земля ниже всего.
fn sky_site(seed: i64, surface: &[u8; WIDTH]) -> Option<(i32, i32)> {
    let mut best = None;
    let mut lowest = -1;
    for cx in candidates(seed) {
        let ground = &surface[(cx - HALF - 3) as usize..=(cx + HALF + 3) as usize];
        let high = i32::from(*ground.iter().min().unwrap());
        let low = i32::from(*ground.iter().max().unwrap());
        // Над морем лиане не на что опереться.
        if low <= 56 && high > lowest {
            lowest = high;
            best = Some((cx, (high - 18).max(20)));
        }
    }
    best
}

pub(super) fn sky_hollow(seed: i64, biome: Biome, surface: &[u8; WIDTH]) -> Option<Hollow> {
    if place(seed, biome) != Place::Sky {
        return None;
    }
    let (cx, floor) = sky_site(seed, surface)?;
    Some(Hollow {
        left: cx - HALF - 2,
        right: cx + HALF + 2,
        // Толщина острова, каменное брюшко и просвет до земли.
        ground: floor + 11 + 5 + 6,
    })
}
