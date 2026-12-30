//! Слова о Радужном ядре: какая дуга следующая и чем её зажечь, сколько держать сигнал, где кот.
use mur_glitch_core::{
    catalog::balance::{CAT_RECHARGE, RELAY_TIME},
    world::{GameWorld, RainbowEvent, ARCS},
};

/// Дуги по номерам [`ARCS`]: имя, чем зажечь коротко и целой фразой.
const NAMES: [(&str, &str, &str); ARCS.len()] = [
    (
        "Красная",
        "луч горелки с углём",
        "поставь рядом горелку, загрузи уголь и направь луч в ядро",
    ),
    (
        "Зелёная",
        "луч горелки с медной рудой",
        "загрузи в горелку медную руду и направь луч в ядро",
    ),
    (
        "Синяя",
        "луч горелки с кристаллом",
        "загрузи в горелку кристалл и направь луч в ядро. Кристаллы копают в глубине",
    ),
    (
        "Жёлтая",
        "смешай красный и зелёный",
        "посвети в ядро двумя горелками сразу: с углём и с медной рудой",
    ),
    (
        "Голубая",
        "смешай зелёный и синий",
        "посвети в ядро двумя горелками сразу: с медной рудой и с кристаллом",
    ),
    (
        "Пурпурная",
        "смешай красный и синий",
        "посвети в ядро двумя горелками сразу: с углём и с кристаллом",
    ),
];

/// Сигнал только что запустили.
pub(in crate::scene) const HOLD_ON: &str = "Тени идут. Держись у ядра!";

/// Первая строка плашки у ядра. Пока семёрка отвечает, её слушают.
pub(super) fn status(world: &GameWorld) -> String {
    let rainbow = &world.rainbow;
    match (rainbow.hold, rainbow.next_arc()) {
        (Some(_), _) => "Отсчёт идёт: держись у ядра".into(),
        _ if rainbow.concert.is_some() => "Тс-с… слушай!".into(),
        (None, Some(arc)) => {
            let (name, how, _) = NAMES[arc];
            format!("{name} дуга: {how}")
        }
        (None, None) => "Радужное ядро: горят все дуги".into(),
    }
}

/// Что сделает E у ядра. Пока идёт отсчёт — ничего.
pub(super) fn deed(world: &GameWorld) -> Option<&'static str> {
    let rainbow = &world.rainbow;
    match (rainbow.hold, rainbow.next_arc()) {
        (Some(_), _) => None,
        (None, Some(_)) => Some("что делать"),
        (None, None) => Some("держать 3 с, запустить сигнал"),
    }
}

/// E у ядра, которому не хватает дуг.
pub(super) fn help(world: &GameWorld) -> String {
    let rainbow = &world.rainbow;
    let Some(arc) = rainbow.next_arc() else {
        return String::new();
    };
    let (name, _, how) = NAMES[arc];
    let (lit, all) = (rainbow.lit(), ARCS.len());
    let keeps = if lit == 0 {
        " Зажжённая дуга не гаснет."
    } else {
        ""
    };
    let name = name.to_lowercase();
    format!("Дуг {lit} из {all}. Дальше {name}: {how}.{keeps}")
}

pub(in crate::scene) fn event(event: RainbowEvent) -> String {
    match event {
        RainbowEvent::Lit(color, count) => {
            let arc = ARCS.iter().position(|&known| known == color);
            let name = arc.map_or("", |arc| NAMES[arc].0);
            format!("{name} дуга зажглась: {count} из {}", ARCS.len())
        }
        RainbowEvent::Launched => format!("Ядро запущено! Держись {RELAY_TIME:.0} секунд"),
        RainbowEvent::Left(seconds) => format!("Сигнал: осталось {seconds} с"),
        RainbowEvent::Sent(1) => "Сигнал ушёл к звёздам! База остаётся".into(),
        RainbowEvent::Sent(_) => "Ещё один сигнал! Он снова ушёл к звёздам".into(),
        RainbowEvent::CatOut => "Радужный кот вышел из ядра".into(),
        RainbowEvent::CatHome => {
            format!("Кот в ядре. Ему нужен луч: {CAT_RECHARGE:.0} с")
        }
        RainbowEvent::CatReady => "Кот заряжен. Ждёт ночь".into(),
    }
}

/// Сколько ещё держать сигнал.
pub(in crate::scene) fn countdown(left: f64) -> String {
    let left = left.max(0.).ceil() as i32;
    format!("Держись у ядра {}:{:02}", left / 60, left % 60)
}
