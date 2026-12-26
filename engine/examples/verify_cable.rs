//! Повтор игры из tools/cable_reference.gd: котик и канатка. Комнаты свои, а сверка та же, что
//! в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("cable");
}
