//! Повтор tools/wings_reference.gd: котик летает на элитрах, пускает ракеты и садится где придётся. Миры
//! записаны так же, как в `verify_phantom`.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    world::{Firework, GameWorld},
};
use std::collections::BTreeMap;

fn main() {
    night::check("wings", wings);
}

/// Крылья и ракеты после кадра, как `_extra` в инструменте.
fn wings(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let mut count = |what: &str, times: usize| {
        *counts.entry(what.into()).or_insert(0) += times as u32;
    };
    let hero = &world.hero;
    let salutes = world
        .fireworks
        .iter()
        .filter_map(|firework| match firework {
            // Ракета вылетает чуть выше лап.
            Firework::Salute { at, .. } => Some(at.offset(0., -6.)),
            Firework::Boost => None,
        });
    let salutes: Vec<_> = salutes
        .map(|at| format!("{} {}", bits(at.x()), bits(at.y())))
        .collect();
    count("Кадров в полёте", usize::from(hero.glide.is_some()));
    count("Крылья раскрыты", usize::from(hero.feats.unfurled));
    count("Крылья сложены", usize::from(hero.feats.folded));
    count("Салютов", salutes.len());
    count("Рывков", world.fireworks.len() - salutes.len());
    let wings = hero
        .glide
        .map_or([0.; 3], |glide| [glide.pitch, glide.speed, glide.boost]);
    let said = world.said.iter().map(String::as_str);
    let said: Vec<_> = said
        .filter(|words| words.starts_with("Фейерверков нет"))
        .collect();
    let mut row = wings
        .map(|part| Variant::from((part * 1e6).round() as i64))
        .to_vec();
    row.extend([
        hero.glide.is_some().into(),
        hero.facing.into(),
        hero.on_ground.into(),
        hero.climbing.into(),
        i64::from(world.bag.count_of(Item::FIREWORK)).into(),
        (world.explored.iter().filter(|&&open| open == 1).count() as i64).into(),
        Variant::String(said.join("\n")),
        Variant::String(salutes.join("\n")),
    ]);
    row
}

/// Число до последнего бита, как `_bits` в инструменте.
fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}
