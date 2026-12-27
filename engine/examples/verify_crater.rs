//! Сверка атомных взрывов со свежей выгрузкой tools/crater_reference.gd: воронка до клетки, вода, сваленные
//! растения, коровки в прыжке, рыба и бросок котика. После каждого взрыва мир живёт ещё полсекунды.
#[path = "common/world.rs"]
mod look;

use look::{compare, compare_save, critters, describe, graves, numbers, player, settle, tree, waters};
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    world::GameWorld,
    worldgen::Cell,
};
use std::time::{Duration, Instant};

const AFTER: usize = 30;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/crater.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/crater_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let worlds = dump.list("worlds");
    let (mut failures, mut blasts) = (0, 0);
    let (mut spent, mut longest) = (Duration::ZERO, Duration::ZERO);
    let mut sum = [0_i64; 19];
    for (number, case) in worlds.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        let mut wrong = 0;
        for (i, blast) in case.list("blasts").iter().enumerate() {
            let &Variant::Vector2i([x, y]) = blast.get("cell").unwrap() else {
                panic!("нет клетки взрыва");
            };
            let &Variant::Vector2([hero_x, hero_y]) = blast.get("hero").unwrap() else {
                panic!("нет места героя");
            };
            let radius = blast.int("radius", 0) as i32;
            let biome = world.land.biome.id();
            let title = format!("Мир {number}, {biome}, взрыв {i} в {x} {y}, волна {radius}");
            world.hero.position = Vec2 {
                x: hero_x,
                y: hero_y,
            };
            world.hero.velocity = Vec2::default();
            let start = Instant::now();
            let tally = world.detonate(Cell { x, y }, radius, 0).numbers();
            let took = start.elapsed();
            (spent, longest) = (spent + took, longest.max(took));
            blasts += 1;
            let Some(Variant::PackedInt32Array(godot)) = blast.get("tally") else {
                panic!("нет чисел взрыва");
            };
            if godot[..] != tally {
                wrong += 1;
                eprintln!("{title}, числа\n  Godot {godot:?}\n  Rust  {tally:?}");
            }
            for (sum, one) in sum.iter_mut().zip(tally) {
                *sum += i64::from(one);
            }
            let toss = [world.hero.velocity.x(), world.hero.velocity.y()];
            if numbers(blast, "toss") != toss {
                wrong += 1;
                eprintln!("{title}, бросок {:?} и {toss:?}", numbers(blast, "toss"));
            }
            wrong += compare(&title, blast, ground(&world));
            if wrong > 0 {
                break;
            }
            let mut tosses = numbers(blast, "tosses").as_chunks().0.iter();
            for _ in 0..AFTER {
                let lying = world.drops.list.len();
                world.step();
                let fresh = world.drops.list.iter_mut().skip(lying);
                let fresh = fresh.filter(|drop| drop.delay > 0.3);
                fresh.for_each(|drop| settle(drop, tosses.next()));
            }
            wrong += tosses.count();
            let when = format!("{title}, потом");
            wrong += compare(&when, blast.get("after").unwrap(), ground(&world));
            if wrong > 0 {
                break;
            }
        }
        if wrong == 0 {
            let title = format!("Мир {number}, прожит");
            wrong += compare_save(&title, tree(case, "lived"), &world, true);
        }
        failures += wrong;
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Воронки сошлись: миров {}, взрывов {blasts}, в среднем {:.1?}, самый долгий {longest:.1?}",
        worlds.len(),
        spent / blasts
    );
    println!("Числа взрывов вместе: {sum:?}");
}

/// То же, что `_ground` в инструменте.
fn ground(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let mut parts = describe(world);
    parts.retain(|(part, _)| {
        matches!(
            *part,
            "tiles" | "fluid" | "lava" | "explored" | "walls" | "buildings" | "plants" | "loot"
        )
    });
    parts.extend([
        ("graves", graves(world)),
        ("waters", waters(world)),
        ("critters", critters(world)),
    ]);
    parts
}
