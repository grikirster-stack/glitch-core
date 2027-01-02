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

/// Гора летуна — столб, сквозь который идут две пещерки: её столбцы, высота вершины и на какой высоте пол каждой пещерки.
/// Высота считается от земли, в клетках.
pub(crate) const PILLAR: (i32, i32) = (10, 15);
pub(crate) const SUMMIT: i32 = 30;
pub(crate) const TUNNELS: [i32; 2] = [10, 20];
/// Сколько в пещерке воздуха над полом.
pub(crate) const ROOM: i32 = 4;

/// Чаша, на дне которой Ядро: столбец середины, полуширина дна и глубина. Стенки — по ступеньке на клетку.
pub(crate) const BOWL: (i32, i32, i32) = (18, 4, 11);

/// Раскоп рудокопа: столбец, полуширина и сколько рядов до тёплого.
pub(crate) const PIT: (i32, i32, i32) = (9, 1, 9);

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
        match self.biome {
            Biome::Snow => {
                self.raise_mound();
                self.heap_snow();
            }
            Biome::Mountains => self.raise_pillar(),
            Biome::Hell => self.dig_bowl(),
            Biome::Bones => self.soften_pit(),
            _ => {}
        }
        let trees = self.biome.relief().trees;
        self.place_plants(1., trees);
        // Дикие растения закрыли бы собой то, ради чего сюда пришли.
        self.plants
            .retain(|plant| (plant.ground.x - CAMP).abs() > STAGE);
        // Сцену не раскопать: под ней ничего нет, а письмо о другом. Копают только там, где оно просит.
        for x in CAMP - STAGE..=CAMP + STAGE {
            let is_pit = self.biome == Biome::Bones && (x - CAMP - PIT.0).abs() <= PIT.1;
            let low = if is_pit { PIT.2 } else { 0 };
            self.protect(x, self.top(x) + low, 1, 2);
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

    /// Гора летуна. По обе стороны от неё — ветер, и он поднимает от пещерки к пещерке.
    fn raise_pillar(&mut self) {
        let ground = self.top(CAMP);
        for x in CAMP + PILLAR.0..=CAMP + PILLAR.1 {
            for up in 0..=SUMMIT {
                let material = match up {
                    SUMMIT => GRASS,
                    _ if up > SUMMIT - 3 => DIRT,
                    _ => STONE,
                };
                let is_air = TUNNELS
                    .iter()
                    .any(|&floor| (floor + 1..=floor + ROOM).contains(&up));
                self.set(x, ground - up, if is_air { AIR } else { material });
            }
            // Сцену держит земля под горой, а не её вершина: там тоже не копают.
            for up in TUNNELS.into_iter().chain([SUMMIT]) {
                self.protect(x, ground - up, 1, 2);
            }
        }
    }

    fn dig_bowl(&mut self) {
        let (middle, half, deep) = BOWL;
        let reach = half + deep;
        for aside in -reach..=reach {
            let x = CAMP + middle + aside;
            let ground = self.top(x);
            let down = deep.min(reach - aside.abs());
            for y in ground..ground + down {
                self.set(x, y, AIR);
            }
            let top = ground + down;
            self.surface[x as usize] = top as u8;
            for y in top..=top + 3 {
                self.set(x, y, OBSIDIAN);
            }
        }
    }

    /// Там, где копают, земля мягкая до самого тёплого.
    fn soften_pit(&mut self) {
        let (middle, half, deep) = PIT;
        for x in CAMP + middle - half..=CAMP + middle + half {
            let ground = self.top(x);
            for row in 0..deep {
                let bone = (x + 2 * row) % 5 == 0;
                self.set(x, ground + row, if bone { SAND } else { DIRT });
            }
        }
    }
}
