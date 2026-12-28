//! Вышитая шапка и одежда героя целиком по tools/atelier_hat_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    dna,
    terrain::Biome,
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
        let [walk, breath, speed, hurt] = std::array::from_fn(|_| recording.f64());
        let [air, work, crouch] = std::array::from_fn(|_| recording.u8() == 1);
        let mood = Mood {
            hurt,
            ..Mood::default()
        };
        let outfit = match usize::from(recording.u8()) {
            0 => Outfit::default(),
            biome => Outfit::of(Biome::ALL[biome - 1]),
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
        let (light, shine) = (recording.u8(), recording.u8());
        let hat = dna::hat_patch(&recording.text());
        let chest = dna::patch(&recording.text());
        let stitch = cat::patch::Embroidery {
            hat: hat.as_ref(),
            chest: chest.as_ref(),
            light,
            shine,
        };
        canvas.clear();
        cat::draw_stitched(&mut canvas, look, &pose, &mood, &outfit, Some(stitch));
        commands += recording.check(&canvas, (look, pose, mood, outfit, hat, light, shine));
    }
    recording.finish();
    assert_eq!(cats, 270);
    println!("Котиков с примеркой шапки {cats}, команд рисования {commands}");
}
