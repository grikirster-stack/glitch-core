//! Кадры Plant._process и Plant._draw_petals из tools/petals_reference.gd.
//! Из Godot берём только вход: время, дерево, урожай, удары и положение наблюдателя.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::Canvas,
    flora::{Flora, Petals},
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::PlantKind::{Apple, Mushroom, Rubber, Sakura, Spruce},
};
use std::collections::BTreeSet;

fn main() {
    let mut recording = Recording::open();
    let flora = Flora::new(&Atlas::new(&[Style::default(); 8]));
    let mut canvas = Canvas::default();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut plant = GameWorld::new(4242, Biome::Meadow, player).plants[0].clone();
    let cases = recording.u16();
    let frames = recording.u16();
    let mut forms = BTreeSet::new();
    let (mut commands, mut peak) = (0, 0);
    for _ in 0..cases {
        let kind = recording.text();
        let form = recording.text();
        let biome = Biome::ALL[usize::from(recording.u8())];
        let number = usize::from(recording.u16());
        plant.kind = [Sakura, Apple, Spruce, Mushroom, Rubber]
            .into_iter()
            .find(|k| k.breed().name == kind)
            .expect("Неизвестный вид дерева");
        plant.dna = i64::from_le_bytes(recording.bytes());
        plant.root = point(&mut recording);
        let mut petals = Petals::new(number);
        let mut drawn = 0;
        for frame in 0..frames {
            let dt = recording.f64();
            let seconds = recording.f64();
            plant.born = recording.f64();
            plant.alive = recording.u8() != 0;
            plant.fruit = recording.u8();
            let hit = recording.u8() != 0;
            let eye = point(&mut recording);
            let visible = recording.u8() != 0;
            if hit {
                petals.shake(&flora, &plant, biome);
            }
            petals.step(&flora, &plant, biome, seconds, eye, dt);
            let at = (&form, biome, number, plant.dna, frame);
            assert_eq!(petals.time(), recording.f64(), "{at:?}, время дерева");
            assert_eq!(petals.sway(), recording.f64(), "{at:?}, сдвиг кроны");
            canvas.clear();
            if visible {
                petals.draw(&mut canvas);
            }
            let count = recording.check(&canvas, at);
            peak = peak.max(count);
            drawn += count;
        }
        // Зелёная яблоня и каучук без ДНК не осыпаются.
        let sheds = plant.dna != 0 || !matches!(form.as_str(), "apple" | "rubber");
        assert_eq!(drawn > 0, sheds, "{form}, ДНК {}", plant.dna);
        forms.insert((form, plant.dna != 0));
        commands += drawn;
    }
    recording.finish();
    assert_eq!(forms.len(), 24, "Обычные деревья и деревья с ДНК");
    assert!(peak > 24, "Не проверена повторная встряска сакуры");
    println!(
        "Лепестки: деревьев {cases}, кадров на дерево {frames}, команд {commands}, в одном кадре до {peak}"
    );
}

fn point(recording: &mut Recording) -> Vec2 {
    Vec2 {
        x: recording.f32(),
        y: recording.f32(),
    }
}
