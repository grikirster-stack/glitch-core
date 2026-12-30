//! Сверка жителей Мурграда и горожан с Godot по свежей выгрузке tools/folk_reference.gd: как они
//! гуляют и здороваются, куда деваются с перекопанной улицы, о чём просят и что дают, какой замок
//! на лучах примет звездочёт.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{bits, compare, compare_save, floats, numbers, player, relive, tree};
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    world::{Deed, GameWorld, Reply, Tap, Walker},
    worldgen::Cell,
};
use std::{
    collections::BTreeMap,
    time::{Duration, Instant},
};

const STARGAZER: usize = 4;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/folk.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(&path).expect("Выгрузки нет, сначала tools/folk_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let mut tally = Tally::default();
    let worlds = dump.list("worlds").iter().enumerate();
    let failures: usize = worlds.map(|(i, case)| live(i, case, &mut tally)).sum();
    assert_eq!(failures, 0, "Количество расхождений");
    let Tally {
        frames,
        cats,
        done,
        away,
        spent,
        ..
    } = tally;
    println!("Godot и Rust совпали: {cats} котиков на улицах, кадров {frames}");
    println!("в среднем {:.1?} на кадр", spent / frames);
    println!("Что случалось: {:?}", tally.events);
    println!("Разговоры: {:?}, заданий выполнено {done}", tally.talks);
    println!("О замках сказано: {:?}", tally.locks);
    println!("Без горожанина на перекопанной улице прошло кадров {away}");
    println!("Звуки: {:?}", tally.heard.counts());
}

#[derive(Default)]
struct Tally {
    cats: usize,
    frames: u32,
    done: i64,
    /// Кадры, в которые кому-то из горожан днём негде встать.
    away: u32,
    talks: BTreeMap<&'static str, u32>,
    locks: BTreeMap<String, u32>,
    events: BTreeMap<String, u32>,
    heard: sounds::Heard,
    spent: Duration,
}

/// Открыть мир и повторить всё, что в нём было. После первого расхождения дальше идти незачем.
fn live(number: usize, case: &Variant, tally: &mut Tally) -> usize {
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
    world.bell_only = true;
    let title = format!("Мир {number}, {}", world.land.biome.id());
    tally.cats += world.villagers.len() + world.citizens.len();
    let mut failures = compare(&title, case, vec![("newcomers", newcomers(&world))]);
    for _ in 0..5 {
        world.step();
    }
    let level = |world: &GameWorld| world.favors.iter().map(|favor| favor.level).sum::<i64>();
    let before = level(&world);
    for (i, event) in case.list("cases").iter().enumerate() {
        let what = event.text("what", "");
        *tally.events.entry(what.into()).or_default() += 1;
        let when = format!("{title}, случай {i}, {what}");
        world.ear.cues.clear();
        let parts = act(&mut world, event, tally);
        let noise = sounds::rows(event.get("sounds").unwrap());
        let noise = tally.heard.compare(&world.ear.cues, noise);
        failures += compare(&when, event, parts) + usize::from(noise.is_some());
        if let Some(noise) = noise {
            eprintln!("{when}, {noise}");
        }
        failures += stroll(&when, &mut world, event, tally);
        failures += compare(&when, event, vec![("folk", folk(&world))]);
        if failures > 0 {
            return failures;
        }
    }
    tally.done += level(&world) - before;
    compare_save(
        &format!("{title}, прожит"),
        tree(case, "lived"),
        &world,
        true,
    )
}

/// Котик идёт дальше, а все вокруг живут: кадр за кадром.
fn stroll(when: &str, world: &mut GameWorld, event: &Variant, tally: &mut Tally) -> usize {
    let Some(Variant::PackedVector2Array(walk)) = event.get("walk") else {
        panic!("неизвестно, куда шёл котик");
    };
    let cats = world.villagers.len() + world.citizens.len();
    let frames = floats(event, "frames").chunks(2 * cats);
    for (frame, (&[x, y], godot)) in walk.iter().zip(frames).enumerate() {
        world.hero.position = Vec2 { x, y };
        let start = Instant::now();
        world.move_folk();
        tally.spent += start.elapsed();
        tally.frames += 1;
        let homeless = world.citizens.iter().any(|cat| !cat.outside);
        tally.away += u32::from(homeless && !world.clock.is_night());
        let rust = glance(world);
        if let Some(cat) = (0..cats).find(|&i| godot[2 * i..][..2] != rust[2 * i..][..2]) {
            let line = |numbers: &[f32]| format!("{} {:06b}", numbers[0], numbers[1] as u32);
            let (godot, rust) = (line(&godot[2 * cat..]), line(&rust[2 * cat..]));
            eprintln!("{when}, кадр {frame}, котик {cat}\n  Godot {godot}\n  Rust  {rust}");
            return 1;
        }
    }
    0
}

/// `_happen` в инструменте. Возвращает то, что от этого изменилось.
fn act(world: &mut GameWorld, event: &Variant, tally: &mut Tally) -> Vec<(&'static str, Variant)> {
    match event.text("what", "") {
        "far" | "visit" => vec![],
        "dig" => {
            let Some(Variant::PackedInt32Array(tiles)) = event.get("tiles") else {
                panic!("неизвестно, что вырыли");
            };
            for &[x, y, tile] in tiles.as_chunks().0 {
                world.set_tile(x, y, tile as u8);
            }
            vec![]
        }
        "hour" => {
            world.clock.time = event.float("time", 0.);
            vec![]
        }
        "learn" => {
            let item = Item(event.int("item", 0) as u16);
            world.bag.seen.insert(item);
            vec![]
        }
        "pull" => {
            world.flip(event.int("number", 0) as usize);
            let mut cues = Vec::new();
            for _ in 0..2 {
                cues.append(&mut world.ear.cues);
                world.step();
            }
            world.ear.cues.extend(cues);
            vec![]
        }
        "lock" => {
            pack(world, event);
            world.lock_quest = event.int("stage", 0);
            let stargazer = &mut world.villagers[STARGAZER];
            stargazer.body.speech = None;
            let near = center({
                let Cell { x, y } = cell(event, "center");
                (x, y)
            });
            let home = std::mem::replace(&mut stargazer.home, near);
            let reply = world.talk_to(STARGAZER);
            let stargazer = &mut world.villagers[STARGAZER];
            stargazer.home = home;
            let words = &stargazer.body.speech.as_ref().unwrap().text;
            let start = words.split(['.', '!', ':']).next().unwrap();
            *tally.locks.entry(start.into()).or_default() += 1;
            answered(world, reply)
        }
        "talk" => {
            pack(world, event);
            let Some(&Variant::Vector2([x, y])) = event.get("at") else {
                panic!("неизвестно, где котик");
            };
            world.hero.position = Vec2 { x, y };
            let taps = numbers(event, "taps").as_chunks().0.iter().enumerate();
            let taps = taps.flat_map(|(i, &[x, y, _]): (_, &[f64; 3])| {
                let at = Vec2::new(x, y);
                let tapped = world.tap(at, i % 2 == 0) == Some(Tap::Use);
                let (column, row) = cell_of(at);
                let npc = companion(world, Cell { x: column, y: row }).filter(|_| tapped);
                [x, y, npc.map_or(-1., |npc| npc as f64)]
            });
            let taps = Variant::PackedFloat64Array(taps.collect());
            let (aim, grove, glad) = (cell(event, "aim"), world.plants.len(), world.cheered);
            let npc = companion(world, aim);
            let reply = npc.and_then(|_| world.touch(aim, true));
            world.touch(aim, false);
            let kind = match reply {
                None if npc.is_none() => "E — двери или чему-то ещё",
                None => "ответ ещё читают",
                _ if world.plants.len() > grove => "посажен грибной сад",
                _ if world.cheered != glad => "порадовался сигналу",
                Some(Reply::Talked(talk)) if talk.gift.is_some() => "подарен росток",
                Some(Reply::Talked(talk)) if talk.welcomed => "котика узнали",
                _ => "просто ответил",
            };
            *tally.talks.entry(kind).or_default() += 1;
            let npc = npc.map_or(-1, |npc| npc as i64);
            let mut parts = answered(world, reply);
            parts.extend([("npc", Variant::Int(npc)), ("taps", taps)]);
            parts
        }
        other => panic!("неизвестный случай {other}"),
    }
}

/// С кем заговорит клавиша E, если курсор в клетке `aim`.
fn companion(world: &GameWorld, aim: Cell) -> Option<usize> {
    let talks = world.target(aim)?.deed == Deed::Talk;
    world.named_villager().filter(|_| talks)
}

fn cell(event: &Variant, key: &str) -> Cell {
    match event.get(key) {
        Some(&Variant::Vector2i([x, y])) => Cell { x, y },
        other => panic!("{key} — не клетка, а {other:?}"),
    }
}

fn pack(world: &mut GameWorld, event: &Variant) {
    let Some(Variant::PackedInt32Array(bag)) = event.get("bag") else {
        panic!("рюкзака нет");
    };
    let slots = world.bag.slots.iter_mut();
    for (slot, &[item, count]) in slots.zip(bag.as_chunks().0) {
        *slot = Stack::new(Item(item as u16), count as u32);
    }
    world.bag.selected = event.int("hand", 0) as usize;
}

/// `_answered` в инструменте, а ещё — что выпало на землю и о чём сказано отдельно.
fn answered(world: &mut GameWorld, reply: Option<Reply>) -> Vec<(&'static str, Variant)> {
    let talk = match reply {
        Some(Reply::Talked(talk)) => talk,
        None => Default::default(),
        other => panic!("житель ответил {other:?}"),
    };
    let told = [talk.gift.is_some(), talk.welcomed];
    let told = (0i64..).zip(told).filter(|(_, told)| *told);
    let slots = world.bag.slots.iter();
    let slots = slots.flat_map(|slot| [i32::from(slot.item.0), slot.count as i32]);
    let left = Variant::PackedInt32Array(slots.collect());
    let drops = world.drops.list.drain(..);
    let drops = drops.map(|drop| {
        let Stack { item, count, .. } = drop.stack;
        Variant::from_iter([u32::from(item.0), count])
    });
    let drops: Variant = drops.collect();
    let plants = relive(world)
        .into_iter()
        .find(|(part, _)| *part == "plants");
    let state = world.favors.iter();
    let state = state.flat_map(|favor| [favor.level, favor.brought]);
    let secret = i64::from(world.secret.known) + 2 * i64::from(world.secret.hinted);
    let state = state.chain([world.lock_quest, secret, world.cheered]);
    let words = world.villagers.iter().map(|cat| speech(&cat.body).1);
    let words: Vec<_> = words.collect();
    vec![
        plants.unwrap(),
        ("told", told.map(|(i, _)| i).collect()),
        ("left", left),
        ("drops", drops),
        (
            "state",
            Variant::PackedInt32Array(state.map(|number| number as i32).collect()),
        ),
        ("words", Variant::String(words.join("\n"))),
    ]
}

/// `_glance` в инструменте.
fn glance(world: &GameWorld) -> Vec<f32> {
    let named = world.named_villager();
    let bits = |flags: [bool; 3]| {
        let [right, speaks, outside] = flags.map(u32::from);
        right + 16 * speaks + 32 * outside
    };
    let sees = |cat: &Walker, outside| bits([cat.facing > 0, cat.speech.is_some(), outside]);
    let villagers = world.villagers.iter().enumerate().map(|(i, villager)| {
        let mark = 2 * world.marks[i] as u32 + 8 * u32::from(named == Some(i));
        (&villager.body, mark + sees(&villager.body, true))
    });
    let citizens = world.citizens.iter();
    let citizens = citizens.map(|cat| (&cat.body, sees(&cat.body, cat.outside)));
    let all = villagers.chain(citizens);
    all.flat_map(|(cat, bits)| [cat.at.x, bits as f32])
        .collect()
}

/// Сколько ещё висит облачко и что в нём.
fn speech(cat: &Walker) -> (f64, &str) {
    let speech = cat.speech.as_ref();
    speech.map_or((0., ""), |speech| (speech.left, &speech.text))
}

fn point(at: Vec2) -> String {
    format!("{} {}", bits(at.x()), bits(at.y()))
}

/// `_folk` в инструменте.
fn folk(world: &GameWorld) -> Variant {
    let line = |cat: &Walker| {
        let speech = match speech(cat) {
            (_, "") => "-".into(),
            (left, words) => format!("{} «{words}»", bits(left)),
        };
        format!(
            "{}, {}, {} {}, {speech}",
            point(cat.at),
            cat.facing,
            bits(cat.stride),
            bits(cat.breath)
        )
    };
    let villagers = world.villagers.iter().map(|cat| line(&cat.body));
    let citizens = world.citizens.iter().map(|cat| line(&cat.body));
    let lines: Vec<_> = villagers.chain(citizens).collect();
    Variant::String(lines.join("\n"))
}

/// `_newcomers` в инструменте.
fn newcomers(world: &GameWorld) -> Variant {
    let villagers = world.villagers.iter();
    let villagers = villagers.map(|cat| format!("{}, {}", cat.body.look.0, point(cat.home)));
    let strolls = world.land.city.iter().flat_map(|city| &city.strolls);
    let citizens = world.citizens.iter().zip(strolls).map(|(cat, stroll)| {
        let balcony = stroll.balcony.map(|(house, (x, y))| {
            let Cell { x: column, y: row } = world.land.houses[house].cell;
            let [left, top] = [column * 16, row * 16].map(f64::from);
            point(Vec2::new(left + f64::from(x), top + f64::from(y)))
        });
        format!(
            "{}, {} {}, {} {}, {}",
            cat.body.look.0,
            point(cat.body.at),
            cat.body.facing,
            bits(stroll.walk.0),
            bits(stroll.walk.1),
            balcony.unwrap_or("-".into())
        )
    });
    let lines: Vec<_> = villagers.chain(citizens).collect();
    Variant::String(lines.join("\n"))
}
