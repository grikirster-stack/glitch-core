//! Повтор ночи на двоих из tools/mates_reference.gd: котики ходят, копают и отбиваются вместе. Миры записаны
//! так же, как в `verify_phantom`, и сверка та же. Сверх неё — перекличка и удары по своему.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod phantom;

use mur_glitch_core::{godot::Variant, world::GameWorld};
use std::collections::BTreeMap;

fn main() {
    phantom::check("mates", team);
}

/// То же, что `_extra` в инструменте.
fn team(world: &mut GameWorld, omens: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let mut parts = vec![Variant::Float(world.roll_call)];
    let mut words = Vec::new();
    for who in 0..world.players() {
        world.pass_turn(who);
        let (lit, rest) = world.roll_call_clock();
        // Огонёк в игре: 0 — не горит, 1 — красный, 2 — зелёный.
        let lamp = world.lamp().map_or(0, |answered| 1 + i64::from(answered));
        *omens.entry(format!("огонёк {lamp}")).or_insert(0) += 1;
        parts.extend([lit.into(), rest.into(), lamp.into()]);
        let said = world.said.iter().map(|words| {
            let words = words.replace(" G - ", " [G] — ");
            // Друга без имени мы зовём котиком, а в Godot после двоеточия пусто.
            words.replace("Свой: Котик", "Свой: ")
        });
        words.extend(
            said.filter(|words| words.contains("ерекличка") || words.starts_with("Свой: ")),
        );
    }
    world.share_turn();
    words.sort();
    // «Перекличка!» слышат оба, а экран в инструменте один.
    words.dedup();
    parts.push(Variant::String(words.join("\n")));
    parts
}
