//! Повтор игры из tools/play_reference.gd: тот же ввод в том же мире, кадр за кадром.
#[path = "common/world.rs"]
mod look;

use look::{compare, compare_save, hero, player, relive, things, trace, tree};
use mur_glitch_core::{
    dna,
    drops::Drop,
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    math::Vec2,
    paws::{Event, Hands},
    world::{GameWorld, Input, Picked, Sower, Tended},
    worldgen::PlantKind,
};
use std::time::{Duration, Instant};

const FRAMES: usize = 60;
/// Бит клавиши E у растения в записи ввода.
const PICK: u32 = 9;
/// Чисел на кадр в записи ввода и в записи ответов.
const ASKED: usize = 5;
const TOLD: usize = 12;
/// Счёт событий: сначала события лап по номерам из `kind`, последними — забранные постройки,
/// срубленные, собранные и посаженные растения.
const TAKEN: usize = 7;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/play.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/play_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let rooms = dump.list("rooms");
    let (mut failures, mut frames) = (0, 0);
    let (mut spent, mut slowest) = (Duration::ZERO, Duration::ZERO);
    let mut events = [0; TAKEN + 4];
    for (number, room) in rooms.iter().enumerate() {
        let file = room.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(room)).expect("мир открывается");
        let patch = dna::patch(room.text("patch", ""));
        world.sower = Sower {
            dna: patch.map_or(0, |patch| dna::of(&patch, room.int("look", 0) as u8)),
            nick: room.text("nick", "").into(),
        };
        let title = format!("Комната {number}, {}", world.land.biome.id());
        let before = failures;
        for (second, expected) in room.list("seconds").iter().enumerate() {
            let input = numbers(expected, "input");
            let answers = numbers(expected, "frames");
            let mut tosses = numbers(expected, "tosses").as_chunks().0.iter();
            for frame in 0..FRAMES {
                let input = &input[frame * ASKED..][..ASKED];
                let picks = input[0] as u32 >> PICK & 1 == 1;
                let input = read_input(&mut world, input);
                let lying = world.drops.list.len();
                if let Some(plant) = world.plant_near().filter(|_| picks) {
                    let picked = world.pick_plant(plant);
                    events[TAKEN + 2] += usize::from(picked != Picked::Unripe);
                    let fallen = world.drops.list.iter_mut().skip(lying);
                    fallen.for_each(|drop| settle(drop, tosses.next()));
                }
                let start = Instant::now();
                world.play(input);
                let time = start.elapsed();
                spent += time;
                slowest = slowest.max(time);
                frames += 1;
                let fresh = world.drops.list.iter_mut().filter(|drop| drop.age == 0.0);
                fresh.for_each(|drop| settle(drop, tosses.next()));
                for event in &world.paws.events {
                    events[kind(event, world.denied.is_some())] += 1;
                }
                events[TAKEN] += usize::from(world.taken.is_some());
                match world.tended {
                    Some(Tended::Felled { .. }) => events[TAKEN + 1] += 1,
                    Some(Tended::Sown { .. }) => events[TAKEN + 3] += 1,
                    None => (),
                }
                let godot = &answers[frame * TOLD..][..TOLD];
                let rust = look(&world);
                if godot != rust {
                    failures += 1;
                    if failures < 8 {
                        let tick = second * FRAMES + frame;
                        eprintln!(
                            "{title}, кадр {tick}, {input:?}\n  Godot {godot:?}\n  Rust  {rust:?}"
                        );
                    }
                }
            }
            failures += tosses.count();
            let when = format!("{title}, секунда {}", second + 1);
            failures += compare(&when, expected, state(&world));
            if failures > before {
                break; // Дальше миры живут каждый по-своему.
            }
        }
        if failures == before {
            failures += compare_save(&title, tree(room, "lived"), &world, true);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let [struck, broken, dropped, used, refused, built, turned, taken, felled, picked, sown] =
        events;
    println!(
        "Godot и Rust сыграли одинаково. Комнат {}, кадров {frames}: ударов {struck}, выкопано \
         {broken}, выпало {dropped}, поставлено блоков и съедено {used}, отказов {refused}, \
         построек поставлено {built}, повёрнуто {turned}, забрано {taken}, растений срублено \
         {felled}, собрано {picked}, посажено {sown}",
        rooms.len()
    );
    println!(
        "Кадр с игроком — в среднем {:.0?}, самый долгий {slowest:.0?}",
        spent / frames as u32
    );
}

/// Куда подпрыгнула новая вещь и два ли вышло семечка, в игре решает случай. Берём, как вышло
/// там.
fn settle(drop: &mut Drop, toss: Option<&[f64; 3]>) {
    let &[x, y, count] = toss.expect("в игре выпало меньше вещей");
    drop.velocity = Vec2::new(x, y);
    let count = count as u32;
    let lucky = PlantKind::from_seed(drop.stack.item).is_some() && (1..=2).contains(&count);
    if lucky && (1..=2).contains(&drop.stack.count) {
        drop.stack.count = count;
    }
    assert_eq!(drop.stack.count, count, "выпало {:?}", drop.stack);
}

fn numbers<'a>(case: &'a Variant, key: &str) -> &'a [f64] {
    match case.get(key) {
        Some(Variant::PackedFloat64Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

/// Клавиши и мышь, как их записал инструмент. Вещь в лапе и лечение он тоже меняет сам.
fn read_input(world: &mut GameWorld, saved: &[f64]) -> Input {
    let &[bits, x, y, selected, hp] = saved else {
        unreachable!()
    };
    world.bag.selected = selected as usize;
    world.hero.hp = hp;
    let on = |bit: u8| bits as u32 >> bit & 1 == 1;
    Input {
        keys: Keys {
            left: on(0),
            right: on(1),
            up: on(2),
            down: on(3),
            jump: on(4),
            sprint: on(5),
        },
        hands: Hands {
            at: Vec2::new(x, y),
            dig: on(6),
            place: on(7),
        },
        take: on(8),
    }
}

/// Кадр в числах, как в инструменте.
fn look(world: &GameWorld) -> [f64; TOLD] {
    let (hero, paws) = (&world.hero, &world.paws);
    let (x, y) = paws.target.unwrap_or((-1, -1));
    let [gates, rays] = trace(world);
    let things = world.drops.list.len() + world.loot.len();
    [
        hero.position.x(),
        hero.position.y(),
        hero.velocity.x(),
        hero.velocity.y(),
        hero.hp,
        hero.air,
        x.into(),
        y.into(),
        paws.progress,
        things as f64,
        gates.into(),
        rays.into(),
    ]
}

fn state(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let mut parts = relive(world);
    parts.retain(|(part, _)| !matches!(*part, "clock" | "explored"));
    parts.push((
        "fluid",
        Variant::PackedByteArray(world.cells.water().to_vec()),
    ));
    parts.push(("backs", Variant::PackedByteArray(world.backs.to_vec())));
    parts.push(("loot", things(world)));
    parts.push(("hero", Variant::String(hero(world))));
    parts
}

/// Место события в счёте. `denied` — постройка не далась.
fn kind(event: &Event, denied: bool) -> usize {
    match event {
        Event::Struck { .. } => 0,
        Event::Broken { .. } => 1,
        Event::Dropped { .. } => 2,
        Event::Used { .. } => 3,
        Event::Foreign { .. } | Event::Turned { .. } if denied => 4,
        Event::Refused { .. } => 4,
        Event::Foreign { .. } => 5,
        Event::Turned { .. } => 6,
    }
}
