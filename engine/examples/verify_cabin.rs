//! Повтор tools/cabin_reference.gd: котик ходит по кабине котолёта, трогает вещи, жмёт красную кнопку
//! и улетает в другой край, а из трёх миров — обратно. Миры записаны так же, как в `verify_phantom`, и
//! новый край сверяется целиком, как и прежний.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{
    godot::Variant,
    terrain::Biome,
    world::{Deed, GameWorld},
    worldgen::Cell,
};
use std::collections::BTreeMap;

/// Начало того, что говорит котолёт, как `SAID` и `WORDS` в инструментах.
const WORDS: [&str; 18] = [
    "Последняя ночь!",
    "Заправка ",
    "Последняя волна!",
    "Тени снова бегут",
    "Ремни пристёгнуты",
    "Бак",
    "Трюм пуст",
    "Летим",
    "Отсчёт",
    "Посадка!",
    "Над котолётом",
    "В Снегу",
    "В Грибном",
    "В Городе",
    "В Горах",
    "В Адском",
    "В Ёлочном",
    "В Костяном",
];

fn main() {
    night::check("cabin", cabin);
}

/// Кадр в кабине и рядом с ней, как `_extra` в инструменте.
fn cabin(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let events = std::mem::take(&mut world.voyage.events);
    let words = events.iter().map(|event| event.words(world));
    let said = world.said.iter().cloned().chain(words);
    let is_ours = |words: &String| WORDS.iter().any(|head| words.starts_with(head));
    let said: Vec<_> = said.filter(is_ours).collect();
    for event in &events {
        let name = format!("{event:?}");
        let name = name.split('(').next().unwrap();
        *counts.entry(format!("котолёт: {name}")).or_insert(0) += 1;
    }
    let hint = world.room_words();
    if let Some(hint) = &hint {
        let head: String = hint.chars().take(24).collect();
        *counts.entry(head).or_insert(0) += 1;
    }
    let (hero, voyage) = (&world.hero, &world.voyage);
    let nowhere = Variant::from(Cell { x: -1, y: -1 });
    let rocket = voyage.rocket.as_ref();
    let id = |land: Option<Biome>| land.map_or("", Biome::id);
    let visited: Vec<_> = voyage.visited.iter().map(|land| land.id()).collect();
    // Никуда не показывают: E у дверцы или у сундука рядом. Двери домиков сверяет rooms.
    let enters = world.target(Cell { x: -1, y: -1 });
    let enters = enters.is_some_and(|target| target.deed == Deed::Enter);
    let enters = enters && world.door_words() == "[E] — сесть в котолёт";
    vec![
        world.land.biome.id().into(),
        world.land.seed.into(),
        rocket.map_or(nowhere, |rocket| rocket.cell.into()),
        rocket.map_or(0.0, |rocket| rocket.build).into(),
        rocket.map_or(0.0, |rocket| rocket.fuel).into(),
        id(rocket.and_then(|rocket| rocket.hold?.land())).into(),
        voyage.countdown.unwrap_or(-1.0).into(),
        voyage.flight.unwrap_or(-1.0).into(),
        voyage.flights.into(),
        Variant::String(visited.join(",")),
        id(world.destination()).into(),
        hero.air.into(),
        hero.invuln.into(),
        hero.on_ground.into(),
        hero.facing.into(),
        hero.indoors.into(),
        enters.into(),
        Variant::String(hint.unwrap_or_default()),
        world.clock.time.into(),
        world.clock.day.into(),
        world.clock.seconds.into(),
        Variant::String(said.join("\n")),
    ]
}
