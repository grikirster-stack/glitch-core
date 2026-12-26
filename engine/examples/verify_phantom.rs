//! Повтор ночи из tools/phantom_reference.gd: те же миры и ввод, а тени сверяются шаг за шагом.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{compare, compare_save, hero, player, relive, settle, sower, things, tree};
use mur_glitch_core::{
    catalog::Place,
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    world::{GameWorld, Input, Omen},
    worldgen::Cell,
};
use std::time::{Duration, Instant};

const FRAMES: usize = 60;
/// Чисел на кадр: ввод, ответ и бросков случая, и чисел на тень.
const ASKED: usize = 4;
const TOLD: usize = 12;
const ROLLED: usize = 2;
const SHADE: usize = 18;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/phantom.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/phantom_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let nights = dump.list("nights");
    let (mut failures, mut frames, mut moves) = (0, 0, 0);
    let (mut spent, mut slowest) = (Duration::ZERO, Duration::ZERO);
    let mut omens = [0; 14];
    let mut heard = sounds::Heard::default();
    for (number, night) in nights.iter().enumerate() {
        let file = night.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(night)).expect("мир открывается");
        world.sower = sower(night);
        let title = format!("Ночь {number}, {}", world.land.biome.id());
        let before = failures;
        let [first, seconds @ ..] = night.list("seconds") else {
            panic!("ночь пуста");
        };
        world.roll_shadows(first.int("dice", 0));
        for (second, expected) in seconds.iter().enumerate() {
            for order in expected.list("orders") {
                obey(&mut world, order.as_array().unwrap());
            }
            let input = numbers(expected, "input");
            let answers = numbers(expected, "frames");
            let chances = ints(expected, "chances");
            let mut shades = floats(expected, "shades");
            let mut tosses = numbers(expected, "tosses").as_chunks().0.iter();
            for frame in 0..FRAMES {
                let input = read_input(&mut world, &input[frame * ASKED..][..ASKED]);
                let start = Instant::now();
                world.play(input);
                let time = start.elapsed();
                spent += time;
                slowest = slowest.max(time);
                frames += 1;
                moves += world.phantoms.len();
                for omen in &world.omens {
                    omens[place(omen)] += 1;
                }
                // Останется ли от сломанной постройки предмет, решает случай, здесь его нет.
                let catalog = &world.catalog;
                let built = |item| matches!(catalog.item(item).place, Place::Machine(_));
                let drops = &mut world.drops.list;
                drops.retain(|drop| drop.age > 0.0 || !built(drop.stack.item));
                let fresh = drops.iter_mut().filter(|drop| drop.age == 0.0);
                fresh.for_each(|drop| settle(drop, tosses.next()));
                let when = format!("{title}, кадр {}", second * FRAMES + frame);
                let same = same(
                    &when,
                    "мир",
                    &answers[frame * TOLD..][..TOLD],
                    &look(&world),
                ) & same(
                    &when,
                    "случай",
                    &chances[frame * ROLLED..][..ROLLED],
                    &rolls(&world),
                ) & meet(&when, &world, &mut shades);
                let noise = heard.listen(&world.ear, expected, frame);
                failures += usize::from(!same || noise.is_some());
                if let Some(noise) = noise {
                    eprintln!("{when}, {noise}");
                }
                if failures > before + 2 {
                    break;
                }
            }
            let when = format!("{title}, секунда {}", second + 1);
            if failures == before {
                failures += compare(&when, expected, state(&world));
            }
            if failures > before {
                break; // Дальше миры живут каждый по-своему.
            }
        }
        if failures == before {
            failures += compare_save(&title, tree(night, "lived"), &world, true);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let [steam, arrived, reborn, whisper, buzz, bite, slash, pulse, dug, zap, frost, dispelled, wrecked, _] =
        omens;
    println!(
        "Godot и Rust прожили одинаково {} ночей: кадров {frames}, ходов теней {moves}. Пар из \
         вентиляции {steam}, вышло {arrived}, вышло заново {reborn}, двойник замер {whisper}, \
         жужжаний {buzz}, котика ударили {bite}, он ударил {slash}, импульсов {pulse}, вырыто \
         {dug}, маяк попал {zap}, заморозил {frost}, рассеяно {dispelled}, построек сломано \
         {wrecked}",
        nights.len()
    );
    println!(
        "Звуков {}: {:?}. Вентиляции гудели {} кадров",
        heard.total(),
        heard.counts(),
        heard.hums()
    );
    println!(
        "Кадр с тенями — в среднем {:.0?}, самый долгий {slowest:.0?}",
        spent / frames as u32
    );
}

fn numbers<'a>(case: &'a Variant, key: &str) -> &'a [f64] {
    match case.get(key) {
        Some(Variant::PackedFloat64Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

fn floats<'a>(case: &'a Variant, key: &str) -> &'a [f32] {
    match case.get(key) {
        Some(Variant::PackedFloat32Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

fn ints<'a>(case: &'a Variant, key: &str) -> &'a [i64] {
    match case.get(key) {
        Some(Variant::PackedInt64Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

/// Что инструмент сделал с миром в начале секунды, `_order` в нём.
fn obey(world: &mut GameWorld, order: &[Variant]) {
    let Some(name) = order.first().and_then(Variant::as_str) else {
        return;
    };
    let int = |i: usize| order[i].as_int().unwrap();
    let float = |i: usize| order[i].as_float().unwrap();
    match name {
        "call" => {
            let Variant::Vector2i([x, y]) = order[1] else {
                panic!("место тени {:?}", order[1]);
            };
            world.beckon(Cell { x, y }, Shadow::ALL[int(2) as usize]);
        }
        "scare" => {
            let Variant::Vector2([x, y]) = order[1] else {
                panic!("место сирены {:?}", order[1]);
            };
            world.scare(Vec2 { x, y }, float(2), float(3));
        }
        "tile" => world.set_tile(int(1) as i32, int(2) as i32, int(3) as u8),
        name => panic!("что такое {name}"),
    }
}

fn read_input(world: &mut GameWorld, saved: &[f64]) -> Input {
    let &[bits, x, y, hp] = saved else {
        unreachable!()
    };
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
            place: false,
        },
        pulse: on(7),
        ..Input::default()
    }
}

fn same<T: PartialEq + core::fmt::Debug>(when: &str, what: &str, godot: &[T], rust: &[T]) -> bool {
    let same = godot == rust;
    if !same {
        eprintln!("{when}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    same
}

/// Кадр в числах, как в инструменте.
fn look(world: &GameWorld) -> [f64; TOLD] {
    let hero = &world.hero;
    let game = world.rest.get("game").unwrap();
    [
        hero.position.x(),
        hero.position.y(),
        hero.velocity.x(),
        hero.velocity.y(),
        hero.hp,
        hero.noise,
        hero.claws,
        hero.pulse,
        world.drops.list.len() as f64,
        world.buildings.len() as f64,
        game.int("stats_kills", 0) as f64,
        world.grates.len() as f64,
    ]
}

fn rolls(world: &GameWorld) -> [i64; ROLLED] {
    [world.shadow_rolls(), world.night.rng_state()]
}

/// Сверить всех теней кадра. Числа их идут подряд, сначала — сколько теней.
fn meet(when: &str, world: &GameWorld, shades: &mut &[f32]) -> bool {
    let (count, rest) = shades.split_first().unwrap();
    let (pack, rest) = rest.split_at(*count as usize * SHADE);
    *shades = rest;
    let rust: Vec<[f32; SHADE]> = world
        .phantoms
        .iter()
        .map(|phantom| phantom.numbers().map(|number| number as f32))
        .collect();
    let godot = pack.as_chunks::<SHADE>().0;
    if godot.len() != rust.len() {
        eprintln!("{when}, теней {} и {}", godot.len(), rust.len());
    }
    let pairs = godot.iter().zip(&rust).enumerate();
    let wrong = pairs.filter(|(_, (godot, rust))| godot != rust);
    let wrong = wrong.inspect(|(i, (godot, rust))| {
        eprintln!("{when}, тень {i}\n  Godot {godot:?}\n  Rust  {rust:?}");
        eprintln!("  {:?}", world.phantoms[*i]);
    });
    wrong.count() == 0 && godot.len() == rust.len()
}

fn state(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let mut parts = relive(world);
    parts.retain(|(part, _)| matches!(*part, "tiles" | "buildings"));
    parts.push(("loot", things(world)));
    parts.push(("hero", Variant::String(hero(world))));
    parts
}

fn place(omen: &Omen) -> usize {
    match omen {
        Omen::Steam { .. } => 0,
        Omen::Arrived { .. } => 1,
        Omen::Reborn { .. } => 2,
        Omen::Whisper { .. } => 3,
        Omen::Buzz { .. } => 4,
        Omen::Bite { .. } => 5,
        Omen::Slash { .. } => 6,
        Omen::Pulse { .. } => 7,
        Omen::Dug { .. } => 8,
        Omen::Zap { .. } => 9,
        Omen::Frost { .. } => 10,
        Omen::Dispelled { .. } => 11,
        Omen::Wrecked { .. } => 12,
        Omen::Blare { .. } => 13,
    }
}
