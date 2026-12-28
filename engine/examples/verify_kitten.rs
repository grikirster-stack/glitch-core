//! Повтор tools/kitten_reference.gd: малыш сидит на крыше, едет у котика на спине, ждёт, где его оставили, и
//! убегает домой. Миры записаны так же, как в `verify_rooms`.
#[allow(dead_code)]
#[path = "verify_rooms.rs"]
mod rooms;

use mur_glitch_core::{godot::Variant, world::GameWorld};
use rooms::{folk, night};
use std::collections::BTreeMap;

/// Что игра говорит о малыше.
const WORDS: [&str; 3] = [
    "Мяу-мяу! ",
    " прыгнул к тебе на спину! ",
    " дома! Котят спасено: ",
];

fn main() {
    night::check("kitten", kitten);
}

/// Котёнок, счёт спасённых, жители и слова, как `_extra` в инструменте.
fn kitten(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let kitten = world.kitten.as_ref();
    let numbers = kitten.map_or(Vec::new(), |kitten| kitten.numbers().to_vec());
    if let Some(kitten) = kitten {
        let what = format!("кадров {} {:?}", kitten.name(), kitten.trouble);
        let what = what.split('(').next().unwrap().to_owned();
        *counts.entry(what).or_insert(0) += 1;
    }
    let card = world.world_card().into_iter().map(|(_, words)| words);
    let card = card
        .filter(|words| words.contains(" сидит на крыше — ") || words.contains(" хочет домой — "));
    let card: Vec<_> = card.collect();
    let said = world.said.iter();
    let said = said.filter(|words| WORDS.iter().any(|part| words.contains(part)));
    let said: Vec<_> = said.cloned().collect();
    let game = world.rest.get("game").expect("раздел игры на месте");
    vec![
        Variant::PackedFloat64Array(numbers),
        Variant::String(card.concat()),
        game.int("kittens_saved", 0).into(),
        world.guest_of().map_or(-1, |house| house as i64).into(),
        Variant::String(folk(world)),
        Variant::String(said.join("\n")),
    ]
}
