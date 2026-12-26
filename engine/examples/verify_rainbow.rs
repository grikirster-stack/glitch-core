//! Повтор игры из tools/rainbow_reference.gd: Радужное ядро, сигнал и кот. Комнаты свои, а сверка
//! та же, что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("rainbow");
}
