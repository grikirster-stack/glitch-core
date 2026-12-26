//! Сверка рисунка котолёта с Godot по свежей выгрузке tools/rocket_reference.gd: сборка, отсчёт,
//! взлёт и пар кадр за кадром, кабина с приборами и экран полёта.
mod common;

use common::Recording;
use mur_glitch_core::{
    cabin::{Dials, Flash, Interior},
    canvas::Canvas,
    math::Vec2,
    rocket::{self, Look, Steam},
    room::Room,
    space::Space,
    terrain::Biome,
    world::STEP,
    worldgen::Cell,
};

const SEED: i64 = 31337;
const DRAW_EVERY: u16 = 7;
/// Столько кадров после посадки.
const LANDS: u16 = 60;

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let (mut pictures, mut commands) = (0, 0);
    for number in 0..recording.u16() {
        let mut steam = Steam::new(SEED + i64::from(number));
        let mut time = 0.;
        let frames = recording.u16();
        for frame in 0..frames {
            time += STEP;
            if frame == frames - LANDS {
                steam.land();
            }
            let [build, countdown, flight] = std::array::from_fn(|_| recording.f64());
            let look = Look {
                build,
                countdown: clock(countdown),
                flight: clock(flight),
                time,
            };
            steam.step(&look);
            if frame % DRAW_EVERY == number {
                canvas.clear();
                rocket::draw(&mut canvas, &look, &steam);
                commands += recording.check(&canvas, format!("котолёт {number}, кадр {frame}"));
                pictures += 1;
            }
        }
    }
    let (inside, more) = cabins(&mut recording);
    let (flown, last) = flights(&mut recording);
    recording.finish();
    println!(
        "Godot и Rust нарисовали одинаково: котолёт — {pictures} рисунков, кабина — {inside}, полёт — \
         {flown}, команд {}",
        commands + more + last
    );
}

/// Отсчёта, полёта или цели может не быть.
fn clock(value: f64) -> Option<f64> {
    Some(value).filter(|&value| value >= 0.)
}

/// Сколько рисунков сошлось и сколько в них команд.
fn cabins(recording: &mut Recording) -> (u16, usize) {
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let room = Room::cabin(Cell { x: 0, y: 0 });
    let interior = Interior::new(&room);
    let pictures = recording.u16();
    for number in 0..pictures {
        let mut flashes = Vec::new();
        for _ in 0..recording.u8() {
            let (thing, column) = room.things[usize::from(recording.u8())];
            let place = Vec2::new((f64::from(column) + 0.5) * 16., -11.);
            flashes.extend(Flash::new(thing, place));
            for _ in 0..recording.u8() {
                flashes.retain_mut(Flash::step);
            }
        }
        let [time, countdown, flight, fuel] = std::array::from_fn(|_| recording.f64());
        let [night, fuels, here, target, open] = std::array::from_fn(|_| recording.u8());
        let land = |number: u8| Biome::ALL.get(usize::from(number)).copied();
        let dials = Dials {
            time,
            is_night: night == 1,
            countdown: clock(countdown),
            flies: flight >= 0.,
            fuel,
            fuels: fuels == 1,
            here: land(here).unwrap(),
            target: target.checked_sub(1).and_then(land),
            open: std::array::from_fn(|i| open >> i & 1 == 1),
        };
        canvas.clear();
        interior.draw(&mut canvas, &dials, &flashes);
        commands += recording.check(&canvas, format!("кабина {number}: {dials:?}"));
    }
    (pictures, commands)
}

fn flights(recording: &mut Recording) -> (u16, usize) {
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let space = Space::default();
    let pictures = recording.u16();
    for number in 0..pictures {
        let [wide, tall] = std::array::from_fn(|_| recording.f32());
        let time = recording.f64();
        canvas.clear();
        space.draw(&mut canvas, Vec2 { x: wide, y: tall }, time);
        commands += recording.check(&canvas, format!("полёт {number}, секунда {time}"));
    }
    (pictures, commands)
}
