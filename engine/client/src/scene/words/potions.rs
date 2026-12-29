//! Зелья на плашке (`HUD.HINT_POTION`, `HUD.HINT_MOUSE` и соседние строки). Что о них говорит лента
//! — в ядре, engine/src/world/potion/words.rs.
use mur_glitch_core::{catalog::Form, world::blend_name};

/// Что даст зелье, которое в лапе.
pub(in crate::scene) fn drink(form: Form, touch: bool) -> String {
    let gives = match form {
        Form::Bird => "полетишь птичкой",
        Form::Mouse => "побегаешь мышкой",
        Form::Salamander => "лава не будет жечься",
        Form::Penguin => "нырнёшь подо лёд",
        Form::Mole => "почуешь руду сквозь камень",
        Form::Snail => "поползёшь по стенам и потолку",
        Form::Ball => "поскачешь мячиком",
        Form::Squirrel => "полезешь белкой по ёлкам",
        Form::Lizard => "поплывёшь ящеркой сквозь песок",
    };
    if touch {
        format!("Тапни — выпить зелье · {gives}")
    } else {
        format!("ПКМ — выпить зелье: {gives}")
    }
}

/// Кто котик сейчас, что ему делать и сколько секунд осталось.
pub(in crate::scene) fn beast(form: Form, left: f64, touch: bool) -> String {
    let words = match form {
        Form::Bird => "Ты птичка — лети!",
        Form::Mouse => "Ты мышка — беги!",
        Form::Salamander => "Ты саламандра — лава не жжётся!",
        Form::Penguin => "Ты пингвин — под водой воздух не кончается!",
        Form::Mole => "Ты крот — руда видна сквозь камень!",
        Form::Snail => "Ты улитка — ползи в стену и по потолку!",
        Form::Ball if touch => "Ты мячик — скачи! «Прыжок» — выше, вниз — катиться.",
        Form::Ball => "Ты мячик — скачи! Пробел — выше, S — катиться.",
        Form::Squirrel => "Ты белка — «вверх» у ёлки, и полезешь по стволу!",
        Form::Lizard => "Ты ящерица — «вниз» на песке, и нырнёшь в него!",
    };
    format!("{words} Ещё {} с", left.ceil())
}

/// То же о смеси: «Ты мышкопингвин!».
pub(in crate::scene) fn blend(body: Form, head: Form, left: f64) -> String {
    format!("Ты {}! Ещё {} с", blend_name(body, head), left.ceil())
}

/// Ящерица плывёт в песке.
pub(in crate::scene) fn sand(left: f64) -> String {
    format!("Ты в песке: плыви. У поверхности прыгни. {} с", left.ceil())
}

/// Срок вышел, а котиком здесь пока не стать.
pub(in crate::scene) fn stuck(form: Form) -> &'static str {
    match form {
        Form::Salamander => "Зелье кончилось — всплывай из лавы",
        Form::Penguin => "Зелье кончилось — всплывай, воздуха хватит",
        Form::Lizard => "Зелье кончилось — выбирайся из песка!",
        _ => "Котику тут тесно: выберись на простор",
    }
}
