//! Элитры и фейерверк (`HUD.HINT_GLIDE` и соседние строки, `Player._on_item_first_seen`).

pub(in crate::scene) const RECIPE: &str =
    "Новый рецепт: фейерверк (уголь + цветок) - поднимет тебя в небо";

/// Как править в полёте.
pub(in crate::scene) fn steer(has_rocket: bool, touch: bool) -> &'static str {
    match (has_rocket, touch) {
        (true, false) => "F - ракета: вверх! W и S - нос, пробел - сложить",
        (true, true) => "«ракета» - вверх! Джойстик - нос, прыжок - сложить",
        (false, false) => "W - вверх, S - пике, пробел - сложить крылья",
        (false, true) => "Джойстик вверх и вниз - высота, прыжок - сложить крылья",
    }
}

pub(in crate::scene) fn unfurl(touch: bool) -> &'static str {
    if touch {
        "Прыжок в воздухе - раскрыть элитры"
    } else {
        "Пробел в воздухе - раскрыть элитры"
    }
}

/// Что сделает ракета, если котик держит её в лапе.
pub(in crate::scene) fn launch(has_wings: bool, touch: bool) -> &'static str {
    match (has_wings, touch) {
        (true, false) => "F - взлететь на фейерверке",
        (true, true) => "«ракета» - взлететь на фейерверке",
        (false, false) => "F или ПКМ - салют!",
        (false, true) => "«ракета» - салют!",
    }
}

pub(in crate::scene) fn first_wings(touch: bool) -> &'static str {
    if touch {
        "Элитры! В прыжке нажми прыжок ещё раз - полетишь"
    } else {
        "Элитры! В прыжке нажми пробел ещё раз - полетишь. W - вверх, S - пике"
    }
}

pub(in crate::scene) fn first_rocket(has_wings: bool, touch: bool) -> &'static str {
    match (has_wings, touch) {
        (true, false) => "Фейерверк! В полёте на элитрах F - рывок вверх, а с земли - взлёт",
        (true, true) => {
            "Фейерверк! В полёте на элитрах кнопка «ракета» - рывок вверх, а с земли - взлёт"
        }
        (false, false) => "Фейерверк! F - салют. С элитрами он поднимет в небо",
        (false, true) => "Фейерверк! Кнопка «ракета» - салют. С элитрами он поднимет в небо",
    }
}
