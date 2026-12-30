//! Сверка могилок с Godot по свежей выгрузке tools/graves_reference.gd: где котика похоронят, что
//! будет, если под могилками копать, строить и носить их с места на место, надписи и рисунки.
mod common;
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use common::Recording;
use look::{compare, graves, numbers, player, sower};
use mur_glitch_core::{
    canvas::Canvas,
    catalog::{Item, Tile},
    godot::Variant,
    graves::{bake, draw},
    hero::Hurt,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::Biome,
    world::{GameWorld, Grave},
    worldgen::Cell,
};
use std::{collections::BTreeMap, rc::Rc};

fn main() {
    let mut recording = Recording::open();
    let mut tally = Tally::default();
    let (mut failures, mut deeds) = (0, 0);
    for number in 0..recording.u8() {
        let case = recording.variant();
        failures += live(number, &case, &mut tally);
        deeds += case.list("deeds").len();
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!("Godot и Rust совпали. После {deeds} случаев могилки стоят там же и такие же");
    println!("Где погибали котики: {:?}", tally.spots);
    println!("Звуки: {:?}", tally.heard.counts());
    let (pictures, commands) = check_pictures(&mut recording);
    recording.finish();
    println!("Надписи и рисунки {pictures} могилок те же, команд {commands}");
}

#[derive(Default)]
struct Tally {
    spots: BTreeMap<&'static str, usize>,
    heard: sounds::Heard,
}

/// Мир с могилками: открыть и повторить всё, что в нём было.
fn live(number: u8, case: &Variant, tally: &mut Tally) -> usize {
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
    world.bell_only = true;
    world.sower = sower(case);
    let title = format!("Мир {number}, {}", world.land.biome.id());
    let mut failures = compare(&title, case, vec![("graves", graves(&world))]);
    for (i, deed) in case.list("deeds").iter().enumerate() {
        act(&mut world, deed);
        if deed.text("what", "") == "perish" {
            let last = world.graves.last().unwrap();
            *tally.spots.entry(last.spot.name()).or_default() += 1;
        }
        for _ in 0..deed.int("frames", 0) {
            world.tend_graves();
        }
        let cues = std::mem::take(&mut world.ear.cues);
        let noise = tally
            .heard
            .compare(&cues, sounds::rows(deed.get("sounds").unwrap()));
        let dust = world.graves.iter().map(|grave| grave.dust).collect();
        let near = numbers(deed, "near").as_chunks().0.iter();
        let near = near.flat_map(|&[x, y, _]: &[f64; 3]| {
            let found = world.grave_near(Vec2::new(x, y));
            [x, y, found.map_or(-1.0, |i| i as f64)]
        });
        let parts = vec![
            ("graves", graves(&world)),
            ("dust", Variant::PackedFloat64Array(dust)),
            ("near", Variant::PackedFloat64Array(near.collect())),
        ];
        let when = format!("{title}, случай {i}, {}", deed.text("what", ""));
        failures += compare(&when, deed, parts) + usize::from(noise.is_some());
        if let Some(noise) = noise {
            eprintln!("{when}, {noise}");
        }
    }
    failures
}

/// `_happen` в инструменте.
fn act(world: &mut GameWorld, deed: &Variant) {
    let number = |key| deed.int(key, 0) as usize;
    let cell = || match deed.get("cell") {
        Some(&Variant::Vector2i([x, y])) => Cell { x, y },
        other => panic!("не клетка, а {other:?}"),
    };
    match deed.text("what", "") {
        "perish" => {
            let Some(&Variant::Vector2([x, y])) = deed.get("at") else {
                panic!("где погиб котик, неизвестно");
            };
            let hurts = [Hurt::Fall, Hurt::Lava, Hurt::Drown, Hurt::Shadow];
            world.sower = sower(deed);
            world.hero.position = Vec2 { x, y };
            world.hero.hurt = number("hurt").checked_sub(1).map(|hurt| hurts[hurt]);
            world.clock.day = deed.int("day", 1);
            world.bury();
        }
        "dig" => {
            let Cell { x, y } = cell();
            for y in y + 1..=y + number("depth") as i32 {
                if world.cells.tile(x, y) != Tile::BEDROCK.0 {
                    world.set_tile(x, y, Tile::AIR.0);
                }
            }
        }
        "tile" => {
            let Cell { x, y } = cell();
            world.set_tile(x, y, number("tile") as u8);
        }
        "flower" => {
            let hand = world.bag.selected;
            world.bag.slots[hand] = Stack::new(Item::FLOWER, 2);
            world.visit_grave(number("grave"));
            let left = world.bag.slots[hand].count as usize;
            assert_eq!(left, number("left"), "цветов в лапе");
        }
        "lift" => {
            world.lift_grave(cell());
        }
        "put" => {
            world.put_grave(cell());
        }
        "nothing" => (),
        other => panic!("неизвестный случай {other}"),
    }
}

/// Могилки, какие только бывают: надпись и рисунок. Сколько их и сколько команд.
fn check_pictures(recording: &mut Recording) -> (u16, usize) {
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let pictures = recording.u16();
    for _ in 0..pictures {
        let record = recording.variant();
        let mut grave = Grave::read(&record).expect("запись читается");
        assert_eq!(grave.epitaph().join("\n"), recording.text(), "{record:?}");
        let land = Biome::ALL[usize::from(recording.u8())];
        grave.carried = recording.u8() == 1;
        grave.at = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let time = recording.f64();
        grave.dust = recording.f64();
        let stone = Rc::new(bake(&grave, land));
        canvas.clear();
        draw(&mut canvas, &grave, &stone, time);
        commands += recording.check(&canvas, (grave, land, time));
    }
    (pictures, commands)
}
