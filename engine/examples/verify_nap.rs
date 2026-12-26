//! Сверка рисунка сонного котика и лыжника с Godot по свежей выгрузке tools/nap_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    cat::{Look, Mood, Outfit, Pose},
    catalog::{Catalog, Item},
    math::Vec2,
    nap::{self, Doze},
    skis::{Ride, Stand},
    terrain::Biome,
};

/// Углы повёрнутого рисунка считаются с точностью f32.
const SLACK: f32 = 0.0001;

fn main() {
    let mut recording = Recording::open();
    recording.slack = SLACK;
    let mut canvas = Canvas::default();
    let catalog = Catalog::new(Biome::Snow);
    let (mut commands, mut rides) = (0, 0);
    let count = recording.u16();
    for _ in 0..count {
        let outfit = Outfit::of(Biome::ALL[usize::from(recording.u8())]);
        let look = Look(recording.u16());
        let [right, tired, sleeps, air, on_ground] = std::array::from_fn(|_| recording.u8() == 1);
        let [walk, breath, speed, hurt, lie, roof, sink] = std::array::from_fn(|_| recording.f64());
        let gear = Item(recording.u16()).ski_gear();
        let down = i32::from(recording.u8()) - 1;
        let trick = recording.f64();
        let facing = if right { 1 } else { -1 };
        let stand = Stand {
            gear,
            facing,
            on_ground,
            down,
            roof: if on_ground { roof } else { 0.0 },
            sink: sink.round(),
            trick: (trick > 0.0).then_some(trick),
        };
        let ride = Ride::new(&stand, &catalog);
        rides += usize::from(gear.is_some() && lie == 0.0);
        let pose = Pose {
            facing,
            walk,
            breath,
            speed,
            air,
            work: false,
            crouch: false,
            stance: if lie > 0.0 {
                Default::default()
            } else {
                ride.stance
            },
        };
        let mood = Mood {
            hurt,
            ..Mood::default()
        };
        let doze = Doze { lie, sleeps, tired };
        let on_slope = ride.has_own_shadow() && lie == 0.0;
        let shadow = if on_slope { 0.0 } else { doze.shadow() };
        assert_eq!(shadow, f64::from(recording.f32()), "{doze:?} {stand:?}");
        canvas.clear();
        let drawing = (&pose, &mood, &outfit);
        nap::draw(&mut canvas, Vec2::default(), (&doze, &ride), look, drawing);
        commands += recording.check(&canvas, (doze, stand, look, drawing));
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Котиков {count}, из них едут {rides}, команд рисования {commands}"
    );
}
