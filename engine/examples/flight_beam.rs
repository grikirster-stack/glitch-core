//! Проверка пути луча без окна. После имени схемы передаются номера зеркал на пульте.

use mur_glitch_core::flight_beam::{Layout, Panel};
use std::env;

fn main() -> Result<(), &'static str> {
    let mut args = env::args().skip(1);
    let layout = match args.next().as_deref() {
        Some("beam") => Layout::Beam,
        Some("beam_short") => Layout::Short,
        Some("beam_return") => Layout::Return,
        _ => return Err("Укажите схему beam, beam_short или beam_return"),
    };
    let mut panel = Panel::new(layout);
    for arg in args {
        let Ok(mirror @ 1..=4) = arg.parse::<i32>() else {
            return Err("Номер зеркала должен быть от 1 до 4");
        };
        panel.operate(mirror - 1);
    }

    for (x, y) in panel.trace() {
        print!("({x},{y}) ");
    }
    println!();
    println!(
        "{}",
        if panel.operate(4) {
            "Попадание"
        } else {
            "Мимо"
        }
    );
    Ok(())
}
