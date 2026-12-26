//! Повтор двора с прилавками из tools/stall_reference.gd: очередь, продавец, хозяйство и котик. Сверка та
//! же, что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("stall");
}
