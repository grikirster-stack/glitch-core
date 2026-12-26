//! Сверка салюта со свежей записью tools/firework_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{canvas::Canvas, firework::Fireworks, math::Vec2, world::STEP};

const SHOWS: usize = 24;
const FRAMES: usize = 150;

fn main() {
    let mut recording = Recording::open();
    let mut commands = 0;
    for show in 0..SHOWS {
        let mut fireworks = Fireworks::new(show as i64);
        for frame in 0..FRAMES {
            let event = recording.u8();
            let [x, y, right, down] = std::array::from_fn(|_| recording.f32());
            let (at, ahead) = (Vec2 { x, y }, Vec2 { x: right, y: down });
            let seed = recording.u8().into();
            match event {
                1 => fireworks.launch(at, seed),
                2 => fireworks.burst(at, seed),
                3 => fireworks.trail(at, ahead),
                _ => {}
            }
            fireworks.step(STEP);
            let mut canvas = Canvas::default();
            fireworks.draw(&mut canvas);
            commands += recording.check(&canvas, format!("показ {show}, кадр {frame}"));
        }
    }
    recording.finish();
    println!(
        "Салют Godot и Rust совпал: кадров {}, команд рисования {commands}",
        SHOWS * FRAMES
    );
}
