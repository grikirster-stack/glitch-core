//! Слова о зарядах (`Dynamite`, `Blast.refusal_pack` и `Player._land`).
use mur_glitch_core::{
    math::ceil,
    world::{Charge, GameWorld, Haven},
};

pub(in crate::scene) const SNUFFED: &str = "Фитиль потушен";
/// Горящий заряд в лапы не даётся.
pub(in crate::scene) const BURNS: &str = "Фитиль горит: сначала потуши его, E";

pub(in crate::scene) fn status(charge: &Charge) -> String {
    if charge.burns() {
        format!("Фитиль горит: {} с", ceil(charge.fuse))
    } else {
        format!("Взрыв через {} с. Фитиль зажжёт и луч", charge.full())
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

/// Фитиль загорелся. От атомной бомбы далеко не отбежишь, поэтому она говорит, докуда достанет.
pub(in crate::scene) fn lit(charge: &Charge) -> String {
    let seconds = charge.full();
    if charge.is_atomic() {
        let wide = charge.radius * 2 + 1;
        format!("Осторожно: волна до {wide} клеток. Взрыв через {seconds} с")
    } else {
        format!("Фитиль горит! Отбеги: взрыв через {seconds} с")
    }
}

/// То же под редактором: отбегать там некому.
pub(in crate::scene) fn burning(charge: &Charge) -> String {
    if charge.is_atomic() {
        lit(charge)
    } else {
        format!("Фитиль горит! Взрыв через {} с", charge.full())
    }
}

pub(in crate::scene) fn refusal(world: &GameWorld, haven: Haven) -> String {
    match haven {
        Haven::Homes => "Здесь взрывать нельзя: рядом дома котиков".into(),
        Haven::Tree => "У Большого дерева взрывать нельзя: это дом".into(),
        Haven::Farm(uid) if !world.nick_by(uid).is_empty() => {
            let name = world.nick_by(uid);
            format!("Рядом постройки котика {name}: здесь взрывать нельзя.")
        }
        Haven::Farm(_) | Haven::Yard => "Рядом чужие постройки: здесь взрывать нельзя".into(),
    }
}

pub(in crate::scene) fn cushioned(tiles: i32) -> String {
    format!("Взрывная волна опустила мягко, высота в клетках: {tiles}. И ни царапинки!")
}
