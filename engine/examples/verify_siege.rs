//! Повтор последней ночи из tools/siege_reference.gd: котолёт заправляется, а тени и ниндзя бегут его
//! остановить. Миры записаны так же, как в `verify_phantom`, а после каждого кадра сверяются ещё бак,
//! щит, крепость, слова игры и строка «Сейчас».
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{godot::Variant, world::GameWorld};
use std::collections::BTreeMap;

fn main() {
    night::check("siege", siege);
}

/// Кадр у котолёта, как `_extra` в инструменте.
fn siege(world: &mut GameWorld, counts: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let events = std::mem::take(&mut world.voyage.events);
    let said = events.iter().map(|event| event.words(world));
    let said = said.collect::<Vec<_>>().join("\n");
    for event in &events {
        *counts.entry(format!("котолёт: {event:?}")).or_insert(0) += 1;
    }
    let (rocket, siege) = (world.voyage.rocket.as_ref().unwrap(), &world.voyage.siege);
    let mut frame = vec![
        rocket.cell.into(),
        rocket.fuel.into(),
        siege.fuels.into(),
        siege.paused.into(),
        rocket.hp.into(),
        siege.core.into(),
        siege.arcs.into(),
        siege.need.into(),
        siege.foes.into(),
        siege.fort.into(),
        (siege.rank as i64).into(),
        world.clock.time.into(),
        Variant::String(said),
    ];
    if let Some(watch) = world.watch_rocket() {
        *counts.entry(watch.text.into()).or_insert(0) += 1;
        frame.extend([
            watch.text.into(),
            Variant::String(watch.detail),
            watch.have.into(),
            watch.need.into(),
            watch.at.into(),
        ]);
    }
    frame
}
