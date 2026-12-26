//! Повтор игры из tools/ski_reference.gd: санки, лыжи и сноуборд. Комнаты свои, а сверка та же,
//! что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("ski");
}
