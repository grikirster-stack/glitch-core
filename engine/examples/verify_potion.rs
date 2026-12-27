//! Повтор игры из tools/potion_reference.gd: котик пьёт зелья, мешает их и бегает зверем. Комнаты
//! записаны так же, как в `verify_play`, и сверка та же, а ещё — зверь в числах и слова о зельях.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("potion");
}
