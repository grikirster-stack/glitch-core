//! Сверка следов и искр с Godot по свежей выгрузке tools/sparks_reference.gd: те же события, и
//! следы живут кадр за кадром. Поверх — Радужное ядро, его столб, кот и след за ним. Отдельно — склянка в
//! полёте и мячики всех цветов.
mod common;

use common::Recording;
use mur_glitch_core::{
    ball::{self, Skin},
    canvas::{Canvas, Rect},
    catalog::{
        balance::{CAT_TRAIL_LIFE, CAT_TRAIL_POINTS},
        Catalog, Form,
    },
    flask,
    hero::Voice,
    math::Vec2,
    rainbow,
    sparks::{Beacon, Sparks},
    terrain::Biome,
    world::STEP,
    worldgen::Cell,
};
use std::collections::VecDeque;

const SEED: i64 = 31337;
const DRAW_EVERY: u16 = 7;
const VIEW: (f32, f32) = (640., 360.);
/// Что в склянке: вода, а за ней зелья по порядку `Brew.FLASK_POTIONS`.
const LIQUIDS: [Option<Form>; 9] = [
    None,
    Some(Form::Mouse),
    Some(Form::Salamander),
    Some(Form::Penguin),
    Some(Form::Mole),
    Some(Form::Snail),
    Some(Form::Ball),
    Some(Form::Squirrel),
    Some(Form::Lizard),
];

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
    recording.slack = 1e-3;
    let mut canvas = Canvas::default();
    let mut sparks = Sparks::new(SEED);
    let catalog = Catalog::new(Biome::Meadow);
    let vents = places(&mut recording);
    let every: Vec<Cell> = vents.iter().map(|&(vent, _)| vent).collect();
    let domes = places(&mut recording).into_iter();
    let domes: Vec<Cell> = domes.filter(|&(_, up)| up).map(|(lamp, _)| lamp).collect();
    let (mut events, mut commands) = (0, 0);
    let core = cell(&mut recording);
    let mut trail: VecDeque<(Vec2, f64)> = VecDeque::new();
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
                5 => sparks.blast(point(&mut recording), recording.f32().into(), false),
                6 => {
                    let (at, color) = (point(&mut recording), recording.color());
                    sparks.burst(at, color, point(&mut recording));
                }
                kind @ (7 | 8) => {
                    let at = point(&mut recording);
                    let facing = if recording.u8() == 1 { 1 } else { -1 };
                    let voice = match kind {
                        7 => Voice::Roar,
                        _ if recording.u8() == 1 => Voice::Ice,
                        _ => Voice::Fire,
                    };
                    sparks.shout(at, facing, voice);
                }
                kind => panic!("что за событие {kind}"),
            }
        }
        let beacon = Beacon {
            cell: core,
            arcs: recording.u8(),
            calls: recording.u8() == 1,
            time: recording.f64(),
        };
        if recording.u8() == 1 {
            trail.push_back((point(&mut recording), 0.));
        }
        if trail.len() > CAT_TRAIL_POINTS as usize {
            trail.pop_front();
        }
        trail.iter_mut().for_each(|(_, age)| *age += STEP);
        trail.retain(|&(_, age)| age < CAT_TRAIL_LIFE);
        let open = vents.iter().filter(|(_, sealed)| !sealed);
        let open = open.map(|&(vent, _)| vent);
        sparks.smoke(dusk.then_some(open), view, STEP);
        sparks.advance(STEP);
        if frame % DRAW_EVERY == 0 {
            canvas.clear();
            sparks.paint(&mut canvas, &every, Some(beacon), &domes, view);
            rainbow::trail(&mut canvas, trail.iter().copied());
            let facing = if frame % 90 < 40 { 1 } else { -1 };
            rainbow::cat(&mut canvas, facing, f64::from(frame) / 60.);
            commands += recording.check(&canvas, format!("кадр {frame}"));
            canvas.clear();
            let liquid = LIQUIDS[usize::from(frame) % LIQUIDS.len()];
            let liquid = flask::liquid(&catalog, liquid);
            flask::draw(&mut canvas, Vec2::default(), f64::from(frame) * 0.2, liquid);
            commands += recording.check(&canvas, format!("склянка, кадр {frame}"));
            canvas.clear();
            let skin = match u8::try_from(frame / DRAW_EVERY) {
                Ok(paint) => Skin::Patch(paint & 15, paint >> 4),
                Err(_) => Skin::Basket,
            };
            ball::draw(&mut canvas, Vec2::default(), f64::from(frame) * 0.2, skin);
            commands += recording.check(&canvas, format!("мячик, кадр {frame}"));
        }
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Кадров {frames}, событий {events}, команд рисования {commands}"
    );
}
