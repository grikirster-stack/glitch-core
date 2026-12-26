//! Проверка промежуточного рельефа по свежей выгрузке tools/terrain_reference.gd.
use mur_glitch_core::terrain::{Biome, Terrain, HEIGHT, WIDTH};
use std::io::{self, Read};

fn read<const N: usize>(data: &mut &[u8]) -> io::Result<[u8; N]> {
    let mut buf = [0; N];
    data.read_exact(&mut buf)?;
    Ok(buf)
}

fn main() -> io::Result<()> {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл terrain.bin");
    let bytes = std::fs::read(path)?;
    let mut input = bytes.as_slice();
    let mut failures = 0;
    let mut maps = 0;
    let mut trees = 0;
    let cases = [31337, 4242, 12345]
        .into_iter()
        .flat_map(|seed| [(seed, "world"), (seed, "flat")]);
    for (seed, canvas) in cases {
        for biome in Biome::ALL {
            // Порядок и состав выборки проверяем тоже, чтобы пропуск карты ронял CI.
            assert_eq!(u32::from_le_bytes(read(&mut input)?), seed);
            let name = biome.id();
            for label in [canvas, name] {
                assert_eq!(u32::from_le_bytes(read(&mut input)?) as usize, label.len());
                assert!(input.starts_with(label.as_bytes()), "Ожидалось {label}");
                input = &input[label.len()..];
            }
            let state = i64::from_le_bytes(read(&mut input)?);
            let count = u32::from_le_bytes(read(&mut input)?);
            let mut spots = Vec::new();
            for _ in 0..count {
                spots.push(u16::from_le_bytes(read(&mut input)?));
            }
            let surface = read::<WIDTH>(&mut input)?;
            let mut tiles = vec![0; WIDTH * HEIGHT];
            input.read_exact(&mut tiles)?;

            let map = if canvas == "flat" {
                Terrain::flat(i64::from(seed), biome)
            } else {
                Terrain::generate(i64::from(seed), biome)
            };
            let mut mismatch = false;
            if state != map.rng_state || spots != map.tree_spots {
                eprintln!(
                    "{seed} {canvas} {name} — ГСЧ {state} / {}, деревья {spots:?} / {:?}",
                    map.rng_state, map.tree_spots
                );
                mismatch = true;
            }
            for (field, expected, actual) in [
                ("высота", &surface[..], &map.surface[..]),
                ("клетка", &tiles[..], &map.tiles[..]),
            ] {
                let mut diffs = expected
                    .iter()
                    .zip(actual)
                    .enumerate()
                    .filter(|(_, (a, b))| a != b);
                if let Some((i, (a, b))) = diffs.next() {
                    eprintln!(
                        "{seed} {canvas} {name} — {field} ({}, {}), Godot {a}, Rust {b}, всего отличий {}",
                        i % WIDTH,
                        i / WIDTH,
                        1 + diffs.count()
                    );
                    mismatch = true;
                }
            }
            failures += usize::from(mismatch);
            maps += 1;
            trees += spots.len();
        }
    }
    assert!(input.is_empty(), "В конце эталона остались данные");
    assert_eq!(failures, 0, "Количество карт с расхождениями");
    println!(
        "Godot и Rust совпали. Карт {maps}, клеток {}, высот {}, мест деревьев {trees}, состояний ГСЧ {maps}",
        maps * WIDTH * HEIGHT,
        maps * WIDTH
    );
    Ok(())
}
