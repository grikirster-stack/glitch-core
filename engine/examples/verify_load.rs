//! Сверка открытия миров из файлов игры со свежей выгрузкой tools/load_reference.gd.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{
    cell, compare, compare_save, compare_trees, describe, differ, meet_ninjas, meet_wilds, numbers,
    player, relive, settle, sower, trace, tree,
};
use mur_glitch_core::{
    catalog::{Item, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::WIDTH,
    world::GameWorld,
    worldgen::{Cell, PlantKind},
};
use std::time::{Duration, Instant};

/// Столько миров в конце выгрузки записали прошлые релизы.
const RELEASES: usize = 2;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/load.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/load_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.list("worlds");
    let mut failures = fresh(dump.list("fresh")) + breeds(dump.list("kinds"));
    let grown = dawns(dump.list("dawns"));
    failures += grown.0;
    let (mut opened, mut lived) = (Duration::ZERO, Duration::ZERO);
    let (mut buildings, mut steps) = (0, 0);
    let mut heard = sounds::Heard::default();
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let start = Instant::now();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        opened += start.elapsed();
        buildings += world.buildings.len();
        let title = format!("Мир {number}, {}", world.land.biome.id());
        let whole = number + RELEASES < cases.len();
        let when = format!("{title}, открыт");
        failures += compare(&when, case, describe(&world));
        failures += grove(&title, case, &mut world);
        let Some(Variant::PackedFloat32Array(ripe)) = case.get("ripe") else {
            panic!("в выгрузке нет плодов");
        };
        for (plant, &ripe) in world.plants.iter_mut().zip(ripe) {
            plant.ripe = ripe;
        }
        failures += compare_save(&when, tree(case, "save"), &world, whole);
        world.sower = sower(case);
        for (second, expected) in case.list("life").iter().enumerate() {
            for action in expected.list("actions") {
                act(&mut world, action.as_array().unwrap());
            }
            let mut frames = Vec::new();
            let Some(Variant::PackedFloat64Array(tosses)) = expected.get("tosses") else {
                panic!("в выгрузке нет выпавших вещей");
            };
            let mut tosses = tosses.as_chunks().0.iter();
            for frame in 0..60 {
                let lying = world.drops.list.len();
                let start = Instant::now();
                world.step();
                lived += start.elapsed();
                if let Some(wrong) = heard.listen(&world.ear, expected, frame) {
                    failures += 1;
                    eprintln!("{title}, секунда {}, кадр {frame}, {wrong}", second + 1);
                }
                // Раздатчик бросает вещь всегда одинаково, она ждёт меньше остальных.
                let fresh = world.drops.list.iter_mut().skip(lying);
                let fresh = fresh.filter(|drop| drop.delay > 0.3);
                fresh.for_each(|drop| settle(drop, tosses.next()));
                frames.extend(trace(&world));
            }
            failures += tosses.count();
            steps += 60;
            let when = format!("{title}, секунда {}", second + 1);
            let mut parts = relive(&world);
            parts.insert(0, ("trace", Variant::PackedInt32Array(frames)));
            failures += compare(&when, expected, parts);
            let mut ninjas = numbers(expected, "ninjas");
            failures += usize::from(!meet_ninjas(&when, &world, &mut ninjas));
            let mut wilds = numbers(expected, "wilds");
            failures += usize::from(!meet_wilds(&when, &mut world, &mut wilds));
        }
        let when = format!("{title}, прожит");
        failures += compare_save(&when, tree(case, "lived"), &world, whole);
        for (place, godot) in lit(case) {
            let rust = world.lights.at(place.x, place.y);
            if godot.to_bits() != rust.to_bits() {
                failures += 1;
                eprintln!("{title}, свет в {}: {godot} и {rust}", cell(place));
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Godot и Rust открыли одинаково {} миров, построек {buildings}, в среднем {:.0?} на мир",
        cases.len(),
        opened / cases.len() as u32
    );
    println!(
        "и прожили в них одинаково {steps} шагов, в среднем {:.0?} на шаг, звуков {} {:?}, \
         вентиляции гудели {} шагов",
        lived / steps,
        heard.total(),
        heard.counts(),
        heard.hums()
    );
    println!(
        "Рассветы вернули столько же: всходов {}, руды {}",
        grown.1, grown.2
    );
}

/// Рассветы подряд, `_dawns` в инструменте. Расхождений, всходов и клеток руды.
fn dawns(cases: &[Variant]) -> (usize, usize, usize) {
    let ores = [
        Tile::COAL_ORE,
        Tile::COPPER_ORE,
        Tile::IRON_ORE,
        Tile::CRYSTAL_ORE,
        Tile::SULFUR_ORE,
    ];
    let ore = |world: &GameWorld| {
        let tiles = world.cells.tiles().iter();
        tiles.filter(|&&tile| ores.contains(&Tile(tile))).count()
    };
    let (mut failures, mut sprouts, mut veins) = (0, 0, 0);
    for case in cases {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        let (plants, rich) = (world.plants.len(), ore(&world));
        for (day, expected) in case.list("days").iter().enumerate() {
            let Some(&Variant::Vector2([x, y])) = expected.get("hero") else {
                panic!("места героя нет");
            };
            world.hero.position = Vec2 { x, y };
            world.clock.time = 0.0399;
            for _ in 0..160 {
                world.step();
            }
            let mut parts = relive(&world);
            parts.retain(|(part, _)| matches!(*part, "tiles" | "plants"));
            let when = format!("{}, рассвет {}", world.land.biome.id(), day + 1);
            failures += compare(&when, expected, parts);
        }
        sprouts += world.plants.len() - plants;
        veins += ore(&world) - rich;
    }
    (failures, sprouts, veins)
}

/// Числа видов растений, `_kinds` в инструменте.
fn breeds(rows: &[Variant]) -> usize {
    use PlantKind::*;
    let kinds = [
        Sakura, Apple, Bush, Palm, Spruce, Mushroom, Rubber, Wheat, Nest, Cow, Boletus,
    ];
    assert_eq!(rows.len(), kinds.len(), "видов растений");
    let line = |kind: PlantKind| -> Variant {
        let breed = kind.breed();
        let wood = breed.wood.iter();
        let wood = wood.map(|&(item, count)| Variant::from_iter([u32::from(item.0), count]));
        let line: Vec<Variant> = vec![
            breed.name.into(),
            breed.fruit.0.into(),
            breed.full.into(),
            breed.ripens.into(),
            breed.grows.into(),
            breed.chop.into(),
            breed.seed.0.into(),
            breed.spare.into(),
            wood.collect(),
            kind.is_tree().into(),
            kind.is_fixed().into(),
            kind.takes_dna().into(),
        ];
        line.into()
    };
    let wrong = rows.iter().zip(kinds).filter(|(row, kind)| {
        let same = **row == line(*kind);
        if !same {
            eprintln!("{kind:?}\n  Godot {row:?}\n  Rust  {:?}", line(*kind));
        }
        !same
    });
    wrong.count()
}

/// Какое растение под лапой, какое ближе к котику и прорастёт ли семечко.
fn grove(title: &str, case: &Variant, world: &mut GameWorld) -> usize {
    let (Some(Variant::PackedFloat64Array(aims)), Some(Variant::PackedInt32Array(beds))) =
        (case.get("aims"), case.get("beds"))
    else {
        panic!("в выгрузке нет растений");
    };
    let number = |plant: Option<usize>| plant.map_or(-1.0, |plant| plant as f64);
    let mut wrong = 0;
    let hero = world.hero.position;
    for &[x, y, aimed, near] in aims.as_chunks().0 {
        let at = Vec2::new(x, y);
        world.hero.position = at;
        let rust = [world.plant_at(at), world.plant_near()].map(number);
        if rust != [aimed, near] {
            wrong += 1;
            eprintln!("{title}, растения у {x} {y}: {aimed} {near} и {rust:?}");
        }
    }
    world.hero.position = hero;
    for &[item, x, y, refusal] in beds.as_chunks().0 {
        let kind = PlantKind::from_seed(Item(item as u16)).expect("это семечко");
        let rust = world.can_sow(kind, Cell { x, y });
        if rust.map_or_else(|why| why as i32 + 1, |()| 0) != refusal {
            wrong += 1;
            eprintln!("{title}, {kind:?} в {x} {y}: отказ {refusal} и {rust:?}");
        }
    }
    wrong
}

/// Новая игра в ядре — тот же мир, что игра записала сразу после генерации.
fn fresh(files: &[Variant]) -> usize {
    let same = |file: &Variant| {
        let save = LegacySave::read(file.as_bytes().unwrap()).expect("файл читается");
        let (tree, player) = (save.data.clone(), player(file));
        let saved = GameWorld::open(save, player).expect("мир открывается");
        let (seed, biome) = (saved.land.seed, saved.land.biome);
        let mut new = GameWorld::new(seed, biome, player);
        // Экран игры уже глянул, чему учить: защёлка шагов помощи (`HUD._note_guide_facts`).
        new.note_guide(false);
        let parts = describe(&new).into_iter().zip(describe(&saved));
        // Героя новой игре задаёт её начало, а не генератор.
        let parts = parts.filter(|((part, _), _)| *part != "hero");
        let wrong = parts.filter(|(new, saved)| new != saved);
        let wrong = wrong.inspect(|((part, new), (_, saved))| {
            let places = differ(saved, new);
            eprintln!("Новая игра, {seed}, {}, {part}: {places}", biome.id());
        });
        let mut tree = tree;
        let mut rust = new.save();
        new.save_screen(&mut rust);
        tree.set("player", rust.get("player").unwrap().clone());
        // Случай ночи у каждой игры свой.
        let dice = rust.get("threat").unwrap().int("rng_state", 0);
        tree.get_mut("threat").unwrap().set("rng_state", dice);
        let when = format!("Новая игра, {seed}, {}", biome.id());
        wrong.count() + compare_trees(&when, tree, rust, false)
    };
    files.iter().map(same).sum()
}

/// Действие игрока из выгрузки, `_act` в инструменте.
fn act(world: &mut GameWorld, action: &[Variant]) {
    let Some(name) = action.first().and_then(Variant::as_str) else {
        return;
    };
    let number = |i: usize| action[i].as_int().unwrap();
    match name {
        "tile" => world.set_tile(number(1) as i32, number(2) as i32, number(3) as u8),
        "pour" => {
            world.pour(number(1) as i32, number(2) as i32, number(3) as i32);
        }
        "hero" => {
            let Variant::Vector2([x, y]) = action[1] else {
                panic!("место героя {:?}", action[1]);
            };
            world.hero.position = Vec2 { x, y };
        }
        "press" => {
            world.press(number(1) as usize);
            world.flip(number(1) as usize);
        }
        "fuel" => {
            let parcel = Stack::new(Item(number(2) as u16), number(3) as u32);
            world.feed(number(1) as usize, parcel);
        }
        "chest" => {
            let chest = world.buildings[number(1) as usize].chest.as_mut().unwrap();
            for (slot, saved) in chest.slots.iter_mut().zip(action[2].as_array().unwrap()) {
                let [item, count] = [0, 1].map(|i| saved.as_array().unwrap()[i].as_int().unwrap());
                *slot = Stack::new(Item(item as u16), count as u32);
            }
        }
        "fell" | "pick" | "sow" | "moat" => tend(world, name, action),
        _ => panic!("неизвестное действие {name}"),
    }
}

/// Котик у растений, `_tend` в инструменте.
fn tend(world: &mut GameWorld, name: &str, action: &[Variant]) {
    let number = |i: usize| action[i].as_int().unwrap();
    let place = |i: usize| match action[i] {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("не клетка, а {other:?}"),
    };
    let lying = world.drops.list.len();
    let held = world.bag.selected;
    match name {
        "fell" => {
            let _ = world.fell(number(1) as usize);
        }
        "pick" => {
            world.bag.slots[held] = Stack::new(Item(number(2) as u16), 2);
            world.pick_plant(number(1) as usize);
        }
        "sow" => {
            world.bag.slots[held] = Stack::with_dna(Item(number(1) as u16), 2, number(2));
            let _ = world.sow_held(place(3));
        }
        // Яма под коровкой, а меньше нуля — вода вокруг неё.
        _ => {
            let (Cell { x, y }, depth) = (place(1), number(2) as i32);
            for y in y + depth.min(0)..y + depth.max(0) {
                for x in x - 2..=x + 2 {
                    let water = if depth < 0 { Tile::WATER } else { Tile::AIR };
                    if world.cells.tile(x, y) != Tile::BEDROCK.0 && x >= 0 && y >= 0 {
                        world.set_tile(x, y, water.0);
                    }
                }
            }
        }
    }
    let Some(Variant::PackedFloat64Array(tosses)) = action.last() else {
        panic!("в действии нет выпавших вещей");
    };
    let mut tosses = tosses.as_chunks().0.iter();
    let fallen = world.drops.list.iter_mut().skip(lying);
    fallen.for_each(|drop| settle(drop, tosses.next()));
    assert_eq!(tosses.count(), 0, "в игре выпало больше вещей: {action:?}");
}

/// Клетки, в которых игра измерила свет.
fn lit(case: &Variant) -> impl Iterator<Item = (Cell, f64)> + '_ {
    let [Variant::PackedInt32Array(places), Variant::PackedFloat64Array(power)] = case.list("lit")
    else {
        panic!("в выгрузке нет света");
    };
    let width = WIDTH as i32;
    let cells = places.iter().map(move |i| Cell {
        x: i % width,
        y: i / width,
    });
    cells.zip(power.iter().copied())
}
