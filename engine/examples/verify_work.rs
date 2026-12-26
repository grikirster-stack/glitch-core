//! Повтор двора из tools/work_reference.gd: работники, копилки и котик. Сверка та же, что в
//! `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("work");
}
