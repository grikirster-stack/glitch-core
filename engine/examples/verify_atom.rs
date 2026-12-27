//! Сверка атомного взрыва на экране со свежей выгрузкой tools/atom_reference.gd: те же кромки и блоки, и
//! взрыв живёт кадр за кадром. Сходятся фронт волны, гриб, брызги, летящие блоки, искры, дым и звуки.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::{Catalog, Tile},
    math::Vec2,
    mushroom::{Block, Mushroom},
    sound::Sound,
    sparks::Sparks,
    terrain::Biome,
    world::{Flung, Scenery, Shore, STEP},
    worldgen::Cell,
};

const SEED: i64 = 31337;
const LIVES: usize = 305;
const DRAW_EVERY: usize = 7;
const VIEW: (f32, f32) = (640., 360.);

fn point(recording: &mut Recording) -> Vec2 {
    let [x, y] = std::array::from_fn(|_| recording.f32());
    Vec2 { x, y }
}

fn cell(recording: &mut Recording) -> Cell {
    let [x, y] = std::array::from_fn(|_| recording.u16().into());
    Cell { x, y }
}

/// Кромки столбца и номер картинки той, что из земли.
fn column(recording: &mut Recording, looks: &mut Vec<(Cell, usize)>) -> [Option<Shore>; 2] {
    let kinds = recording.u8();
    [1, 2].map(|kind| {
        (kinds & kind != 0).then(|| {
            let (cell, at) = (cell(recording), point(recording));
            let arrives = recording.f64();
            let is_changed = recording.u8() == 1;
            let look = usize::from(recording.u8());
            if kind == 1 {
                looks.push((cell, look));
            }
            Shore {
                cell,
                at,
                arrives,
                is_wet: kind == 2,
                is_changed,
                seed: recording.f64(),
            }
        })
    })
}

fn main() {
    let mut recording = Recording::open();
    recording.slack = 2e-3;
    let catalog = Catalog::new(Biome::Meadow);
    let mut canvas = Canvas::default();
    let mut sparks = Sparks::new(SEED);
    let (mut commands, mut sounds) = (0, 0);
    let cases = recording.u16();
    for case in 0..cases {
        let is_calm = recording.u8() == 1;
        let middle = cell(&mut recording);
        let (radius, depth) = (recording.u16().into(), recording.u16().into());
        let (ear, corner) = (point(&mut recording), point(&mut recording));
        let view = Rect::new(corner.x, corner.y, VIEW.0, VIEW.1);
        let (mut shores, mut profile, mut looks) = (Vec::new(), Vec::new(), Vec::new());
        for _ in 0..recording.u16() {
            let [dry, wet] = column(&mut recording, &mut looks);
            shores.extend(dry.into_iter().chain(wet));
            let is_wet = recording.u8() == 1;
            profile.push(if is_wet { wet } else { dry });
        }
        // Номер картинки летящего блока едет вместо его открытых сторон.
        let count = recording.u16();
        let flung = |_| Flung {
            from: cell(&mut recording),
            to: cell(&mut recording),
            tile: Tile(recording.u8()),
            sides: recording.u8(),
            arrives: recording.f64(),
            seed: recording.f64(),
        };
        let flung = (0..count).map(flung).collect();
        let scenery = Scenery {
            cell: middle,
            radius,
            depth,
            shores,
            profile,
            flung,
            is_open: recording.u8() == 1,
        };
        let mut mushroom = Mushroom::new(&scenery, &catalog, ear, |block| {
            let number = match block {
                Block::Standing(cell) => looks.iter().find(|(at, _)| *at == cell).unwrap().1,
                Block::Flying(flung) => flung.sides.into(),
            };
            recording.images.get(number).cloned()
        });
        let middle = Vec2::new(
            f64::from(middle.x) * 16. + 8.,
            f64::from(middle.y) * 16. + 8.,
        );
        sparks.blast(middle, (f64::from(radius) + 0.5) * 16., true);
        for frame in 0..LIVES {
            sparks.advance(STEP);
            let heard: Vec<_> = mushroom.advance(STEP).collect();
            let what = format!("взрыв {case}, кадр {frame}");
            assert_eq!(usize::from(recording.u8()), heard.len(), "{what}, звуков");
            for cue in heard {
                let sound = [Sound::AtomRumble, Sound::BirdSplash][usize::from(recording.u8())];
                let gap = point(&mut recording).distance_to(cue.at.unwrap());
                assert!(gap < 2e-3, "{what}, звук мимо на {gap}");
                let theirs = (sound, recording.f32(), recording.f32());
                assert_eq!(theirs, (cue.sound, cue.volume, cue.pitch.low), "{what}");
                sounds += 1;
            }
            if frame % DRAW_EVERY == 0 {
                canvas.clear();
                sparks.paint(&mut canvas, &[], None, &[], view);
                if !mushroom.is_over() {
                    mushroom.draw(&mut canvas, view, is_calm);
                }
                commands += recording.check(&canvas, what);
            }
        }
        assert_eq!(
            recording.u8() == 1,
            mushroom.is_over(),
            "взрыв {case} погас"
        );
    }
    recording.finish();
    println!("Godot и Rust совпали. Взрывов {cases}, команд рисования {commands}, звуков {sounds}");
}
