//! Повтор tools/rooms_reference.gd: котик обходит домики, лезет по лесенке, трогает вещи, спит на лежанке,
//! покупает товар дня, болтает с хозяевами, сдаёт поручение города и встаёт на крыши. Миры записаны так
//! же, как в `verify_phantom`.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
pub mod night;

use mur_glitch_core::{
    godot::Variant,
    math::Vec2,
    world::{Deed, GameWorld, Plight, Tap},
    worldgen::Cell,
};
use std::collections::BTreeMap;

fn main() {
    night::check("rooms", rooms);
}

/// Кадр в гостях и у двери, как `_extra` в инструменте.
fn rooms(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let hero = &world.hero;
    let inside = hero.indoors;
    let at_door = world.target(Cell { x: -1, y: -1 });
    let at_door = !inside && at_door.is_some_and(|target| target.deed == Deed::Enter);
    let hint = if at_door {
        Some(world.door_words())
    } else {
        world.room_words()
    };
    if let Some((thing, _)) = world.handled {
        *counts.entry(format!("{:?}", thing.kind)).or_insert(0) += 1;
    }
    let number = (world.clock.seconds * 60.0).round() as i64;
    let aside = Vec2::new(
        (number * 37 % 121 - 60) as f64,
        (number * 53 % 101 - 60) as f64,
    );
    let awake = hero.nap.is_none() && (inside || at_door);
    let tap = awake.then(|| world.tap(hero.position + aside, number % 2 == 0));
    let said = world.said.iter().cloned().chain(world.plight.map(words));
    // На улице игра говорит и о том, что сверяют другие системы.
    let is_told = |words: &String| {
        let heads = ["Салют над ратушей", "Секретик! На башне"];
        inside || heads.iter().any(|head| words.starts_with(head))
    };
    let said: Vec<_> = said.filter(is_told).collect();
    if hero.ledge.is_some() {
        *counts.entry("На крыше, кадров".into()).or_insert(0) += 1;
        let hosts = world.villagers.iter();
        let spoken = hosts.filter(|host| {
            host.body
                .speech
                .as_ref()
                .is_some_and(|speech| speech.age < 0.02)
        });
        *counts.entry("Хозяин окликнул".into()).or_insert(0) += spoken.count() as u32;
    }
    let rockets = world.fireworks.iter().filter_map(|firework| {
        let (at, look) = firework.salute()?;
        let at = at.offset(0., -6.);
        Some(format!("{} {} {}", bits(at.x()), bits(at.y()), look?))
    });
    let rockets: Vec<_> = rockets.collect();
    vec![
        world.guest_of().map_or(-1, |house| house as i64).into(),
        Variant::String(hint.unwrap_or_default()),
        i64::from(tap.flatten() == Some(Tap::Use)).into(),
        hero.on_ground.into(),
        hero.climbing.into(),
        hero.facing.into(),
        hero.invuln.into(),
        hero.nap.is_some().into(),
        (world.explored.iter().filter(|&&open| open == 1).count() as i64).into(),
        Variant::String(folk(world)),
        Variant::String(said.join("\n")),
        Variant::String(rockets.join("\n")),
    ]
}

/// Жители Мурграда: где стоят, куда смотрят, чьё имя видно и что они говорят.
pub fn folk(world: &GameWorld) -> String {
    let named = world.named_villager();
    let folk = world.villagers.iter().enumerate().map(|(npc, cat)| {
        let body = &cat.body;
        let speech = body.speech.as_ref();
        let speech = speech.map_or("", |speech| &speech.text);
        format!(
            "{} {} {} {} {} {speech}\n",
            bits(body.at.x()),
            bits(body.at.y()),
            bits(body.stride),
            body.facing,
            u8::from(named == Some(npc)),
        )
    });
    folk.collect()
}

/// Число до последнего бита, как `_bits` в инструменте.
fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}

/// О сне говорит клиент, поэтому сверяем только, о чём речь.
fn words(plight: Plight) -> String {
    format!("сон {}", plight as u8)
}
