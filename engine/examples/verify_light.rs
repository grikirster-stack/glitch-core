//! Сверка света со свежей выгрузкой tools/light_reference.gd.
use mur_glitch_core::catalog::{Catalog, Tile};
use mur_glitch_core::godot::Variant;
use mur_glitch_core::light::{Light, Lights};
use mur_glitch_core::terrain::{Biome, HEIGHT, WIDTH};
use mur_glitch_core::worldgen::World;
use std::time::{Duration, Instant};

const STRIDE: usize = 7;
const AROUND: [(i32, i32); 5] = [(0, 0), (3, 0), (0, -4), (-6, 5), (9, 2)];

/// Ответы сравниваем битами.
fn same(what: &str, godot: &[f64], rust: &[f64]) {
    assert_eq!(godot.len(), rust.len(), "{what}, количество");
    let bits = |list: &[f64]| list.iter().map(|n| n.to_bits()).collect::<Vec<_>>();
    if bits(godot) != bits(rust) {
        let i = (0..godot.len())
            .find(|&i| godot[i].to_bits() != rust[i].to_bits())
            .unwrap();
        panic!(
            "{what}, ответ {i}. Godot {:e}, Rust {:e}",
            godot[i], rust[i]
        );
    }
}

fn floats<'a>(data: &'a Variant, key: &str) -> &'a [f64] {
    match data.get(key) {
        Some(Variant::PackedFloat64Array(list)) => list,
        other => panic!("{key}: {other:?}"),
    }
}

struct Check {
    glowing: Vec<u8>,
    answers: usize,
    asked: usize,
    spent: Duration,
}

impl Check {
    fn map(&mut self, what: &str, record: &Variant, key: &str, lights: &Lights) {
        let start = Instant::now();
        let map: Vec<f64> = (0..WIDTH * HEIGHT)
            .step_by(STRIDE)
            .map(|i| lights.at((i % WIDTH) as i32, (i / WIDTH) as i32))
            .collect();
        self.spent += start.elapsed();
        self.asked += map.len();
        same(&format!("{what}, карта {key}"), floats(record, key), &map);
    }

    fn steps(&mut self, what: &str, steps: &[Variant], lights: &mut Lights) {
        let mut machines = Vec::new();
        for (k, step) in steps.iter().enumerate() {
            let what = format!("{what}, шаг {k}");
            let Some(&Variant::Vector2i([x, y])) = step.get("cell") else {
                panic!("{what}: {step:?}");
            };
            if let Some(tile) = step.get("tile").and_then(Variant::as_int) {
                lights.set_tile(x, y, tile as u8);
            } else if let Some(i) = step.get("remove").and_then(Variant::as_int) {
                lights.remove(machines[i as usize]);
            } else {
                let &[x, y, radius, power] = floats(step, "add") else {
                    panic!("{what}: {step:?}");
                };
                let (x, y) = (x as f32, y as f32);
                machines.push(lights.add(Light {
                    x,
                    y,
                    radius,
                    power,
                }));
            }
            let mut answers: Vec<f64> = AROUND
                .iter()
                .map(|(dx, dy)| lights.at(x + dx, y + dy))
                .collect();
            answers.extend(self.glowing.iter().map(|&id| lights.from_tile(x, y, id)));
            same(&what, floats(step, "light"), &answers);
            self.answers += answers.len();
            let count = step.get("count").and_then(Variant::as_int);
            assert_eq!(count, Some(lights.count() as i64), "{what}, источников");
            if step.get("frame").is_some() {
                let frame = floats(step, "frame").try_into().unwrap();
                let near: Vec<f64> = lights
                    .near(frame)
                    .flat_map(|l| [l.x.into(), l.y.into(), l.radius, l.power])
                    .collect();
                same(&format!("{what}, рамка"), floats(step, "near"), &near);
                self.answers += near.len() / 4;
            }
        }
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл light.bin");
    let bytes = std::fs::read(path).unwrap();
    let mut input = bytes.as_slice();
    let catalog = Catalog::new(Biome::Meadow);
    let mut check = Check {
        glowing: (0..Tile::COUNT as u8)
            .filter(|&id| catalog.tile(Tile(id)).light > 0.)
            .collect(),
        answers: 0,
        asked: 0,
        spent: Duration::ZERO,
    };
    let mut worlds = 0;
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
        let what = format!("{seed} {}", biome.id());

        let world = World::generate(seed, biome);
        let terminals = world.terminals.iter().map(|terminal| terminal.cell);
        let mut lights = Lights::new(&Catalog::new(biome), &world.tiles, &world.vents, terminals);
        check.map(&what, &record, "start", &lights);
        let Some(Variant::Array(steps)) = record.get("steps") else {
            panic!("{what}: нет действий");
        };
        check.steps(&what, steps, &mut lights);
        check.map(&what, &record, "end", &lights);
        worlds += 1;
    }
    assert!(worlds >= 3 * Biome::ALL.len() && worlds % Biome::ALL.len() == 0);
    println!(
        "Свет Godot и Rust совпал до бита. Миров {worlds}, клеток {}, ответов после действий {}. \
         В среднем {:.2} мкс на клетку карты",
        check.asked,
        check.answers,
        check.spent.as_secs_f64() * 1e6 / check.asked as f64
    );
}
