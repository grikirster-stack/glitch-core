//! Мячик, ворота и кольцо на плашке (`HUD.HINT_THROW_BALL`, `HUD.HINT_BALL`, `logic_hint` из
//! scripts/machines/toy_goal.gd и toy_hoop.gd). Кто забил и какой счёт, говорит ядро:
//! engine/src/world/ball/score.rs.
use mur_glitch_core::world::Score;

/// Кольцо хотели повернуть на другую сторону щита.
pub(in crate::scene) const STUCK: &str = "Кольцу некуда повернуться: с той стороны наверху занято";

/// Мячик в лапе. Баскетбольный летит дугой.
pub(in crate::scene) fn throw(is_basket: bool, touch: bool) -> &'static str {
    match (is_basket, touch) {
        (false, false) => "ПКМ — бросить мячик",
        (false, true) => "Тапни — бросить мячик",
        (true, false) => "ПКМ — бросить мяч дугой: целься прямо в кольцо",
        (true, true) => "Тапни — бросить мяч · целься в кольцо",
    }
}

/// Мячик под лапами.
pub(in crate::scene) fn take(is_basket: bool) -> &'static str {
    if is_basket {
        "E - забрать мяч"
    } else {
        "E - забрать мячик"
    }
}

pub(in crate::scene) fn goals(score: &Score) -> String {
    format!("Ворота · забито {}", score.count)
}

pub(in crate::scene) fn hits(score: &Score) -> String {
    format!("Кольцо · попаданий {}", score.count)
}
