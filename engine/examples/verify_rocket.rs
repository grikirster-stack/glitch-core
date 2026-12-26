//! Сверка рисунка котолёта с Godot по свежей выгрузке tools/rocket_reference.gd: сборка, отсчёт,
//! взлёт и пар кадр за кадром.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    rocket::{self, Look, Steam},
    world::STEP,
};

const SEED: i64 = 31337;
const DRAW_EVERY: u16 = 7;

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let (mut pictures, mut commands) = (0, 0);
    for number in 0..recording.u16() {
        let mut steam = Steam::new(SEED + i64::from(number));
        let mut time = 0.;
        for frame in 0..recording.u16() {
            time += STEP;
            let [build, countdown, flight] = std::array::from_fn(|_| recording.f64());
            let clock = |value: f64| Some(value).filter(|&value| value >= 0.);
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
    recording.finish();
    println!("Godot и Rust нарисовали одинаково: рисунков {pictures}, команд {commands}");
}
