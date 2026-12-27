//! Повтор двора с доской хозяйства из tools/farm_board_reference.gd: учёба, праздники двора и сама доска.
//! Сверка та же, что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("farm_board");
}
