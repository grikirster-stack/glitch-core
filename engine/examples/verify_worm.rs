//! Повтор двора с норами из tools/worm_reference.gd: рейсы, кормушки, ящики и котик, который за червями
//! ухаживает. Сверка та же, что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("worm");
}
