//! Земля писем Первой семёрки, в которые можно войти (docs/adr/0039-answer-me.md, шестьдесят четвёртый проход): пологий край
//! без пещер, озёр и деревни, а посередине — ровная сцена. Что на ней стоит и кто выходит, решает само письмо:
//! [`crate::campaign`]. В Godot писем таких нет.

use super::{Cell, Shape as Land, World, CAMP};
use crate::terrain::{tile::*, Biome, Relief};

/// Полуширина сцены: ни холмов, ни деревьев на ней нет.
const STAGE: i32 = 26;
/// Горка под маяк в Снегу: столбец от середины сцены, полуширина вершины и высота. Дальше — по ступеньке на клетку.
const MOUND: (i32, i32, i32) = (13, 3, 3);
/// Сугроб на другом краю сцены: столбец и сколько клеток в каждую сторону, по рядам от земли вверх.
pub(crate) const DRIFT: (i32, [i32; 3]) = (-22, [3, 2, 1]);

pub(super) fn land(biome: Biome) -> Land {
    let usual = Land::of(biome);
    Land {
        relief: Relief {
            hills: usual.relief.hills.min(0.35),
            caves: 0.,
            lava: 0.,
            tunnels: 0,
            ..usual.relief
        },
        ..usual
    }
}

impl World {
    /// Край, где происходит то, о чём рассказывает письмо. `home` — сид дома: от него вся Первая семёрка, и письмо пишет тот же
    /// котик, что и в игре.
    pub fn letter(home: i64, biome: Biome) -> Self {
        let seed = biome.seed(crate::campaign::SEED);
        let refuge = Some(super::Place::Surface);
        Self::planned(super::Plan::Letter, home, seed, biome, refuge)
    }

    pub(super) fn place_letter(&mut self) {
        self.flatten(CAMP, STAGE, None);
        self.camp = Cell {
            x: CAMP,
            y: self.top(CAMP) - 1,
        };
        if self.biome == Biome::Snow {
            self.raise_mound();
            self.heap_snow();
        }
        let trees = self.biome.relief().trees;
        self.place_plants(1., trees);
        // Сцену не раскопать: под ней ничего нет, а письмо о другом.
        for x in CAMP - STAGE..=CAMP + STAGE {
            self.protect(x, self.top(x), 1, 2);
        }
    }

    fn raise_mound(&mut self) {
        let (middle, half, high) = MOUND;
        let reach = half + high;
        for aside in -reach..=reach {
            let x = CAMP + middle + aside;
            let rise = high.min(reach - aside.abs());
            let top = self.top(x) - rise;
            self.surface[x as usize] = top as u8;
            for y in top..=top + rise + 1 {
                self.set(x, y, if y == top { GRASS } else { DIRT });
            }
        }
    }

    fn heap_snow(&mut self) {
        let (aside, rows) = DRIFT;
        let middle = CAMP + aside;
        let ground = self.top(middle);
        for (row, half) in (1..).zip(rows) {
            for x in middle - half..=middle + half {
                self.set(x, ground - row, SNOW);
            }
        }
    }
}
