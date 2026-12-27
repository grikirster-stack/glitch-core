//! Повтор tools/splash_reference.gd: капли и кляксы «Плюха». Миры записаны так же, как в `verify_phantom`.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{catalog::Item, godot::Variant, paws::Event, world::GameWorld};
use std::{collections::BTreeMap, f64::consts::FRAC_PI_2};

fn main() {
    night::check("splash", splash);
}

/// Капли, кляксы и слова после кадра, как `_extra` в инструменте.
fn splash(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let mut count = |what: &str, times: usize| {
        *counts.entry(what.into()).or_insert(0) += times as u32;
    };
    let numbers = world.splash_numbers();
    let hero = &world.hero;
    count("Кадров птичкой", usize::from(hero.is_bird()));
    count("Ходов капель", numbers[0] as usize);
    count("Ходов клякс", numbers[1] as usize);
    // Свежие кляксы: на ком и на чём.
    for blot in world.blots().filter(|blot| blot.age == 0.0) {
        let place = match (blot.on_ground, blot.angle, blot.size) {
            (true, 0.0, _) => "Клякса на земле",
            (true, FRAC_PI_2, _) => "Клякса на стене",
            (true, ..) => "Клякса на скате",
            (_, _, 0.66) => "Клякса на вещи или постройке",
            _ => "Клякса на котике, коровке или тени",
        };
        count(place, 1);
    }
    let rinsed = |event: &Event| matches!(event, Event::Rinsed { .. });
    let mut words = vec![
        "смыла";
        world
            .paws
            .events
            .iter()
            .filter(|event| rinsed(event))
            .count()
    ];
    for said in &world.said {
        words.extend(said.contains("Плюхни на неё сверху").then_some("плюхни"));
        words.extend(said.contains("Прогони её").then_some("прогони"));
    }
    words.sort_unstable();
    for word in &words {
        count(word, 1);
    }
    vec![
        Variant::PackedFloat64Array(numbers),
        hero.bird.into(),
        hero.reload.into(),
        hero.tuck.into(),
        hero.facing.into(),
        i64::from(world.bag.count_of(Item::BUCKET_WATER)).into(),
        Variant::String(words.join("; ")),
    ]
}
