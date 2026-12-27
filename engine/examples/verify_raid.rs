//! Повтор налётов из tools/raid_reference.gd. Сначала — ответы `RaidGround` на картах сценария и
//! случайных дворах, потом ночи: миры записаны так же, как в `verify_phantom`, а после каждого кадра
//! сверяются ещё налёт, метка базы, строка плашки и слова игры.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    world::{GameWorld, Player, RaidStage},
    worldgen::Cell,
};
use std::collections::BTreeMap;

/// Что о налёте помнит игра и что — ночь, как в инструменте.
const GAME: [&str; 13] = [
    "base_mark",
    "base_mark_set",
    "base_mark_pending",
    "base_mark_wave",
    "raid_active",
    "raid_phase",
    "raid_number",
    "raid_target",
    "raid_reward_id",
    "raid_remain",
    "raid_checked",
    "raid_damage",
    "raid_note",
];
const NIGHT: [&str; 6] = [
    "raid_entrance",
    "raid_unit",
    "last_raid_day",
    "raid_side",
    "raid_section",
    "raid_section_t",
];

fn main() {
    scout();
    night::check("raid", raid);
}

/// Кадр налёта, как `_extra` в инструменте.
fn raid(world: &mut GameWorld, _: &mut BTreeMap<String, u32>) -> Vec<Variant> {
    let (mut game, mut night) = (Variant::Nil, Variant::Nil);
    world.save_raid(&mut game, &mut night);
    let line = world
        .raid_words()
        .filter(|_| world.raid.stage != RaidStage::Quiet);
    let is_ours = |words: &&String| {
        let heads = ["Налёт с ", "Тень грызёт"];
        heads.iter().any(|head| words.starts_with(head))
    };
    let said: Vec<_> = world.said.iter().filter(is_ours).cloned().collect();
    let mut frame: Vec<_> = GAME.iter().map(|key| game.take(key)).collect();
    frame.extend(NIGHT.iter().map(|key| night.take(key)));
    frame.push(Variant::String(line.unwrap_or_default()));
    frame.push(Variant::String(said.join("\n")));
    frame
}

/// Ответы об одном дворе идут подряд, и на них влияет то, что уже узнали.
fn scout() {
    let default = format!("{}/target/raid.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/raid_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let ways = dump.get("ways").unwrap();
    let file = ways.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).expect("мир открывается");
    let (mut asked, mut open, mut failures) = (0, 0, 0);
    for (number, yard) in ways.list("yards").iter().enumerate() {
        let Some(Variant::PackedInt32Array(cells)) = yard.get("cells") else {
            panic!("клетки двора {number}");
        };
        let mut before = Vec::new();
        for &[x, y, tile] in cells.as_chunks().0 {
            before.push((x, y, world.cells.tile(x, y)));
            world.set_tile(x, y, tile as u8);
        }
        let mut ground = world.raid_ground();
        for (turn, ask) in yard.list("asks").iter().enumerate() {
            let [target, checked, from, answers @ ..] = ask.as_array().unwrap() else {
                panic!("вопрос {number}.{turn}");
            };
            let [target, checked, from] = [target, checked, from].map(cell);
            let target = target.expect("цель внутри мира");
            let entrance = ground.entrance(target, checked);
            let again = ground.again(from, target, checked);
            let wall = ground.at_wall(target, checked);
            let route = from.map_or(Vec::new(), |from| ground.route(from, target));
            let spots = [entrance, again, wall].map(|spot| spot.unwrap_or(Cell { x: -1, y: -1 }));
            let rust = [spots[0].into(), spots[1].into(), spots[2].into()];
            let rust: Vec<Variant> = rust
                .into_iter()
                .chain([route.into_iter().collect()])
                .collect();
            asked += 1;
            open += usize::from(entrance.is_some());
            if answers != rust {
                failures += 1;
                if failures < 4 {
                    eprintln!("Двор {number}, вопрос {turn}: {ask:?}\n  Rust {rust:?}");
                }
            }
        }
        for (x, y, tile) in before {
            world.set_tile(x, y, tile);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений из {asked}");
    println!(
        "Дворов {}, вопросов о входе {asked}, нашёлся он {open} раз",
        ways.list("yards").len()
    );
}

fn cell(saved: &Variant) -> Option<Cell> {
    match *saved {
        Variant::Vector2i([-1, -1]) => None,
        Variant::Vector2i([x, y]) => Some(Cell { x, y }),
        _ => panic!("не клетка, а {saved:?}"),
    }
}
