//! Сверка рисунка дикого червя с Godot по свежей выгрузке tools/breeds_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    math::Vec2,
    terrain::Biome,
    worm::{self, Breed, Figure, Mouth},
};

/// За столько секунд червь сжимается, уползая.
const SINK: f64 = 1.2;

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let (mut commands, mut rings) = (0, 0);
    let worms = recording.u16();
    for _ in 0..worms {
        let biome = Biome::ALL[usize::from(recording.u8())];
        let [act, hurt, hearts] = std::array::from_fn(|_| recording.u8());
        let clock = recording.f64();
        let mut trail: Vec<Vec2> = (0..recording.u16() + 2)
            .map(|_| Vec2 {
                x: recording.f32(),
                y: recording.f32(),
            })
            .collect();
        let dir = trail.pop().unwrap();
        let head = trail.pop().unwrap();
        let figure = Figure {
            rings: worm::rings(head, &trail),
            dir,
            clock,
            mouth: match act {
                2 => Mouth::Bites,
                5 | 6 => Mouth::Chews,
                _ => Mouth::Shut,
            },
            hurt: hurt == 1,
            shrink: if act == 4 {
                (clock / SINK).clamp(0.0, 1.0)
            } else {
                0.0
            },
            hearts,
        };
        rings += figure.rings.len();
        canvas.clear();
        worm::draw(&mut canvas, &figure, &Breed::of(biome));
        worm::spots(&mut canvas, &figure, &Breed::of(biome));
        commands += recording.check(&canvas, (biome, figure));
    }
    recording.finish();
    println!(
        "Godot и Rust нарисовали одинаково {worms} диких червей: колечек {rings}, команд {commands}"
    );
}
