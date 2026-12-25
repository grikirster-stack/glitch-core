//! Сверка поиска пути со свежей выгрузкой tools/path_reference.gd.
use mur_glitch_core::catalog::Catalog;
use mur_glitch_core::godot::Variant;
use mur_glitch_core::path::Paths;
use mur_glitch_core::terrain::{Biome, WIDTH};
use mur_glitch_core::worldgen::{Cell, World};
use std::time::{Duration, Instant};

fn ints<'a>(data: &'a Variant, key: &str) -> &'a [i32] {
    match data.get(key) {
        Some(Variant::PackedInt32Array(list)) => list,
        other => panic!("{key}: {other:?}"),
    }
}

fn cell(data: &Variant, key: &str) -> Cell {
    match data.get(key) {
        Some(&Variant::Vector2i([x, y])) => Cell { x, y },
        other => panic!("{key}: {other:?}"),
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл path.bin");
    let bytes = std::fs::read(path).unwrap();
    let mut input = bytes.as_slice();
    let (mut worlds, mut asked, mut found, mut walked) = (0, 0, 0, 0);
    let mut spent = Duration::ZERO;
    while let Some((size, rest)) = input.split_first_chunk() {
        let (record, rest) = rest.split_at(u32::from_le_bytes(*size) as usize);
        input = rest;
        let record = Variant::decode(record).expect("запись повреждена");
        let seed = record.get("seed").and_then(Variant::as_int).unwrap();
        let biome = Biome::ALL[worlds % Biome::ALL.len()];
        assert_eq!(
            record.get("biome").and_then(Variant::as_str),
            Some(biome.id())
        );
        let world = World::generate(seed, biome);
        let mut paths = Paths::new(&Catalog::new(biome), &world.tiles);
        let Some(Variant::Array(queries)) = record.get("queries") else {
            panic!("{seed} {}: нет запросов", biome.id());
        };
        for (k, query) in queries.iter().enumerate() {
            if query.get("edits").is_some() {
                for &[x, y, tile] in ints(query, "edits").as_chunks().0 {
                    paths.set_tile(x, y, tile as u8);
                }
            }
            let (from, to) = (cell(query, "from"), cell(query, "to"));
            let start = Instant::now();
            let rust = paths.find(from, to);
            spent += start.elapsed();
            let rust: Vec<i32> = rust.iter().map(|c| c.y * WIDTH as i32 + c.x).collect();
            let godot = ints(query, "path");
            if godot != rust {
                let step = godot.iter().zip(&rust).position(|(a, b)| a != b);
                panic!(
                    "{seed} {}, запрос {k}, {from:?} → {to:?}. Клеток в Godot {}, в Rust {}, \
                     разошлись на шаге {step:?}",
                    biome.id(),
                    godot.len(),
                    rust.len()
                );
            }
            asked += 1;
            found += usize::from(!rust.is_empty());
            walked += rust.len();
        }
        worlds += 1;
    }
    assert!(worlds >= 3 * Biome::ALL.len() && worlds % Biome::ALL.len() == 0);
    println!(
        "Пути Godot и Rust совпали клетка в клетку. Миров {worlds}, запросов {asked}, дорог \
         {found}, клеток в них {walked}. В среднем {:.0} мкс на запрос",
        spent.as_secs_f64() * 1e6 / asked as f64
    );
}
