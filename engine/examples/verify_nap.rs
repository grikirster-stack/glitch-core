//! Сверка рисунка сонного котика с Godot по свежей выгрузке tools/nap_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    cat::{Look, Mood, Outfit, Pose},
    math::Vec2,
    nap::{self, Doze},
    terrain::Biome,
};

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let count = recording.u16();
    for _ in 0..count {
        let outfit = Outfit::of(Biome::ALL[usize::from(recording.u8())]);
        let look = Look(recording.u16());
        let [right, tired, lies, sleeps] = std::array::from_fn(|_| recording.u8() == 1);
        let [walk, breath, speed, hurt] = std::array::from_fn(|_| recording.f64());
        let pose = Pose {
            facing: if right { 1 } else { -1 },
            walk,
            breath,
            speed,
            air: false,
            work: false,
            crouch: false,
        };
        let mood = Mood {
            hurt,
            ..Mood::default()
        };
        let doze = Doze {
            lie: if lies { 1.0 } else { 0.0 },
            sleeps,
            tired,
        };
        assert_eq!(doze.shadow(), f64::from(recording.f32()), "{doze:?}");
        canvas.clear();
        let drawing = (&pose, &mood, &outfit);
        nap::draw(&mut canvas, Vec2::default(), &doze, look, drawing);
        commands += recording.check(&canvas, (doze, look, drawing));
    }
    recording.finish();
    println!("Godot и Rust совпали. Котиков {count}, команд рисования {commands}");
}
