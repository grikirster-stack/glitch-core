//! Повтор tools/birds_reference.gd: ночные стаи, перо, сачок и котик-птичка. Миры записаны так же, как в
//! `verify_phantom`.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    hero::Plume,
    world::{Flight, GameWorld, Omen},
};
use std::collections::BTreeMap;

fn main() {
    night::check("birds", birds);
}

/// Птицы, перо и слова после кадра, как `_extra` в инструменте.
fn birds(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let mut count = |what: &str, times: usize| {
        *counts.entry(what.into()).or_insert(0) += times as u32;
    };
    let hero = &world.hero;
    let mut flock = vec![world.birds.len() as f64];
    for bird in &world.birds {
        flock.extend(bird.numbers());
        flock.push((bird.rolls() & 0xFF_FFFF) as f64);
        count("Ходов птиц", 1);
        count("В нырке", usize::from(bird.flight == Flight::Swoop));
        count("Заперты", usize::from(bird.numbers()[15] > 0.));
        count("В обход стен", usize::from(bird.numbers()[16] > 0.));
    }
    count("Кадров птичкой", usize::from(hero.is_bird()));
    count("Кадров на пёрышке", usize::from(hero.floats));
    let mut words: Vec<&str> = world.omens.iter().filter_map(news).collect();
    words.extend(hero.feats.plume.map(|plume| match plume {
        Plume::Waved => "взмах",
        Plume::Spent => "погасло",
        Plume::Floats => "пёрышко",
    }));
    let dozen = world.said.iter().any(|words| words.starts_with("Дюжина"));
    words.extend(dozen.then_some("дюжина"));
    // Строку об альбоме говорит клиент, а здесь видна сама запись.
    let known = world.album.has(world.land.biome);
    let told = known
        && counts
            .insert(format!("Альбом {}", world.land.biome.id()), 1)
            .is_none();
    words.extend(told.then_some("альбом"));
    words.sort_unstable();
    vec![
        Variant::PackedFloat64Array(flock),
        hero.bird.into(),
        hero.floats.into(),
        hero.flying.into(),
        hero.facing.into(),
        hero.on_ground.into(),
        hero.climbing.into(),
        hero.gear.is_some().into(),
        i64::from(world.bag.count_of(Item::FEATHER)).into(),
        i64::from(world.bag.count_of(Item::ELYTRA)).into(),
        known.into(),
        Variant::String(words.join("; ")),
    ]
}

fn news(omen: &Omen) -> Option<&'static str> {
    Some(match omen {
        Omen::Flock => "стая",
        Omen::Downed { elytra: true, .. } => "элитры",
        Omen::Downed { teach: true, .. } => "перо, как",
        Omen::Downed { .. } => "перо",
        Omen::Netted { teach: true, .. } => "сачок, как",
        Omen::Netted { .. } => "сачок",
        _ => return None,
    })
}
