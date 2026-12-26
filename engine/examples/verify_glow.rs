//! Сверка ореолов света со свежей записью tools/glow_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    catalog::Catalog,
    glow::{fade, glows, SIDE},
    light::{Light, Lights},
    sky::phase,
    terrain::{Biome, WIDTH},
    world::Clock,
    worldgen::World,
};

const WORLDS: usize = 16;
const FRAMES: usize = 60;
const CELLS: usize = 600;
const LAMPS: usize = 60;

fn main() {
    let mut recording = Recording::open();
    let glow = recording.images[0].clone();
    assert_eq!(recording.images.len(), 1, "у ореолов одна картинка");
    for (i, &dot) in glow.pixels.iter().enumerate() {
        let ours = [255, 234, 183, fade(i % SIDE, i / SIDE)];
        assert_eq!(dot, ours, "точка {i} картинки ореола");
    }
    let mut commands = 0;
    for world in 0..WORLDS {
        let biome = Biome::ALL[world % 8];
        let seed = i64::from(u32::from_le_bytes(recording.bytes()));
        let mut land = World::generate(seed, biome);
        let terminals = land.terminals.iter().map(|terminal| terminal.cell);
        let catalog = Catalog::new(biome);
        let mut lights = Lights::new(&catalog, &land.tiles, &land.vents, terminals);
        for _ in 0..CELLS {
            let (x, y, tile) = (recording.u16(), recording.u16(), recording.u8());
            land.tiles[usize::from(y) * WIDTH + usize::from(x)] = tile;
            lights.set_tile(x.into(), y.into(), tile);
        }
        for _ in 0..LAMPS {
            lights.add(Light {
                x: recording.f32(),
                y: recording.f32(),
                radius: recording.f64(),
                power: recording.f64(),
            });
        }
        let tile = |x: i32, y: i32| {
            let inside = (0..WIDTH as i32).contains(&x) && y >= 0;
            let cell = y as usize * WIDTH + x as usize;
            land.tiles
                .get(cell)
                .filter(|_| inside)
                .copied()
                .unwrap_or(0)
        };
        for frame in 0..FRAMES {
            let clock = Clock {
                time: recording.f64(),
                ..Clock::default()
            };
            let [x, y, w, h] = std::array::from_fn(|_| recording.f32());
            let mut canvas = Canvas::default();
            let night = phase(clock.daylight())[2];
            glows(&mut canvas, &lights, tile, night, Rect::new(x, y, w, h));
            // В записи ореол — картинка целиком в той же рамке.
            for draw in &mut canvas.list {
                let Draw::Glow(to, tint) = *draw else {
                    panic!("не ореол: {draw:?}")
                };
                let from = Rect::new(0., 0., SIDE as f32, SIDE as f32);
                let image = glow.clone();
                *draw = Draw::Picture {
                    image,
                    to,
                    from,
                    tint,
                };
            }
            commands += recording.check(&canvas, format!("{seed}, {}, кадр {frame}", biome.id()));
        }
    }
    println!(
        "Ореолы Godot и Rust совпали: кадров {}, ореолов {commands}",
        WORLDS * FRAMES
    );
}
