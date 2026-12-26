//! Сверка рисунка котика и его тени с Godot по свежей выгрузке tools/cat_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    body::Space,
    canvas::Canvas,
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::Catalog,
    math::Vec2,
    shadow,
    terrain::{Biome, HEIGHT, WIDTH},
};

/// По порядку `Avatar.POSE_*`.
const STANCES: [Stance; 7] = [
    Stance::Free,
    Stance::Sled,
    Stance::Board,
    Stance::BoardDown,
    Stance::BoardUp,
    Stance::Grab,
    Stance::Split,
];

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut commands = 0;

    let cats = recording.u16();
    for _ in 0..cats {
        let look = Look(recording.u16());
        let facing = if recording.u8() == 1 { 1 } else { -1 };
        let [walk, breath, speed, hurt, share] = std::array::from_fn(|_| recording.f64());
        let [air, work, crouch, apron] = std::array::from_fn(|_| recording.u8() == 1);
        let (tint, apron_color) = (recording.color(), recording.color());
        let impostor = [None, Some(false), Some(true)][usize::from(recording.u8())];
        let mood = Mood {
            hurt,
            tint: (share > 0.).then_some((tint, share)),
            impostor,
        };
        let outfit = Outfit {
            apron: apron.then_some(apron_color),
            ..match usize::from(recording.u8()) {
                0 => Outfit::default(),
                biome => Outfit::of(Biome::ALL[biome - 1]),
            }
        };
        let pose = Pose {
            facing,
            walk,
            breath,
            speed,
            air,
            work,
            crouch,
            stance: STANCES[usize::from(recording.u8())],
        };
        canvas.clear();
        cat::draw(&mut canvas, look, &pose, &mood, &outfit);
        commands += recording.check(&canvas, (look, pose, mood, outfit));
    }

    let catalog = Catalog::new(Biome::Snow);
    let tiles = recording.bytes::<{ WIDTH * HEIGHT }>();
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let (mut seen, shadows) = (0, recording.u16());
    for _ in 0..shadows {
        let feet = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let grounded = recording.u8() == 1;
        let width = f64::from(recording.f32());
        canvas.clear();
        shadow::draw(&mut canvas, &space, feet, grounded, width);
        let strips = recording.check(&canvas, (feet, grounded, width));
        seen += usize::from(strips > 0);
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Котиков {cats}, команд рисования {commands}, теней {shadows}, из них видно {seen}"
    );
}
