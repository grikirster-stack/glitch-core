//! Повтор глубины из tools/wild_reference.gd: дикие черви охотятся, дружат и приходят к ящикам. Миры
//! записаны так же, как в `verify_phantom`, а после каждого кадра сверяются ещё память мира о червях и слова
//! о них.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{godot::Variant, world::GameWorld};
use std::collections::BTreeMap;

fn main() {
    night::check("wild", wild);
}

/// Что мир помнит о червях и что о них сказал, как `_extra` в инструменте.
fn wild(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    for worm in &world.wilds {
        *counts
            .entry(format!("червь: {:?}", worm.doing))
            .or_insert(0) += 1;
    }
    let is_ours = |words: &&String| {
        words.contains("черв") || words.contains("Черв") || words.starts_with("Ням")
    };
    let said: Vec<&str> = world
        .said
        .iter()
        .filter(is_ours)
        .map(|words| &**words)
        .collect();
    vec![
        Variant::PackedFloat64Array(world.den_numbers()),
        Variant::String(said.join("\n")),
    ]
}
