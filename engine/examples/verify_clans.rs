//! Сверка рисунка ниндзя, звёздочек и дыма с Godot по свежей выгрузке tools/clans_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    body::Space,
    canvas::Canvas,
    catalog::Catalog,
    math::Vec2,
    ninja::{self, Clan, Figure, Spell},
    shadow,
    terrain::{Biome, HEIGHT, WIDTH},
};

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let catalog = Catalog::new(Biome::Meadow);
    let tiles = recording.bytes::<{ WIDTH * HEIGHT }>();
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let cats = recording.u16();
    for _ in 0..cats {
        let biome = Biome::ALL[usize::from(recording.u8())];
        let act = recording.u8();
        let [right, on_ground, cracked, hurt] = std::array::from_fn(|_| recording.u8() == 1);
        let at = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let speed = recording.f32().into();
        let [breath, stride, freed] = std::array::from_fn(|_| recording.f64());
        let figure = Figure {
            facing: if right { 1 } else { -1 },
            stride,
            breath,
            speed,
            on_ground,
            aims: act == 1,
            hurt,
            spell: match act {
                2 => Spell::Broken(freed),
                _ => Spell::Holds(if cracked { 1 } else { 2 }),
            },
            hired: None,
        };
        canvas.clear();
        shadow::draw(
            &mut canvas,
            &space,
            at.offset(0., 11.),
            on_ground,
            shadow::CAT,
        );
        canvas.move_to(Vec2::default());
        ninja::draw(&mut canvas, &figure, &Clan::of(biome));
        ninja::eyes(&mut canvas, &figure);
        commands += recording.check(&canvas, (biome, figure));
    }
    let stars = recording.u16();
    for _ in 0..stars {
        let biome = Biome::ALL[usize::from(recording.u8())];
        let [golden, near] = std::array::from_fn(|_| recording.u8() == 1);
        let spin = recording.f64();
        canvas.clear();
        ninja::star(&mut canvas, Clan::of(biome).blade, golden, spin, near);
        commands += recording.check(&canvas, (biome, golden, near, spin));
    }
    let puffs = recording.u16();
    for _ in 0..puffs {
        let share = recording.f64();
        canvas.clear();
        ninja::puff(&mut canvas, share);
        commands += recording.check(&canvas, share);
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Ниндзя {cats}, звёздочек {stars}, облачков {puffs}, команд \
         рисования {commands}"
    );
}
