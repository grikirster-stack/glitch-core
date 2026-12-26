//! Сверка следов и искр с Godot по свежей выгрузке tools/sparks_reference.gd: те же события, и
//! следы живут кадр за кадром.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    math::Vec2,
    sparks::Sparks,
    world::STEP,
    worldgen::Cell,
};

const SEED: i64 = 31337;
const DRAW_EVERY: u16 = 7;
const VIEW: (f32, f32) = (640., 360.);

fn point(recording: &mut Recording) -> Vec2 {
    Vec2 {
        x: recording.f32(),
        y: recording.f32(),
    }
}

fn cell(recording: &mut Recording) -> Cell {
    Cell {
        x: recording.u16().into(),
        y: recording.u16().into(),
    }
}

/// Клетки с пометкой: запечатана ли вентиляция, держится ли купол.
fn places(recording: &mut Recording) -> Vec<(Cell, bool)> {
    let count = recording.u16();
    let place = |_| (cell(recording), recording.u8() == 1);
    (0..count).map(place).collect()
}

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut sparks = Sparks::new(SEED);
    let vents = places(&mut recording);
    let every: Vec<Cell> = vents.iter().map(|&(vent, _)| vent).collect();
    let domes = places(&mut recording).into_iter();
    let domes: Vec<Cell> = domes.filter(|&(_, up)| up).map(|(lamp, _)| lamp).collect();
    let (mut events, mut commands) = (0, 0);
    let frames = recording.u16();
    for frame in 0..frames {
        let dusk = recording.u8() == 1;
        let corner = point(&mut recording);
        let view = Rect::new(corner.x, corner.y, VIEW.0, VIEW.1);
        for _ in 0..recording.u16() {
            events += 1;
            match recording.u8() {
                0 => sparks.chip(cell(&mut recording), recording.color()),
                1 => sparks.ring(point(&mut recording), recording.color()),
                2 => sparks.slash(point(&mut recording)),
                3 => {
                    let (from, to) = (point(&mut recording), point(&mut recording));
                    sparks.bolt(from, to, recording.color());
                }
                4 => sparks.breathe(cell(&mut recording)),
                kind => panic!("что за событие {kind}"),
            }
        }
        let open = vents.iter().filter(|(_, sealed)| !sealed);
        let open = open.map(|&(vent, _)| vent);
        sparks.smoke(dusk.then_some(open), view, STEP);
        sparks.advance(STEP);
        if frame % DRAW_EVERY == 0 {
            canvas.clear();
            sparks.paint(&mut canvas, &every, &domes, view);
            commands += recording.check(&canvas, format!("кадр {frame}"));
        }
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Кадров {frames}, событий {events}, команд рисования {commands}"
    );
}
