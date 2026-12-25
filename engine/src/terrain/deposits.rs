//! Шаги 5b–5d и 6b генерации из scripts/autoload/world.gd.
use super::{noise::Noise, tile::*, wave, Biome, Terrain, HEIGHT, WIDTH};
use crate::rng::Rng;

const SAND_SALT: i64 = 0x5341_4e44;
const CLAY_SALT: i64 = 0x434c_4159;
const FOSSIL_SALT: i64 = 0x464f_5353;
const OBSIDIAN_SALT: i64 = 0x4f42_5349;

impl Terrain {
    pub(super) fn deposits(&mut self) {
        self.sand_pockets();
        if self.biome != Biome::Mountains {
            self.worm_clay();
        }
        if self.biome == Biome::Bones {
            self.fossils();
        }
    }

    fn sand_pockets(&mut self) {
        let mut rng = Rng::new(self.seed ^ SAND_SALT);
        for side in [1, -1, 1, -1, 1, -1] {
            // Линзы не дальше 114 столбцов от середины карты, всегда внутри мира.
            let cx = WIDTH as i32 / 2 + side * rng.int(24, 110);
            let cy = i32::from(self.surface[cx as usize]) + rng.int(4, 14);
            let hw = rng.int(3, 4);
            let hh = rng.int(1, 2);
            for dy in -hh..=hh {
                let y = (cy + dy) as usize;
                let fy = f64::from(dy) / (f64::from(hh) + 0.5);
                for dx in -hw..=hw {
                    let x = (cx + dx) as usize;
                    let fx = f64::from(dx) / f64::from(hw);
                    if fx * fx + fy * fy <= 1.0 && y > usize::from(self.surface[x]) + 2 {
                        self.replace_rock(x, y, HEIGHT - 3, SAND);
                    }
                }
            }
        }
    }

    fn worm_clay(&mut self) {
        let seed = self.seed ^ CLAY_SALT;
        let mut rng = Rng::new(seed);
        let gaps = Noise::new(seed as i32, 0.05, 2, false);
        for (k, depth) in [23., 35., 48., 62.].into_iter().enumerate() {
            // В GDScript результаты randf_range расширяются до float (f64).
            let base = depth + f64::from(rng.range(-1.5, 1.5));
            let freq = f64::from(rng.range(0.035, 0.06));
            let phase = f64::from(rng.range(0.0, core::f32::consts::TAU));
            let amp = f64::from(rng.range(2.0, 3.5));
            for x in 1..WIDTH - 1 {
                if f64::from(gaps.at(x as f32, (k * 97) as f32)) > 0.42 {
                    continue;
                }
                let t = x as f64 * freq;
                let offset = base + wave(t + phase) * amp;
                // Глубина всегда положительна, поэтому round равен отсечению после +0,5.
                let mid = usize::from(self.surface[x]) + (offset + 0.5) as usize;
                let thick = if wave(t * 2.7 + phase * 1.3) > 0.2 {
                    3
                } else {
                    2
                };
                for y in mid..(mid + thick).min(HEIGHT - 5) {
                    let tile = &mut self.tiles[y * WIDTH + x];
                    if *tile == STONE {
                        *tile = DIRT;
                    }
                }
            }
        }
    }

    fn fossils(&mut self) {
        let mut rng = Rng::new(self.seed ^ FOSSIL_SALT);
        for _ in 0..70 {
            let x = rng.int(8, WIDTH as i32 - 14);
            if (x - WIDTH as i32 / 2).abs() <= 18 {
                continue;
            }
            let y = i32::from(self.surface[x as usize]) + rng.int(2, 34);
            if f64::from(rng.randf()) < 0.65 {
                let last = rng.int(3, 5) - 1;
                let dy = rng.int(-1, 1);
                for s in 0..=last {
                    self.fossil_cell(x + s, y + s * dy / 2);
                }
                self.fossil_cell(x, y - 1);
                self.fossil_cell(x + last, y + last * dy / 2 + 1);
            } else {
                for rx in [x, x + 2, x + 4] {
                    self.fossil_cell(rx, y);
                    self.fossil_cell(rx + 1, y + 1);
                    self.fossil_cell(rx + 1, y + 2);
                }
                for s in 0..6 {
                    self.fossil_cell(x + s, y - 1);
                }
            }
        }
        // Тот же генератор продолжает расставлять кости в обрывах.
        for x in 8..WIDTH - 9 {
            if x.abs_diff(WIDTH / 2) <= 18 {
                continue;
            }
            let d = i32::from(self.surface[x + 1]) - i32::from(self.surface[x]);
            if d.abs() < 3 || rng.randf() > 0.5 {
                continue;
            }
            let wall = if d > 0 { x } else { x + 1 };
            let into = -d.signum();
            let y = i32::from(self.surface[wall]) + rng.int(1, 2);
            for s in 0..3 {
                self.fossil_cell(wall as i32 + s * into, y);
            }
            self.fossil_cell(wall as i32 + 2 * into, y - 1);
        }
    }

    fn fossil_cell(&mut self, x: i32, y: i32) {
        self.replace_rock(x as usize, y as usize, HEIGHT - 4, FOSSIL);
    }

    fn replace_rock(&mut self, x: usize, y: usize, bottom: usize, material: u8) {
        if x < WIDTH && y < bottom {
            let tile = &mut self.tiles[y * WIDTH + x];
            if matches!(*tile, SANDSTONE | STONE | DIRT) {
                *tile = material;
            }
        }
    }

    pub(super) fn obsidian(&mut self) {
        for y in 1..HEIGHT - 4 {
            for x in 1..WIDTH - 1 {
                let i = y * WIDTH + x;
                if self.tiles[i] != LAVA {
                    continue;
                }
                // Две соседние клетки лавы дают один результат для общей стенки.
                // Корка не меняет саму лаву, поэтому набор посещённых клеток не нужен.
                for j in [i - 1, i + 1, i - WIDTH, i + WIDTH] {
                    if matches!(self.tiles[j], STONE | DIRT | GRASS | SAND)
                        && obsidian_hash(j % WIDTH, j / WIDTH, self.seed) % 1000 < 600
                    {
                        self.tiles[j] = OBSIDIAN;
                    }
                }
            }
        }
    }
}

// Godot 4.7.2, Vector3i::hash (core/math/vector3i.h). Три слова MurmurHash3
// с начальным значением Godot и fmix32 без примешивания длины буфера.
fn obsidian_hash(x: usize, y: usize, seed: i64) -> u32 {
    let mut h = 0x07f0_7c65;
    for word in [x as u32, y as u32, (seed ^ OBSIDIAN_SALT) as u32] {
        let part = word
            .wrapping_mul(0xcc9e_2d51)
            .rotate_left(15)
            .wrapping_mul(0x1b87_3593);
        h = (h ^ part)
            .rotate_left(13)
            .wrapping_mul(5)
            .wrapping_add(0xe654_6b64);
    }
    h = (h ^ (h >> 16)).wrapping_mul(0x85eb_ca6b);
    h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    h ^ (h >> 16)
}

#[test]
fn godot_472_obsidian_hash() {
    assert_eq!(obsidian_hash(0, 0, 31337), 2291813168);
    assert_eq!(obsidian_hash(321, 129, 4242), 1164095075);
    assert_eq!(obsidian_hash(639, 176, 12345), 3092161270);
    assert_eq!(obsidian_hash(321, 129, -1), 2168150646);
}
