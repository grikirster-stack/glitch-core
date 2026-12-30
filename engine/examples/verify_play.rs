//! Повтор игры из tools/play_reference.gd: тот же ввод в том же мире, кадр за кадром.
#[path = "common/board.rs"]
mod board;
#[path = "common/mod.rs"]
mod common;
#[path = "common/desks.rs"]
mod desks;
#[path = "common/fairground.rs"]
mod fairground;
#[path = "common/links.rs"]
mod links;
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use board::{compare_board, count_rows, listen, salutes};
use desks::Desks;
use fairground::Fairground;
use links::compare_links;
use look::{
    beckon, bits, compare, compare_freight, compare_parcels, compare_pets, compare_plates,
    compare_save, compare_talk, floats, graves, happen, hero, meet, meet_homes, meet_ninjas,
    meet_wilds, meet_workers, numbers, player, relive, settle, share_luck, sower, sweep_wrecks,
    things, trace, tree,
};
use mur_glitch_core::{
    catalog::{Form, Item},
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    lore::Comfort,
    math::Vec2,
    paws::{Event, Hands},
    scheme::{Draft, Scheme, PAGES},
    skis::Stand,
    terrain::Lands,
    world::{
        Ball, Best, Cabin, Command, Firework, Flask, GameWorld, Haven, Input, Lift, Omen, Outcome,
        Picked, Plight, Potion, RainbowCat, RainbowEvent, Reply, Snag, Speech, Tended, Walker,
    },
    worldgen::Cell,
};
use std::collections::{BTreeMap, BTreeSet};
use std::iter::once;
use std::mem::replace;
use std::time::{Duration, Instant};

const FRAMES: usize = 60;
/// Чисел на кадр в записи ввода и в записи ответов.
const ASKED: usize = 6;
const TOLD: usize = 37;
/// Счёт событий: сначала события лап по номерам из `kind`, последними — забранные постройки,
/// срубленные, посаженные и собранные растения.
const TAKEN: usize = 7;

fn main() {
    check("play");
}

/// Повторить выгрузку `<system>_reference.gd`.
pub fn check(system: &str) {
    let default = format!("{}/target/{system}.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(&path)
        .unwrap_or_else(|_| panic!("Выгрузки нет, сначала запустите tools/{system}_reference.gd"));
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let rooms = dump.list("rooms");
    let (mut failures, mut frames) = (0, 0);
    let (mut spent, mut slowest) = (Duration::ZERO, Duration::ZERO);
    let mut events = [0; TAKEN + 4];
    let mut heard = sounds::Heard::default();
    let mut replies = 0;
    let (mut plights, mut lifts) = (BTreeMap::new(), BTreeMap::new());
    let (mut speech, mut labor) = (BTreeMap::new(), BTreeMap::new());
    let mut guests = BTreeMap::new();
    let (mut fired, mut board, mut deals) = (0, BTreeMap::new(), BTreeMap::new());
    let (mut rang, mut led, mut arrows, mut parcels) = (0, 0, 0, 0);
    let mut booms = [0.0; 4];
    let (mut rides, mut sparkles) = (BTreeMap::new(), BTreeMap::new());
    let mut brews = BTreeMap::new();
    let (mut goals, mut moods) = (BTreeMap::new(), BTreeMap::new());
    let mut desks = Desks::default();
    let mut fairground = Fairground::default();
    for (number, room) in rooms.iter().enumerate() {
        let file = room.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(room)).expect("мир открывается");
        world.sower = sower(room);
        world.book = Lands(room.int("book", 0) as u8);
        world.tires = dump.flag("tires", false);
        world.roll_shadows(1);
        let title = format!("Комната {number}, {}", world.land.biome.id());
        let before = failures;
        let (mut moved, mut hauled) = (BTreeMap::new(), 0);
        let (mut cast, mut queue) = (BTreeSet::new(), BTreeSet::new());
        desks.enter();
        for (second, expected) in room.list("seconds").iter().enumerate() {
            // Дальше живёт мир из снимка, и разницы никто не заметит. Кого звало хозяйство, помнит экран.
            if second % 5 == 2 && expected.get("bells").is_none() {
                world = GameWorld::from_snapshot(&world.snapshot()).expect("снимок читается");
            }
            world.bell_only = true;
            match expected.list("calls") {
                [] => (),
                &[_, Variant::Vector2([x, y])] => {
                    world.hero.position = Vec2 { x, y };
                    world.hero.velocity = Vec2::default();
                }
                [_, Variant::Int(arcs)] => world.rainbow.arcs = *arcs as u8,
                [name, Variant::Float(seconds)] => match (name.as_str(), &mut world.rainbow.cat) {
                    (Some("charge"), _) => world.rainbow.charge = *seconds,
                    (Some("left"), _) => world.hero.shape.left = *seconds,
                    (_, Some(cat)) => cat.age = *seconds,
                    (_, None) => panic!("кот не вылетал"),
                },
                call => beckon(&mut world, call),
            }
            if let Some(way) = expected.get("mix_pick").and_then(Variant::as_int) {
                world.rig_mix(Some(way as usize));
            }
            // Что прозвучало в ответ окну пульта, игра слышит в следующем кадре.
            let mut early = Vec::new();
            for act in expected.list("acts") {
                match act.as_array() {
                    Some([Variant::String(name), about @ ..]) if name == "douse" => {
                        failures += usize::from(!douse(&title, &mut world, about));
                    }
                    Some([Variant::String(name), about @ ..]) if name == "fade" => {
                        fade(&mut world, about);
                    }
                    Some([Variant::String(name), about @ ..]) if name.ends_with("scheme") => {
                        failures += usize::from(!press_book(&title, &mut world, about));
                    }
                    Some([Variant::String(name), about @ ..]) if name == "remember" => {
                        failures += usize::from(!remember(&title, &world, about));
                    }
                    Some([Variant::String(name), ..]) if name == "console" => {
                        let heard = world.ear.cues.len();
                        happen(&mut world, act);
                        early.extend(world.ear.cues.drain(heard..));
                    }
                    _ => happen(&mut world, act),
                }
            }
            let watched = expected.get("spots").is_some();
            let mut spots = if watched {
                numbers(expected, "spots")
            } else {
                &[]
            };
            let has_homes = expected.get("homes").is_some();
            let mut homes = if has_homes {
                numbers(expected, "homes")
            } else {
                &[]
            };
            let held = if expected.get("holds").is_some() {
                numbers(expected, "holds")
            } else {
                &[]
            };
            let bangs: &[[f64; 5]] = if expected.get("bangs").is_some() {
                numbers(expected, "bangs").as_chunks().0
            } else {
                &[]
            };
            let input = numbers(expected, "input");
            let answers = numbers(expected, "frames");
            let mut shades = floats(expected, "shades");
            let mut ninjas = numbers(expected, "ninjas");
            let mut wilds = numbers(expected, "wilds");
            let mut tosses = numbers(expected, "tosses").as_chunks().0.iter();
            let mut shots = Vec::new();
            for frame in 0..FRAMES {
                let input = read_input(&mut world, &input[frame * ASKED..][..ASKED]);
                let start = Instant::now();
                world.play(input);
                let time = start.elapsed();
                world.ear.cues.append(&mut early);
                spent += time;
                slowest = slowest.max(time);
                frames += 1;
                shots.extend(salutes(&world));
                sweep_wrecks(&mut world);
                // Мешок ядро держит отдельно от вещей. Раздатчик бросает вещь сам и всегда
                // одинаково, она ждёт меньше остальных.
                let sacks = world.loot.iter_mut().map(|thing| &mut thing.drop);
                let fresh = sacks.chain(&mut world.drops.list);
                let fresh = fresh.filter(|drop| drop.age == 0.0 && drop.delay > 0.3);
                fresh.for_each(|drop| settle(drop, tosses.next()));
                for event in &world.paws.events {
                    if let Some(kind) = kind(event, world.denied.is_some()) {
                        events[kind] += 1;
                    }
                }
                events[TAKEN] += usize::from(world.taken.is_some());
                match world.tended {
                    Some(Tended::Felled { .. }) => events[TAKEN + 1] += 1,
                    Some(Tended::Sown { .. }) => events[TAKEN + 2] += 1,
                    None => (),
                }
                match world.reply {
                    Some(Reply::Picked(_, Picked::Fruit(_) | Picked::Treat(_))) => {
                        events[TAKEN + 3] += 1;
                    }
                    reply => replies += usize::from(reply.is_some()),
                }
                let plight = world.plight.map(|plight| format!("{plight:?}"));
                let grave = world.reply.filter(is_about_grave);
                for told in plight
                    .into_iter()
                    .chain(grave.map(|told| format!("{told:?}")))
                {
                    let name = told.split('(').next().unwrap();
                    *plights.entry(name.to_owned()).or_insert(0) += 1;
                }
                if let Some(lift) = world.lift {
                    let name = match lift {
                        Lift::Roped(..) => "Roped".into(),
                        lift => format!("{lift:?}"),
                    };
                    *lifts.entry(name).or_insert(0) += 1;
                }
                for ride in rode(&world) {
                    *rides.entry(ride).or_insert(0) += 1;
                }
                for (i, name) in SPARKLES.iter().enumerate() {
                    if sparkled(&world) >> i & 1 == 1 {
                        *sparkles.entry(*name).or_insert(0) += 1;
                    }
                }
                let when = format!("{title}, кадр {}", second * FRAMES + frame);
                let godot = &answers[frame * TOLD..][..TOLD];
                let rust = look(&world);
                if godot != rust {
                    eprintln!("{when}, {input:?}\n  Godot {godot:?}\n  Rust  {rust:?}");
                }
                let mut same = meet(&when, &world, &mut shades)
                    & meet_ninjas(&when, &world, &mut ninjas)
                    & meet_wilds(&when, &mut world, &mut wilds)
                    & (godot == rust);
                if let Some(heard) = expected.list("said").get(frame) {
                    let said = world.said.join("\n");
                    for words in &world.said {
                        *speech.entry(first_words(words)).or_insert(0) += 1;
                    }
                    if heard.as_str() != Some(&said) {
                        eprintln!("{when}, сказано\n  Godot {heard:?}\n  Rust  {said:?}");
                        same = false;
                    }
                }
                if let Some(beast) = expected.list("beasts").get(frame) {
                    let words = expected.list("brews").get(frame);
                    same &= meet_beast(&when, &world, beast, words, &mut brews);
                }
                if let Some(flasks) = expected.list("flasks").get(frame) {
                    let flying = world.flasks.iter().flat_map(Flask::numbers);
                    same &= agree(&when, "склянки", flasks, flying)
                        & meet_magic(&when, &world, expected, frame, &mut brews);
                }
                if let Some(balls) = expected.list("balls").get(frame) {
                    let rust = world.balls.list.iter().flat_map(Ball::numbers);
                    same &= agree(&when, "мячики", balls, rust)
                        & meet_players(&when, &world, expected, frame, &mut goals);
                }
                if let Some(ghost) = expected.list("ghosts").get(frame) {
                    same &= agree(&when, "призрак", ghost, haunt(&world));
                }
                same &= desks.meet(&when, &world, expected, frame);
                same &= fairground.meet(&when, &world, expected, frame);
                if let Some(mood) = expected.list("moods").get(frame) {
                    let words = &expected.list("purrs")[frame];
                    same &= meet_giant(&when, &world, mood, words, &mut moods);
                }
                if let Some(godot) = bangs.get(frame) {
                    let rust = blasts(&world);
                    for (sum, count) in booms.iter_mut().zip(godot) {
                        *sum += count;
                    }
                    if *godot != rust {
                        eprintln!("{when}, взрывы\n  Godot {godot:?}\n  Rust  {rust:?}");
                        same = false;
                    }
                }
                if let Some(&hold) = held.get(frame) {
                    let done = world.key.progress();
                    if done != hold {
                        eprintln!("{when}, E продержали: Godot {hold}, Rust {done}");
                        same = false;
                    }
                }
                // Сундук, который открыли в начале секунды, уже закрыт.
                world.close_bag();
                if watched {
                    same &= meet_workers(&when, &mut world, &mut spots, &mut cast);
                    for (cell, kind, now) in shift(&world) {
                        let last = moved.insert(cell, now).unwrap_or(now);
                        *labor.entry(kind).or_insert(0) += (now - last).max(0);
                    }
                    for left in leave(&world, &mut queue) {
                        *guests.entry(left).or_insert(0) += 1;
                    }
                    let cargo = world.cable.cabins.iter().map(Cabin::load).sum::<u32>();
                    let taken = cargo.saturating_sub(replace(&mut hauled, cargo));
                    *labor.entry("Gondola").or_insert(0) += i64::from(taken);
                }
                if has_homes {
                    same &= meet_homes(&when, &world, &mut homes);
                }
                if let Some(bell) = expected.list("bells").get(frame) {
                    let heard = listen(&mut world, expected.flag("is_seen", false));
                    let parts: Vec<_> = heard.split(" | ").collect();
                    rang += usize::from(parts[0].ends_with(" 1"));
                    led += usize::from(!parts[1].is_empty());
                    if bell.as_str() != Some(&heard) {
                        eprintln!("{when}, зовы\n  Godot {bell:?}\n  Rust  {heard:?}");
                        same = false;
                    }
                }
                // Колокольчик звенит после шага, когда журнал послушал, кто зовёт.
                if let Some(noise) = heard.listen(&world.ear, expected, frame) {
                    eprintln!("{when}, {noise}");
                    same = false;
                }
                failures += usize::from(!same);
                if failures > before + 2 {
                    break;
                }
            }
            if failures == before {
                let when = format!("{title}, секунда {}", second + 1);
                let missed: Vec<_> = tosses.collect();
                if !missed.is_empty() {
                    eprintln!("{when}: в игре выпали ещё вещи: {missed:?}");
                }
                failures += missed.len();
                if watched {
                    share_luck(&mut world, expected);
                    failures += compare_talk(&when, expected, &world);
                    failures += compare_freight(&when, expected, &world);
                    failures += compare_plates(&when, expected, &world);
                    failures += compare_board(&when, expected, &mut world);
                    let (wrong, sent) = compare_parcels(&when, expected, &mut world);
                    (failures, parcels) = (failures + wrong, parcels + sent);
                    let (wrong, seen) = compare_links(&when, expected, &world);
                    (failures, arrows) = (failures + wrong, arrows + seen);
                    failures += fairground.compare(&when, &world, expected);
                    if has_homes {
                        failures += compare_pets(&when, expected, &world);
                    }
                    count_rows(&world, &mut board);
                    for act in expected.list("acts") {
                        let (ok, deal) = match act.as_array() {
                            Some([Variant::String(act), Variant::Int(ok), _]) if act == "feast" => {
                                (ok, "праздник")
                            }
                            Some([Variant::String(act), _, Variant::Int(ok), _])
                                if act == "teach" =>
                            {
                                (ok, "учёба")
                            }
                            _ => continue,
                        };
                        *deals
                            .entry((
                                deal,
                                if *ok == 1 {
                                    "удалась"
                                } else {
                                    "отказ"
                                },
                            ))
                            .or_insert(0) += 1;
                    }
                }
                if expected.get("shots").is_some() && expected.list("shots") != shots {
                    let godot = expected.list("shots");
                    eprintln!("{when}, салют\n  Godot {godot:?}\n  Rust  {shots:?}");
                    failures += 1;
                }
                fired += shots.len();
                failures += compare(&when, expected, state(&world));
                if failures == before {
                    desks.draw(&when, &world, expected);
                }
            }
            if failures > before {
                if watched {
                    eprintln!("Начало этой секунды: {:?}", expected.list("acts"));
                }
                break; // Дальше миры живут каждый по-своему.
            }
        }
        if failures == before {
            failures += compare_save(&title, tree(room, "lived"), &world, true);
            let mut comfort = Comfort::new(world.home);
            for words in room.list("comforts") {
                let said = comfort.say(&world.land.lore);
                if words.as_str() != Some(&said) {
                    failures += 1;
                    eprintln!("{title}, утешение: {words:?} и {said}");
                }
            }
            let read = Lands(room.int("read", 0) as u8);
            if world.book != read {
                failures += 1;
                eprintln!("{title}, книга рецептов: {read:?} и {:?}", world.book);
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let [struck, broken, dropped, used, refused, built, turned, taken, felled, sown, picked] =
        events;
    println!(
        "Godot и Rust сыграли одинаково. Комнат {}, кадров {frames}: ударов {struck}, выкопано \
         {broken}, выпало {dropped}, поставлено блоков и съедено {used}, отказов {refused}, \
         построек поставлено {built}, повёрнуто {turned}, забрано {taken}, E сработала \
         {replies}, растений срублено {felled}, посажено {sown}, собрано {picked}",
        rooms.len()
    );
    if !plights.is_empty() {
        println!("Что было с котиком и у могилок: {plights:?}");
    }
    if !lifts.is_empty() {
        println!("Что было с канаткой: {lifts:?}");
    }
    if !speech.is_empty() {
        println!("Что сказано: {speech:?}");
        println!("Сколько сделано на местах: {labor:?}");
        println!("Как ушли покупатели: {guests:?}");
    }
    if !board.is_empty() {
        println!("Строк на досках хозяйства: {board:?}. Стрелок к сундукам {arrows}");
        if parcels > 0 {
            println!("Посылок в другие миры: {parcels}");
        }
    }
    if fired > 0 {
        println!("Покупки на доске: {deals:?}, ракет праздника взлетело {fired}");
        println!("Колокольчик звенел {rang} раз, карточка вела по доске {led} кадров");
    }
    if !rides.is_empty() {
        println!("Что было с лыжником: {rides:?}");
    }
    let [bangs, tossed, landed, burnt] = booms;
    if bangs > 0.0 {
        println!(
            "Взрывов {bangs}: котика бросило {tossed} раз, мягко сел он {landed}, фитили горели \
             {burnt:.0} кадров на всех"
        );
    }
    if !sparkles.is_empty() {
        println!("Что было с Радужным ядром: {sparkles:?}");
    }
    if !brews.is_empty() {
        println!("Что было с зельями: {brews:?}");
    }
    if !goals.is_empty() {
        println!("Что было с мячиками: {goals:?}");
    }
    if !moods.is_empty() {
        println!("Что было с Большим Муром: {moods:?}");
    }
    desks.report();
    fairground.report();
    println!(
        "Звуков {}: {:?}. Вентиляции гудели {} кадров",
        heard.total(),
        heard.counts(),
        heard.hums()
    );
    println!(
        "Кадр с игроком — в среднем {:.0?}, самый долгий {slowest:.0?}",
        spent / frames as u32
    );
}

/// Взрывы кадра, бросило ли котика, сел ли он мягко, сколько фитилей горит и сколько им осталось.
fn blasts(world: &GameWorld) -> [f64; 5] {
    let feats = world.hero.feats;
    let omens = world.omens.iter();
    let bangs = omens.filter(|omen| matches!(omen, Omen::Blast { .. }));
    let charges = (0..world.buildings.len()).filter_map(|i| world.charge_at(i));
    let burning: Vec<f64> = charges.filter(|c| c.burns()).map(|c| c.fuse).collect();
    [
        bangs.count() as f64,
        feats.tossed.into(),
        feats.cushioned.is_some().into(),
        burning.len() as f64,
        burning.iter().sum(),
    ]
}

/// Сколько перенёс за смену работник каждого места.
fn shift(world: &GameWorld) -> impl Iterator<Item = ((i32, i32), &'static str, i64)> + '_ {
    let built = world.buildings.iter().enumerate();
    built.filter_map(|(i, building)| {
        let place = world.workplace(i)?;
        let Cell { x, y } = building.cell;
        Some(((x, y), building.kind.key(), place.moved))
    })
}

/// Чем кончили те, кто на этом кадре отошёл от прилавков. `queue` — кто в очередях стоял.
fn leave(world: &GameWorld, queue: &mut BTreeSet<(Cell, u8)>) -> Vec<String> {
    let stalls = (0..world.buildings.len()).filter_map(|i| Some((i, world.stall(i)?)));
    let guests = stalls.flat_map(|(i, stall)| {
        let cell = world.buildings[i].cell;
        let queue = stall.queue.iter();
        queue.map(move |guest| ((cell, guest.who), guest))
    });
    let (stay, go): (Vec<_>, Vec<_>) = guests.partition(|(_, guest)| guest.is_queued());
    let left = go.into_iter().filter(|(who, _)| queue.contains(who));
    let left = left.map(|(_, guest)| format!("{:?}", guest.step)).collect();
    *queue = stay.into_iter().map(|(who, _)| who).collect();
    left
}

/// Зверь, которым бегает котик, его чутьё и слова о зелье. `brews` считает, что случалось.
fn meet_beast(
    when: &str,
    world: &GameWorld,
    beast: &Variant,
    words: Option<&Variant>,
    brews: &mut BTreeMap<String, u32>,
) -> bool {
    let numbers = world.potion_numbers();
    let mut same = matches!(beast, Variant::PackedFloat64Array(godot) if *godot == numbers);
    if !same {
        eprintln!("{when}, зверь\n  Godot {beast:?}\n  Rust  {numbers:?}");
    }
    let said = world
        .potions
        .iter()
        .filter_map(|potion| potion.words(false));
    let said = said.collect::<Vec<_>>().join("\n");
    if words.and_then(Variant::as_str) != Some(&said) {
        eprintln!("{when}, о зелье\n  Godot {words:?}\n  Rust  {said:?}");
        same = false;
    }
    for potion in &world.potions {
        let name = match potion {
            Potion::Found(form, _) => format!("Found({form:?})"),
            Potion::Smelled(form, _) => format!("Smelled({form:?})"),
            Potion::Mixed { .. } => "Mixed".into(),
            potion => format!("{potion:?}"),
        };
        *brews.entry(name).or_insert(0) += 1;
    }
    if let Some(form) = world.hero.shape.body {
        *brews.entry(format!("кадров {form:?}")).or_insert(0) += 1;
    }
    same
}

/// Числа кадра те же, что в игре.
fn agree(when: &str, what: &str, godot: &Variant, rust: impl Iterator<Item = f64>) -> bool {
    let rust: Vec<f64> = rust.collect();
    let same = matches!(godot, Variant::PackedFloat64Array(godot) if *godot == rust);
    if !same {
        eprintln!("{when}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    same
}

/// Все, кого можно заколдовать: жители, потом горожане.
fn folk(world: &GameWorld) -> impl Iterator<Item = (usize, &Walker)> + Clone {
    let villagers = world.villagers.iter().map(|villager| &villager.body);
    let citizens = world.citizens.iter().map(|citizen| &citizen.body);
    villagers.chain(citizens).enumerate()
}

/// Чары на жителях, что они говорят и что вышло с фитилями, на которые чихнули.
fn meet_magic(
    when: &str,
    world: &GameWorld,
    expected: &Variant,
    frame: usize,
    brews: &mut BTreeMap<String, u32>,
) -> bool {
    let spells = folk(world).filter_map(|(i, cat)| {
        let spell = cat.spell?.numbers();
        Some(once(i as f64).chain(spell))
    });
    let godot = &expected.list("spells")[frame];
    let mut same = agree(when, "чары", godot, spells.flatten());
    let talks = folk(world).filter_map(|(i, cat)| {
        let Speech { left, text, .. } = cat.speech.as_ref()?;
        Some(format!("{i} {} {text}", bits(*left)))
    });
    let talks = talks.collect::<Vec<_>>().join("\n");
    let godot = &expected.list("talks")[frame];
    if godot.as_str() != Some(&talks) {
        eprintln!("{when}, жители говорят\n  Godot {godot:?}\n  Rust  {talks:?}");
        same = false;
    }
    let fused = match world.reply {
        Some(Reply::Fused(_)) => 1,
        Some(Reply::Snuffed(_)) => 2,
        Some(Reply::Unsafe(Haven::Homes)) => 3,
        Some(Reply::Unsafe(Haven::Tree)) => 4,
        Some(Reply::Unsafe(Haven::Yard)) => 5,
        _ => 0,
    };
    let godot = expected.get("fused").and_then(Variant::as_bytes).unwrap()[frame];
    if godot != fused {
        eprintln!("{when}, фитили: Godot {godot}, Rust {fused}");
        same = false;
    }
    for omen in &world.omens {
        let name = match omen {
            Omen::Voiced { voice, by_hero, .. } => format!("{voice:?}, котик: {by_hero}"),
            Omen::Shattered { potion: None, .. } => "разбилась вода".into(),
            Omen::Shattered { .. } => "разбилось зелье".into(),
            _ => continue,
        };
        *brews.entry(name).or_insert(0) += 1;
    }
    same
}

/// Начало того, что игра говорит о мячике.
const CHEERS: [&str; 5] = [
    "Гол!",
    "Попал!",
    "Мячик подлетел",
    "Счёт этих ворот",
    "Счёт этого кольца",
];

/// Соседи, которые играют с мячиком, и что сказано о голах. `goals` считает, что случалось.
fn meet_players(
    when: &str,
    world: &GameWorld,
    expected: &Variant,
    frame: usize,
    goals: &mut BTreeMap<String, u32>,
) -> bool {
    let cats = folk(world).flat_map(|(_, cat)| {
        let stands = [cat.at.x(), cat.facing.into(), cat.stride];
        stands.into_iter().chain(cat.ball_numbers())
    });
    let mut same = agree(when, "соседи", &expected.list("folk")[frame], cats);
    let said = said_about(world, &CHEERS);
    let godot = &expected.list("cheers")[frame];
    if godot.as_str() != Some(&said.join("\n")) {
        eprintln!("{when}, о мячике\n  Godot {godot:?}\n  Rust  {said:?}");
        same = false;
    }
    let mut count = |what: &str, times: usize| {
        if times > 0 {
            *goals.entry(what.to_owned()).or_insert(0) += times as u32;
        }
    };
    for words in said {
        count(&first_words(words), 1);
    }
    let kicks = world.omens.iter();
    let kicks = kicks.filter(|omen| matches!(omen, Omen::Kicked { .. }));
    count("ударов лапой", kicks.count());
    count(
        "забрано",
        usize::from(world.reply == Some(Reply::Caught(true))),
    );
    count(
        "не влезло",
        usize::from(world.reply == Some(Reply::Caught(false))),
    );
    count(
        "кадров с мячиками",
        usize::from(!world.balls.list.is_empty()),
    );
    count(
        "кадров на плаву",
        world.balls.list.iter().filter(|ball| ball.afloat).count(),
    );
    count(
        "взмахов соседей",
        folk(world).filter(|(_, cat)| cat.swings()).count(),
    );
    same
}

/// Что сказано на этом шаге с таким началом.
fn said_about<'a>(world: &'a GameWorld, starts: &[&str]) -> Vec<&'a str> {
    let said = world.said.iter().map(String::as_str);
    said.filter(|words| starts.iter().any(|start| words.starts_with(start)))
        .collect()
}

/// Начало того, что говорят о Большом Муре.
const PURRS: [&str; 5] = ["ШШШ!", "БАМ!", "Ням-ням!", "Большой Мур", "Мур-р"];

/// Большой Мур в числах, младшие биты его случая и что о нём сказано. `moods` считает, что случалось.
fn meet_giant(
    when: &str,
    world: &GameWorld,
    mood: &Variant,
    words: &Variant,
    moods: &mut BTreeMap<String, u32>,
) -> bool {
    let giant = world.giant.iter().flat_map(|giant| {
        let rolls = (giant.rolls() & 0xFF_FFFF) as f64;
        giant.numbers().into_iter().chain(once(rolls))
    });
    let mut same = agree(when, "Большой Мур", mood, giant);
    let said = said_about(world, &PURRS);
    if words.as_str() != Some(&said.join("\n")) {
        eprintln!("{when}, о Муре\n  Godot {words:?}\n  Rust  {said:?}");
        same = false;
    }
    let tempers = world
        .giant
        .iter()
        .map(|giant| format!("кадров {:?}", giant.temper));
    let smashed = world.omens.iter();
    let smashed = smashed.filter(|omen| matches!(omen, Omen::Smashed { .. }));
    let smashed = smashed.map(|_| "клеток под лапой".to_owned());
    for what in said
        .into_iter()
        .map(first_words)
        .chain(tempers)
        .chain(smashed)
    {
        *moods.entry(what).or_insert(0) += 1;
    }
    same
}

/// Звери по номерам видов `PotionMix`, с единицы, и порода для «Расколдунчика».
const BEASTS: [Form; 8] = [
    Form::Mouse,
    Form::Salamander,
    Form::Penguin,
    Form::Mole,
    Form::Snail,
    Form::Ball,
    Form::Squirrel,
    Form::Lizard,
];
const CURES: [Item; 4] = [Item::CLAY, Item::STONE, Item::SAND, Item::SNOW];

/// Котика облили из склянки: удалось ли, что он услышал и из чего делать «Расколдунчик».
fn douse(room: &str, world: &mut GameWorld, act: &[Variant]) -> bool {
    let [Variant::Int(kind), Variant::String(by), Variant::Bool(hit), Variant::String(said), noise, Variant::Int(cure), Variant::Array(pool)] =
        act
    else {
        panic!("облили не так: {act:?}");
    };
    world.ear.cues.clear();
    world.potions.clear();
    let done = world.douse(BEASTS[*kind as usize - 1], by);
    // Какую из пригодных пород взять, решает жребий, а он у игры и у ядра свой.
    let cure = Item(*cure as u16);
    let news = world.potions.iter().map(|news| match news {
        Potion::Cursed(_) => Potion::Cursed(cure),
        news => news.clone(),
    });
    let words = news.filter_map(|news| news.words(false));
    let words = words.collect::<Vec<_>>().join("\n");
    let noise = sounds::Heard::default().compare(&world.ear.cues, sounds::rows(noise));
    let mut same = done == *hit && words == *said && noise.is_none();
    let mut choices = Vec::new();
    if cure != Item::NONE {
        let fit = world.cure_choices();
        let fit = CURES.into_iter().filter(|cure| fit.contains(cure));
        choices.extend(fit.map(|cure| Variant::Int(cure.0.into())));
        same &= choices == *pool;
        world.hero.shape.curse = Some(cure);
    }
    if !same {
        eprintln!(
            "{room}, облили\n  Godot {act:?}\n  Rust  {done}, {words:?}, {noise:?}, {choices:?}"
        );
    }
    same
}

/// Котик нажал в тетради «Построить по схеме», а без страницы — «Убрать призрак». Сошлось ли, чего страница
/// просит, что тетрадь ответила и где встали клетки.
fn press_book(room: &str, world: &mut GameWorld, act: &[Variant]) -> bool {
    let (command, said) = match act {
        [Variant::Int(page), Variant::String(tip), said, _] => {
            let page = *page as usize;
            let ours = world.scheme_tip(&PAGES[page].scheme()).unwrap_or_default();
            if ours != *tip {
                eprintln!("{room}, страница {page}\n  Godot {tip}\n  Rust  {ours}");
                return false;
            }
            (Command::StartGhost(Draft::Page(page)), said)
        }
        [said] => (Command::DropGhost, said),
        _ => panic!("не о тетради: {act:?}"),
    };
    let Outcome::Told(words) = world.fulfil(command) else {
        panic!("тетрадь ответила не строками");
    };
    let words: Vec<Variant> = words.into_iter().map(Variant::String).collect();
    let spots = world.ghost_of(0).into_iter().flat_map(|ghost| &ghost.cells);
    let spots = spots.flat_map(|spot| {
        let Cell { x, y } = spot.cell;
        [x.into(), y.into(), spot.item.0.into(), spot.dir, spot.mode]
    });
    let spots: Vec<i64> = spots.collect();
    let stands = match act.get(3) {
        Some(Variant::PackedInt64Array(godot)) => *godot == spots,
        _ => spots.is_empty(),
    };
    let same = stands && said.as_array() == Some(&*words);
    if !same {
        eprintln!("{room}, тетрадь\n  Godot {act:?}\n  Rust  {words:?}, {spots:?}");
    }
    same
}

/// Котик запомнил схему вокруг этой клетки. Сошлись ли её блоки, их настройки, подписи и лучи.
fn remember(room: &str, world: &GameWorld, act: &[Variant]) -> bool {
    let [Variant::Int(x), Variant::Int(y), Variant::String(by), godot] = act else {
        panic!("запомнили не так: {act:?}");
    };
    let (x, y) = (*x as i32, *y as i32);
    let rust = world.capture_scheme(Cell { x, y }, by);
    let empty = Variant::Dictionary(Default::default());
    let rust = rust.as_ref().map_or(empty, Scheme::save).sorted();
    let same = rust == godot.clone().sorted();
    if !same {
        eprintln!("{room}, схема у клетки {x} {y}\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    same
}

/// Что в лапе, какие клетки призрака готовы, сколько секунд он гаснет и где вспыхнул салют.
fn haunt(world: &GameWorld) -> impl Iterator<Item = f64> + '_ {
    let ghost = world.ghost_of(0);
    let spots = ghost.into_iter().flat_map(|ghost| &ghost.cells);
    let spots = spots.map(|spot| f64::from(spot.is_done));
    let age = ghost.map(|ghost| ghost.done.unwrap_or(-1.0));
    let bursts = world
        .fireworks
        .iter()
        .filter_map(|firework| match firework {
            Firework::Burst { at, .. } => Some([at.x(), at.y()]),
            _ => None,
        });
    let held = once(world.bag.selected as f64);
    held.chain(spots).chain(age).chain(bursts.flatten())
}

/// Чары на котике под этим номером вот-вот пройдут.
fn fade(world: &mut GameWorld, act: &[Variant]) {
    let [Variant::Int(number), Variant::Float(left)] = act else {
        panic!("чары не гаснут: {act:?}");
    };
    let number = *number as usize;
    let count = world.villagers.len();
    let body = match world.villagers.get_mut(number) {
        Some(villager) => &mut villager.body,
        None => &mut world.citizens[number - count].body,
    };
    body.spell.as_mut().expect("чар нет").left = *left;
}

/// Начало строки без имени и чисел: по нему видно, какие строки прозвучали.
fn first_words(words: &str) -> String {
    let names = mur_glitch_core::world::work::words::NAMES;
    let words = words.split(' ').filter(|word| !names.contains(word));
    words.take(3).collect::<Vec<_>>().join(" ")
}

fn is_about_grave(reply: &Reply) -> bool {
    use Reply::*;
    matches!(
        reply,
        Epitaph(_) | Flowered(_) | Overgrown(_) | Lifted(_) | Settled(_) | Groundless | Distant
    )
}

/// Клавиши и мышь, как их записал инструмент. Вещь в лапе, силы и усталость он тоже меняет сам.
fn read_input(world: &mut GameWorld, saved: &[f64]) -> Input {
    let &[bits, x, y, selected, hp, fatigue] = saved else {
        unreachable!()
    };
    world.bag.selected = selected as usize;
    (world.hero.hp, world.hero.fatigue) = (hp, fatigue);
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
        touch: on(9),
        pulse: on(10),
        ..Input::default()
    }
}

/// Кадр в числах, как в инструменте.
fn look(world: &GameWorld) -> [f64; TOLD] {
    let (hero, paws) = (&world.hero, &world.paws);
    let (x, y) = paws.target.unwrap_or((-1, -1));
    let [gates, rays] = trace(world);
    let cabins = world.cable.cabins.iter().map(Cabin::floor);
    let cabins = cabins.fold(Vec2::default(), |sum, floor| sum + floor);
    let things = world.drops.list.len() + world.loot.len();
    // Проснулся дома: в игре это случается уже после хода котика.
    let lies = hero.is_dead() || world.plight == Some(Plight::Home);
    let stand = if lies {
        Stand::default()
    } else {
        Stand::of(hero, &world.space())
    };
    let rainbow = &world.rainbow;
    let [x_cat, y_cat, vx_cat, vy_cat, facing, returns, quiet, dots] =
        rainbow.cat.as_ref().map_or([0.0; 8], RainbowCat::numbers);
    [
        hero.position.x(),
        hero.position.y(),
        hero.velocity.x(),
        hero.velocity.y(),
        hero.hp,
        hero.air,
        hero.fatigue,
        told(world),
        x.into(),
        y.into(),
        paws.progress,
        things as f64,
        gates.into(),
        rays.into(),
        hero.ride.map_or(-1.0, |cabin| cabin as f64),
        world.cable.cabins.iter().filter(|c| c.is_moving).count() as f64,
        cabins.x(),
        cabins.y(),
        stand.gear.map_or(0, |gear| gear.0).into(),
        f64::from(u8::from(hero.feats.launched)),
        stand.trick.unwrap_or(0.0),
        stand.down.into(),
        stand.roof,
        stand.sink,
        rainbow.arcs.into(),
        rainbow.hold.unwrap_or(-1.0),
        rainbow.sends as f64,
        sparkled(world).into(),
        rainbow.charge,
        x_cat,
        y_cat,
        vx_cat,
        vy_cat,
        facing,
        returns,
        quiet,
        dots,
    ]
}

/// Что игра говорит о ядре, по порядку битов `_sparkled` в инструменте.
const SPARKLES: [&str; 9] = [
    "дуга зажглась",
    "сигнал запущен",
    "осталось столько-то",
    "сигнал ушёл",
    "кот вылетел",
    "кот вернулся",
    "кот сыт",
    "дуг не хватает",
    "отсчёт уже идёт",
];

fn sparkled(world: &GameWorld) -> u32 {
    let events = world.rainbow.events.iter().map(|event| match event {
        RainbowEvent::Lit(..) => 0,
        RainbowEvent::Launched => 1,
        RainbowEvent::Left(_) => 2,
        RainbowEvent::Sent(_) => 3,
        RainbowEvent::CatOut => 4,
        RainbowEvent::CatHome => 5,
        RainbowEvent::CatReady => 6,
    });
    let reply = match world.reply {
        Some(Reply::Dim) => Some(7),
        Some(Reply::Counting) => Some(8),
        _ => None,
    };
    events.chain(reply).fold(0, |bits, bit| bits | 1 << bit)
}

/// Что лыжник сделал за кадр, для счёта.
fn rode(world: &GameWorld) -> Vec<&'static str> {
    let feats = world.hero.feats;
    let bests = world.bests.iter().map(|best| match best {
        Best::Jump(_) => "рекорд прыжка",
        Best::Speed(_) => "рекорд скорости",
    });
    let deeds = [
        ("ехал", world.hero.gear.is_some()),
        ("трюк", world.hero.trick().is_some()),
        ("трамплин", feats.launched),
        ("мягкая посадка", feats.eased.is_some()),
        ("прыжок", matches!(feats.leapt, Some((_, false)))),
        ("разбился", matches!(feats.leapt, Some((_, true)))),
        ("заезд", feats.raced.is_some()),
    ];
    let deeds = deeds.into_iter().filter(|&(_, is_done)| is_done);
    deeds.map(|(deed, _)| deed).chain(bests).collect()
}

/// Что игра сказала о котике, а если о канатке — ещё сотня. У натянутого каната — и его длина.
/// Лыжнику за кадр говорят и о посадке, и о рекордах, их числа складываются.
fn told(world: &GameWorld) -> f64 {
    let lift = |lift| match lift {
        Lift::Boarded => 1,
        Lift::Moving => 2,
        Lift::Called => 3,
        Lift::Bare => 4,
        Lift::Empty => 5,
        Lift::Roped(cells, _) => 6 + 100 * cells,
        Lift::Loose(None) => 7,
        Lift::Loose(Some(snag)) => match snag {
            Snag::Tied => 8,
            Snag::Full => 9,
            Snag::Looped => 10,
            Snag::Far => 11,
            Snag::Blocked => 12,
        },
        Lift::NoRope => 13,
        Lift::Hung(false) => 14,
        Lift::NoPylon => 15,
        Lift::Far => 16,
        Lift::Taken => 17,
        Lift::Hung(true) => 18,
        Lift::Boxed => 19,
        Lift::Ridden => 20,
    };
    let bests = world.bests.iter().map(|best| match *best {
        Best::Jump(tiles) => f64::from(tiles) * 100_000.0,
        Best::Speed(speed) => f64::from(speed) * 10_000_000.0,
    });
    let eased = f64::from(world.hero.feats.eased.unwrap_or(0)) * 1000.0;
    let told = match (world.lift, world.plight) {
        (Some(ride), _) => (100 + lift(ride)).into(),
        (None, Some(plight)) => (plight as u8 + 1).into(),
        (None, None) => 0.0,
    };
    told + eased + bests.sum::<f64>()
}

fn state(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let mut parts = relive(world);
    parts.retain(|(part, _)| *part != "clock");
    parts.push((
        "fluid",
        Variant::PackedByteArray(world.cells.water().to_vec()),
    ));
    parts.push(("backs", Variant::PackedByteArray(world.backs.to_vec())));
    parts.push(("loot", things(world)));
    parts.push(("graves", graves(world)));
    parts.push(("hero", Variant::String(hero(world))));
    parts
}

/// Место события в счёте. `denied` — постройка не далась.
fn kind(event: &Event, denied: bool) -> Option<usize> {
    Some(match event {
        Event::Struck { .. } => 0,
        Event::Broken { .. } => 1,
        Event::Dropped { .. } => 2,
        Event::Used { .. } => 3,
        Event::Foreign { .. } | Event::Turned { .. } if denied => 4,
        Event::Refused { .. } => 4,
        Event::Foreign { .. } => 5,
        Event::Turned { .. } => 6,
        Event::Stripped { .. } | Event::Clicked { .. } | Event::Rinsed { .. } => return None,
    })
}
