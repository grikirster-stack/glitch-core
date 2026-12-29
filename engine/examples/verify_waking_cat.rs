//! Сверка просыпающегося котика с Godot по свежей выгрузке tools/waking_cat_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    cat::{patch::Embroidery, waking::WakingCat, Look},
};

fn main() {
    let mut recording = Recording::open();
    let (cats, frames) = (recording.u16(), recording.u16());
    let mut canvas = Canvas::default();
    let mut commands = 0;
    for number in 0..cats {
        let look = Look(recording.u16());
        let [light, shine, calm] = recording.bytes();
        let (chest, hat) = (recording.bytes(), recording.bytes());
        let sewn = Embroidery {
            chest: Some(&chest),
            hat: Some(&hat),
            light,
            shine,
        };
        let mut cat = WakingCat::default();
        for frame in 0..frames {
            let (done, seconds) = (recording.f64(), recording.f64());
            cat.step(done, calm == 1, seconds);
            canvas.clear();
            cat.draw(&mut canvas, look, Some(sewn), calm == 1);
            commands += recording.check(&canvas, (number, frame, look, &cat));
        }
    }
    recording.finish();
    println!("Godot и Rust совпали. Котик проснулся {cats} раз, команд рисования {commands}");
}
