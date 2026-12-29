//! Слова для лыжника и табло курорта.
use crate::tr::Lang;
use mur_glitch_core::{
    catalog::Item,
    math::round,
    world::{Best, GameWorld, Run},
};

pub(in crate::scene) fn slide(touch: bool) -> &'static str {
    if touch {
        "Катись с горки! Джойстик вниз - тормоз"
    } else {
        "Катись с горки! A и D - толкаться, S - тормоз"
    }
}

/// Первый раз съехал по снежной крыше: «вниз» здесь — тормоз, а не прыжок с уступа.
pub(in crate::scene) fn roof(touch: bool) -> &'static str {
    if touch {
        "Санки едут и по снежной крыше! Джойстик вниз - тормоз, а со свеса - полёт"
    } else {
        "Санки едут и по снежной крыше! S - тормоз, а со свеса - полёт"
    }
}

/// Снаряжение в лапе, а снега под ней нет.
pub(in crate::scene) fn find_snow(gear: Item) -> &'static str {
    match gear {
        Item::SLED => "Санки едут по снегу: найди горку",
        Item::SKIS => "Лыжи едут по снегу: найди горку",
        _ => "Доска едет по снегу: найди горку",
    }
}

pub(in crate::scene) fn launched(gear: Option<Item>, has_wings: bool, touch: bool) -> String {
    let trick = match gear {
        Some(Item::SNOWBOARD) => "Сноуборд крутит сальто! ",
        _ => "",
    };
    let next = match (has_wings, touch) {
        (true, false) => "Пробел в воздухе - раскрыть элитры",
        (true, true) => "Прыжок в воздухе - раскрыть элитры",
        _ => "Садись на склон по ходу - по ровному больно",
    };
    format!("Трамплин! {trick}{next}")
}

pub(in crate::scene) fn eased(tiles: i32) -> String {
    format!("Мягкая посадка на склон, высота в клетках: {tiles}. Вот это прыжок!")
}

pub(in crate::scene) fn best(best: Best) -> String {
    match best {
        Best::Jump(tiles) => format!("Рекорд курорта: прыжок {tiles} м!"),
        Best::Speed(speed) => format!("Рекорд курорта: скорость {speed} км/ч!"),
    }
}

/// Строки табло на языке игрока. Букв в каждой не больше шестнадцати: столько помещается на доске.
pub(in crate::scene) fn jump(lang: Lang, tiles: f64) -> String {
    match round(tiles) {
        0 => lang.text("Прыжок -").into(),
        tiles => lang.fill("Прыжок {n} м", &[("n", &tiles.to_string())]),
    }
}

pub(in crate::scene) fn speed(lang: Lang, speed: i32) -> String {
    match speed {
        0 => lang.text("Скорость -").into(),
        speed => lang.fill("Скорость {n} км/ч", &[("n", &speed.to_string())]),
    }
}

pub(in crate::scene) fn last(lang: Lang, run: Option<Run>) -> String {
    let (key, n) = match run {
        Some(Run::Jump(tiles)) => ("Заезд {n} м", round(tiles)),
        Some(Run::Crash(tiles)) => ("Бум! {n} м", round(tiles)),
        Some(Run::Speed(speed)) => ("Заезд {n} км/ч", speed),
        None => return lang.text("Ждём заезда!").into(),
    };
    lang.fill(key, &[("n", &n.to_string())])
}

/// Плашка табло: рекорды и чьи они.
pub(super) fn status(world: &GameWorld) -> String {
    let records = &world.records;
    let (tiles, jumper) = &records.jump;
    let (speed, racer) = &records.speed;
    match (round(*tiles), *speed) {
        (0, 0) => "Рекордов ещё нет: ждём первый заезд!".into(),
        (tiles, 0) => format!("Прыжок {tiles} м, {jumper}"),
        (0, speed) => format!("Скорость {speed} км/ч, {racer}"),
        (tiles, speed) if jumper == racer => {
            format!("Прыжок {tiles} м, скорость {speed} км/ч: {jumper}")
        }
        (tiles, speed) => format!("Прыжок {tiles} м, {jumper}. Скорость {speed} км/ч, {racer}"),
    }
}
