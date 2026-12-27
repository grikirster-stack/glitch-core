//! Слова о зарядах (`Dynamite`, `Blast.refusal_pack` и `Player._land`).
use mur_glitch_core::{
    catalog::balance::DYNAMITE_FUSE,
    math::ceil,
    world::{Charge, Haven},
};

pub(in crate::scene) const SNUFFED: &str = "Фитиль потушен";
/// Горящий заряд в лапы не даётся.
pub(in crate::scene) const BURNS: &str = "Фитиль горит: сначала потуши его, E";

pub(in crate::scene) fn status(charge: &Charge) -> String {
    if charge.burns() {
        format!("Фитиль горит: {} с", ceil(charge.fuse))
    } else {
        format!("Взрыв через {DYNAMITE_FUSE} с. Фитиль зажжёт и луч")
    }
}

pub(in crate::scene) fn deed(charge: &Charge) -> &'static str {
    if charge.burns() {
        "потушить"
    } else {
        "поджечь"
    }
}

/// Заряд поставили. `near` — клавиша E до него достаёт.
pub(in crate::scene) fn placed(near: bool) -> &'static str {
    if near {
        "Заряд стоит. E - поджечь фитиль, потом отбеги"
    } else {
        "Заряд стоит. Подойди: E - поджечь фитиль, потом отбеги"
    }
}

pub(in crate::scene) fn lit() -> String {
    format!("Фитиль горит! Отбеги: взрыв через {DYNAMITE_FUSE} с")
}

/// Под редактором отбегать некому.
pub(in crate::scene) fn burning() -> String {
    format!("Фитиль горит! Взрыв через {DYNAMITE_FUSE} с")
}

pub(in crate::scene) fn refusal(haven: Haven) -> &'static str {
    match haven {
        Haven::Homes => "Здесь взрывать нельзя: рядом дома котиков",
        Haven::Tree => "У Большого дерева взрывать нельзя: это дом",
    }
}

pub(in crate::scene) fn cushioned(tiles: i32) -> String {
    format!("Взрывная волна опустила мягко, высота в клетках: {tiles}. И ни царапинки!")
}
