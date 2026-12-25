//! Сверка воды и лавы с Godot по свежей выгрузке tools/fluid_reference.gd.
//! Повторяет те же действия и после каждого такта сравнивает отпечатки состояния.
use mur_glitch_core::{
    catalog::{Catalog, Tile},
    cells::{Cells, Stats},
    sort::sort_custom,
    terrain::{tile::AIR, Biome, Terrain, HEIGHT, WIDTH},
};
use std::time::{Duration, Instant};

struct Input<'a>(&'a [u8]);

impl Input<'_> {
    fn bytes(&mut self, count: usize) -> &[u8] {
        let (head, tail) = self.0.split_at(count);
        self.0 = tail;
        head
    }

    fn u8(&mut self) -> u8 {
        self.bytes(1)[0]
    }

    fn u16(&mut self) -> i32 {
        i32::from(u16::from_le_bytes(self.bytes(2).try_into().unwrap()))
    }

    fn u32(&mut self) -> u32 {
        u32::from_le_bytes(self.bytes(4).try_into().unwrap())
    }

    fn u64(&mut self) -> u64 {
        u64::from_le_bytes(self.bytes(8).try_into().unwrap())
    }

    fn cell(&mut self) -> (i32, i32) {
        (self.u16(), self.u16())
    }
}

/// `hash()` из GDScript для упакованных массивов — MurmurHash3 x86_32.
fn hash(data: &[u8]) -> u32 {
    if data.is_empty() {
        return 0;
    }
    let mix = |k: u32| {
        k.wrapping_mul(0xcc9e_2d51)
            .rotate_left(15)
            .wrapping_mul(0x1b87_3593)
    };
    let mut h: u32 = 0x07f0_7c65;
    // Все проверяемые массивы кратны четырём байтам, хвоста у них нет.
    let (words, tail) = data.as_chunks::<4>();
    assert!(tail.is_empty());
    for &word in words {
        h ^= mix(u32::from_le_bytes(word));
        h = h.rotate_left(13).wrapping_mul(5).wrapping_add(0xe654_6b64);
    }
    h ^= data.len() as u32;
    h = (h ^ (h >> 16)).wrapping_mul(0x85eb_ca6b);
    h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    h ^ (h >> 16)
}

fn queue_hash(queue: &[u32]) -> u32 {
    let bytes: Vec<u8> = queue.iter().flat_map(|i| i.to_le_bytes()).collect();
    hash(&bytes)
}

#[derive(Default)]
struct Total {
    worlds: u32,
    actions: u32,
    ticks: u32,
    water_ticks: u32,
    godot: Duration,
    rust: Duration,
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл fluid.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let count = usize::from(input.u8());
    let catalog = Catalog::new(Biome::Meadow);
    for (id, &solid) in input.bytes(count).iter().enumerate() {
        let actual = catalog.tile(Tile(id as u8)).solid;
        assert_eq!(actual, solid != 0, "твёрдость тайла {id}");
    }
    for case in 0..input.u16() {
        let size = input.u16();
        let keys: Vec<i32> = (0..size).map(|_| input.u16()).collect();
        let mut order: Vec<i32> = (0..size).collect();
        sort_custom(&mut order, |&a, &b| keys[a as usize] < keys[b as usize]);
        let expected: Vec<i32> = (0..size).map(|_| input.u16()).collect();
        assert_eq!(order, expected, "сортировка, случай {case}");
    }
    let mut total = Total::default();
    while !input.0.is_empty() {
        let seed = i64::from(input.u32());
        let biome = Biome::ALL[usize::from(input.u8())];
        let name = format!("сид {seed}, {}", biome.id());
        if let Err(problem) = replay(&mut input, seed, biome, &mut total) {
            eprintln!("{name} — {problem}");
            std::process::exit(1);
        }
        total.worlds += 1;
    }
    assert_eq!(total.worlds, 24, "миров в эталоне");
    println!(
        "Godot и Rust совпали. Миров {}, действий {}, тактов {} — клетки, вода, лава и обе очереди",
        total.worlds, total.actions, total.ticks
    );
    let per_tick = |time: Duration| time.as_secs_f64() * 1e6 / f64::from(total.water_ticks);
    println!(
        "Такт воды в среднем — GDScript {:.0} мкс, Rust {:.1} мкс",
        per_tick(total.godot),
        per_tick(total.rust)
    );
}

fn replay(input: &mut Input, seed: i64, biome: Biome, total: &mut Total) -> Result<(), String> {
    let mut tiles = Terrain::generate(seed, biome).tiles;
    for _ in 0..input.u8() {
        tiles[input.u32() as usize] = AIR;
    }
    let catalog = Catalog::new(biome);
    let mut cells = Cells::new(&catalog, tiles);
    // Отпечаток говорит, на каком такте разошлись. Клетку покажет ближайший полный снимок.
    let mut broken = None;
    for action in 0.. {
        let code = input.u8();
        match code {
            0 => break,
            1 => {
                let (x, y) = input.cell();
                cells.set_tile(x, y, input.u8());
            }
            2 => {
                let (x, y) = input.cell();
                cells.set_water(x, y, input.u8());
            }
            3 | 4 => {
                let (x, y) = input.cell();
                let amount = i32::from(input.u8());
                let expected = i32::from(input.u8());
                let actual = if code == 3 {
                    cells.pour(x, y, amount)
                } else {
                    cells.scoop(x, y, amount)
                };
                if actual != expected {
                    return Err(format!(
                        "действие {action}, ведро {amount} в ({x}, {y}): Godot {expected}, Rust {actual}"
                    ));
                }
            }
            5 => {
                let count = input.u8();
                let lifted: Vec<u32> = (0..count).map(|_| input.u32()).collect();
                cells.lift_water(&lifted);
            }
            6 => {
                let (x, y) = input.cell();
                cells.set_lava(x, y, input.u8());
            }
            7 => {
                for frame in 0..input.u8() {
                    let before = cells.stats;
                    let start = Instant::now();
                    cells.step();
                    let spent = start.elapsed();
                    let water = cells.stats.water_ticks - before.water_ticks;
                    let ticks = water + cells.stats.lava_ticks - before.lava_ticks;
                    if water > 0 {
                        total.rust += spent;
                    }
                    let expected_ticks = u32::from(input.u8());
                    if ticks != expected_ticks {
                        return Err(broken.unwrap_or(format!(
                            "действие {action}, кадр {frame}: тактов в Godot {expected_ticks}, в Rust {ticks}"
                        )));
                    }
                    if ticks == 0 {
                        continue;
                    }
                    total.ticks += ticks;
                    let actual = [
                        ("клетки", hash(cells.tiles())),
                        ("вода", hash(cells.water())),
                        ("лава", hash(cells.lava())),
                        ("очередь воды", queue_hash(cells.water_queue())),
                        ("очередь лавы", queue_hash(cells.lava_queue())),
                    ];
                    for (what, print) in actual {
                        if input.u32() != print && broken.is_none() {
                            broken = Some(format!("действие {action}, кадр {frame}: {what}"));
                        }
                    }
                }
            }
            8 => {
                for (what, actual) in [
                    ("клетка", cells.tiles()),
                    ("вода", cells.water()),
                    ("лава", cells.lava()),
                ] {
                    let expected = input.bytes(WIDTH * HEIGHT);
                    if let Some(i) = (0..actual.len()).find(|&i| actual[i] != expected[i]) {
                        return Err(format!(
                            "{}; к действию {action} {what} ({}, {}): Godot {}, Rust {}",
                            broken.unwrap_or_default(),
                            i % WIDTH,
                            i / WIDTH,
                            expected[i],
                            actual[i]
                        ));
                    }
                }
                if let Some(problem) = broken {
                    return Err(problem);
                }
            }
            9 => {
                let (left, top) = input.cell();
                let (width, height) = (i32::from(input.u8()), i32::from(input.u8()));
                let tile = input.u8();
                for y in top..top + height {
                    for x in left..left + width {
                        cells.set_tile(x, y, tile);
                    }
                }
            }
            10 => {
                let queue = if input.u8() == 0 {
                    cells.water_queue()
                } else {
                    &[]
                };
                let timer = f64::from_bits(input.u64());
                let stats = cells.stats;
                let (tiles, water) = (cells.tiles().into(), cells.water().into());
                cells = Cells::restore(&catalog, tiles, water, queue, timer);
                cells.stats = stats;
            }
            _ => return Err(format!("неизвестное действие {code}")),
        }
        total.actions += u32::from(code != 7 && code != 8);
    }
    let expected = Stats {
        water_ticks: input.u32(),
        water_steps: input.u32(),
        scanned: input.u32(),
        lava_ticks: input.u32(),
        cooled: input.u32(),
        boiled: input.u32(),
    };
    total.godot += Duration::from_micros(input.u64());
    total.water_ticks += expected.water_ticks;
    if cells.stats != expected {
        return Err(format!(
            "счётчики: Godot {expected:?}, Rust {:?}",
            cells.stats
        ));
    }
    Ok(())
}
