//! Воспроизводим маршрут tools/fog_reference.gd на рельефе, рассчитанном в Rust.
use mur_glitch_core::fog::{radius_at, Fog, Player, Rect, Sight};
use mur_glitch_core::terrain::{Biome, Terrain, HEIGHT, WIDTH};
use std::io;

fn number(input: &mut &[u8]) -> i32 {
    let (bytes, rest) = input.split_at(4);
    *input = rest;
    i32::from_le_bytes(bytes.try_into().unwrap())
}

fn string<'a>(input: &mut &'a [u8]) -> &'a str {
    let n = number(input) as usize;
    let (bytes, rest) = input.split_at(n);
    *input = rest;
    std::str::from_utf8(bytes).unwrap()
}

fn main() -> io::Result<()> {
    let path = std::env::args_os().nth(1).expect("Укажите файл fog.bin");
    let data = std::fs::read(path)?;
    let mut input = data.as_slice();
    let mut maps = 0;
    let mut steps = 0;
    let mut opened = 0;
    for seed in [31337, 4242, 12345] {
        for biome in Biome::ALL {
            let name = biome.id();
            assert_eq!(i64::from(number(&mut input)), seed);
            assert_eq!(string(&mut input), name);
            let terrain = Terrain::generate(seed, biome);
            let surface = Some(&terrain.surface);
            let mut fog = Fog::new();
            let mut sight = Sight::default();
            let mut operations = [0; 3];
            let route = number(&mut input);
            assert_eq!(route, 18, "{seed} {name} — длина маршрута");
            for step in 1..=route {
                let op = string(&mut input);
                let cell = (number(&mut input), number(&mut input));
                let arg = number(&mut input);
                let radius = number(&mut input);
                let direction = number(&mut input);
                let count = number(&mut input) as usize;
                let total = number(&mut input) as usize;
                let rect = Rect {
                    x: number(&mut input) as usize,
                    y: number(&mut input) as usize,
                    width: number(&mut input) as usize,
                    height: number(&mut input) as usize,
                };
                let context = format!("{seed} {name}, {op} {cell:?}, аргумент {arg}, шаг {step}");
                let change = match op {
                    "circle" => {
                        operations[0] += 1;
                        let r = radius_at(surface, cell, arg as u32);
                        assert_eq!(i32::from(r), radius, "{context} — радиус");
                        fog.reveal_around(cell, r)
                    }
                    "beam" => {
                        operations[1] += 1;
                        sight.beam_tick(
                            &mut fog,
                            surface,
                            Player {
                                cell,
                                flashlight: true,
                                facing: arg,
                                ..Player::default()
                            },
                        )
                    }
                    "list" => {
                        operations[2] += 1;
                        let (x, y) = cell;
                        fog.reveal_cells(&[
                            cell,
                            (x + 2, y + 1),
                            cell,
                            (-1, 0),
                            (WIDTH as i32, HEIGHT as i32),
                            (x - 1, y + 2),
                        ])
                    }
                    _ => panic!("Неизвестная команда {context}"),
                };
                let (bounds, indices) = change.map(|c| (c.rect, c.indices)).unwrap_or_default();
                assert_eq!(
                    sight.beam_direction().unwrap_or(0),
                    direction,
                    "{context} — луч"
                );
                assert_eq!(bounds, rect, "{context} — область обновления");
                assert_eq!(indices.len(), count, "{context} — число новых клеток");
                for (i, &index) in indices.iter().enumerate() {
                    let expected = number(&mut input) as u32;
                    assert_eq!(index, expected, "{context} — новая клетка {i}");
                }
                assert_eq!(fog.total(), total, "{context} — открыто всего");
                steps += 1;
            }
            assert_eq!(operations, [8, 8, 2], "{seed} {name} — неполный маршрут");
            let (mask, rest) = input.split_at(WIDTH * HEIGHT);
            input = rest;
            if let Some(i) = mask.iter().zip(fog.mask()).position(|(a, b)| a != b) {
                panic!("{seed} {name} — маска ({}, {})", i % WIDTH, i / WIDTH);
            }
            opened += fog.total();
            maps += 1;
        }
    }
    assert!(input.is_empty(), "Лишние данные в конце выгрузки");
    println!(
        "Туман совпал с Godot. Карт {maps}, шагов {steps}, открыто {opened} из {} клеток",
        maps * WIDTH * HEIGHT
    );
    Ok(())
}
