//! Сверка склада и котолёта со свежей выгрузкой tools/voyage_reference.gd: те же дела в том же мире,
//! и доска отвечает теми же словами.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{compare, compare_save, player, tree};
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::Biome,
    world::{GameWorld, Guide, Port, Sighting, Voyage},
    worldgen::Cell,
};
use std::collections::BTreeMap;

/// Ночной час, как в инструменте.
const NIGHT: f64 = 0.8;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/voyage.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/voyage_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let (mut failures, mut steps) = (0, 0);
    let mut heard = sounds::Heard::default();
    let mut done: BTreeMap<String, u32> = BTreeMap::new();
    for (number, case) in dump.list("worlds").iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        world.bell_only = true;
        let yard: Vec<Cell> = case.list("yard").iter().map(cell).collect();
        let title = format!("Мир {number}, {}", world.land.biome.id());
        let before = failures;
        for (count, step) in case.list("deeds").iter().enumerate() {
            let deed = step.get("deed").unwrap();
            let when = format!("{title}, дело {count} {deed:?}");
            world.ear.cues.clear();
            world.voyage.events.clear();
            world.said.clear();
            let reply = act(&mut world, &yard, deed);
            let name = format!(
                "{} «{}»",
                deed.text("do", ""),
                reply.split(':').next().unwrap()
            );
            *done.entry(name).or_insert(0) += 1;
            let mut noises = vec![heard.compare(&world.ear.cues, rows(step, "sounds"))];
            let mut parts = vec![("said", said(&mut world)), ("reply", text(reply))];
            let (mut cues, mut notes) = (Vec::new(), Vec::new());
            for _ in 0..step.int("wait", 0) {
                world.step();
                cues.append(&mut world.ear.cues);
                notes.extend(said(&mut world).as_array().unwrap().iter().cloned());
                steps += 1;
            }
            noises.push(heard.compare(&cues, rows(step, "noise")));
            parts.push(("notes", Variant::Array(notes)));
            parts.push(("store", store(&world)));
            let [chest, wallet] = [5, 9].map(|i: usize| step.list("window")[i].as_int().unwrap());
            parts.push(("window", window(&mut world, &yard, chest, wallet)));
            parts.push(("slots", slots(&world, &yard)));
            let land = step.list("lens")[0].as_int().unwrap();
            parts.push(("lens", lens(&mut world, land)));
            failures += compare(&when, step, parts);
            for noise in noises.into_iter().flatten() {
                eprintln!("{when}, {noise}");
                failures += 1;
            }
            if failures > before {
                break; // Дальше миры живут каждый по-своему.
            }
        }
        if failures == before {
            failures += compare_save(&title, tree(case, "lived"), &world, true);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let worlds = dump.list("worlds").len();
    println!("Склад и котолёт совпали: миров {worlds}, шагов {steps}, дел:");
    for (deed, count) in done {
        println!("  {deed} — {count}");
    }
    println!("Звуков {}: {:?}", heard.total(), heard.counts());
}

fn text(words: impl Into<String>) -> Variant {
    Variant::String(words.into())
}

fn rows<'a>(step: &'a Variant, key: &str) -> &'a [[f64; 5]] {
    sounds::rows(step.get(key).unwrap())
}

fn cell(saved: &Variant) -> Cell {
    match *saved {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("клетка {other:?}"),
    }
}

fn place(cell: Option<Cell>) -> Variant {
    let Cell { x, y } = cell.unwrap_or(Cell { x: -1, y: -1 });
    Variant::Vector2i([x, y])
}

fn land(name: &str) -> Biome {
    let mut lands = Biome::ALL.into_iter();
    lands.find(|land| land.id() == name).expect(name)
}

fn stack(saved: &Variant) -> Stack {
    let number = |i: usize| saved.as_array().unwrap()[i].as_int().unwrap();
    Stack::with_dna(Item(number(0) as u16), number(1) as u32, number(2))
}

/// Повторить дело и ответить теми же словами, что игра.
fn act(world: &mut GameWorld, yard: &[Cell], deed: &Variant) -> String {
    let number = |key| deed.int(key, 0);
    let chest = |world: &GameWorld| world.building_at(yard[number("chest") as usize]).unwrap();
    let at = |key| cell(deed.get(key).unwrap());
    let answer = match deed.text("do", "") {
        "put" => world.store_cargo(false),
        "send" => world.store_cargo(true),
        "build" => world.build_rocket(),
        "turn" => {
            let to = world.turn_course(number("step") as i32);
            let id = to.and_then(Port::land).map_or("", Biome::id);
            assert_eq!(id, deed.text("to", ""), "{deed:?}");
            to.map(|to| world.set_course(to))
        }
        "course" => Some(world.set_course(land(deed.text("to", "")))),
        "give" => {
            for given in deed.list("given") {
                let given = given.as_array().unwrap();
                let [item, count] = [0, 1].map(|i: usize| given[i].as_int().unwrap());
                let parcel = Stack::new(Item(item as u16), count as u32);
                world.bag.add(&world.catalog, parcel);
            }
            None
        }
        "slot" => {
            world.bag.slots[number("slot") as usize] = stack(deed.get("stack").unwrap());
            None
        }
        "chest" => {
            let i = chest(world);
            let chest = world.buildings[i].chest.as_mut().unwrap();
            for (slot, saved) in chest.slots.iter_mut().zip(deed.list("slots")) {
                *slot = stack(saved);
            }
            None
        }
        "lock" => {
            let i = chest(world);
            let chest = world.buildings[i].chest.as_mut().unwrap();
            chest.owner = Some(number("owner")).filter(|&owner| owner >= 0);
            chest.locked = deed.flag("stash", false);
            None
        }
        "move" => {
            let Some(&Variant::Vector2([x, y])) = deed.get("at") else {
                panic!("{deed:?}");
            };
            world.hero.position = Vec2 { x, y };
            None
        }
        "tile" => {
            let Cell { x, y } = at("cell");
            world.set_tile(x, y, number("tile") as u8);
            None
        }
        "take" => {
            let Cell { x, y } = at("cell");
            world.hero.position = center((x, y));
            let board = world.building_at(at("cell")).unwrap();
            world.pick_up(board).unwrap();
            None
        }
        "board" => {
            world.build(Machine::Storage, at("cell")).unwrap();
            None
        }
        "help" => {
            for (favor, level) in world.favors.iter_mut().zip(deed.list("favors")) {
                favor.level = level.as_int().unwrap();
            }
            None
        }
        "buy" => {
            let answer = world.buy_cargo(Item(number("item") as u16));
            let fell = std::mem::take(&mut world.drops.list)
                .into_iter()
                .map(|drop| {
                    let Stack { item, count, .. } = drop.stack;
                    Variant::Array(vec![item.0.into(), count.into()])
                });
            assert_eq!(fell.collect::<Vec<_>>(), deed.list("fell"), "{deed:?}");
            answer
        }
        "day" => {
            world.clock.day += 1;
            None
        }
        "rest" => None,
        other => panic!("неизвестное дело {other}"),
    };
    answer.map_or(String::new(), |answer| answer.words(world))
}

/// Что склад сказал сам. Чего уже хватает, каждый котик слышит о своём рюкзаке, и раньше остального.
fn said(world: &mut GameWorld) -> Variant {
    let mut words = std::mem::take(&mut world.said);
    words.retain(|words| words.contains("на груз хватит"));
    let events = std::mem::take(&mut world.voyage.events);
    words.extend(events.into_iter().map(|event| event.words(world)));
    Variant::Array(words.into_iter().map(text).collect())
}

/// Доска, готов ли груз, котолёт, куда летим и список, как `_store` в инструменте.
fn store(world: &GameWorld) -> Variant {
    let Voyage {
        board,
        ready,
        rocket,
        cargo,
        ..
    } = &world.voyage;
    let rocket = rocket.as_ref();
    let name = |land: Option<Biome>| text(land.map_or("", Biome::id));
    let lines = cargo.iter().map(|line| {
        let numbers = [line.item.0.into(), line.need, line.have];
        Variant::Array(numbers.map(|n| Variant::Int(n.into())).to_vec())
    });
    Variant::Array(vec![
        place(*board),
        Variant::Bool(*ready),
        place(rocket.map(|rocket| rocket.cell)),
        Variant::Float(rocket.map_or(0.0, |rocket| rocket.build)),
        name(rocket.and_then(|rocket| rocket.hold?.land())),
        name(world.destination()),
        Variant::Float(world.cargo_share()),
        Variant::Int(world.cargo_done() as i64),
        Variant::Array(lines.collect()),
    ])
}

/// Слова окна склада, кнопки в окне сундука и ценники с таким кошельком.
fn window(world: &mut GameWorld, yard: &[Cell], chest: i64, wallet: i64) -> Variant {
    let i = world.building_at(yard[chest as usize]).unwrap();
    let lines = world.voyage.cargo.iter();
    let prices = lines.map(|line| world.parcel_price(line.item).unwrap_or(0));
    let prices: Vec<u32> = prices.collect();
    let dearest = prices.iter().copied().max().filter(|&price| price > 0);
    world.purse.fish = Some(wallet);
    let refusal = dearest.and_then(|price| world.parcel_refusal(price));
    let refusal = refusal.map_or(String::new(), |answer| answer.words(world));
    world.purse.fish = None;
    let [head, blurb] = world.course_words();
    let (caption, hint, can) = world.board_button();
    Variant::Array(vec![
        text(head),
        text(blurb),
        text(caption),
        text(hint),
        Variant::Bool(can),
        Variant::Int(chest),
        text(world.packed_words(Some(i))),
        Variant::Bool(world.closes_cargo(i)),
        prices.into_iter().map(Variant::from).collect(),
        Variant::Int(wallet),
        text(refusal),
    ])
}

/// Что написано под линзой телескопа об этом краю, слова бортового компьютера и Звёздочки, днём и
/// ночью, и новости из писем.
fn lens(world: &mut GameWorld, number: i64) -> Variant {
    let land = Biome::ALL[number as usize];
    let by_day = world.guide_words(Guide::Stargazer, land);
    let hour = std::mem::replace(&mut world.clock.time, NIGHT);
    let by_night = world.guide_words(Guide::Stargazer, land);
    world.clock.time = hour;
    let Sighting {
        name,
        is_known,
        story,
        cargo,
        offer,
    } = world.sighting(land);
    let news = world.letter_news();
    let news = [news.breathes, news.knocks, news.is_cat].map(Variant::Bool);
    let choir = world.choir();
    Variant::Array(vec![
        Variant::Int(number),
        text(name),
        Variant::Bool(is_known),
        text(story),
        text(cargo),
        Variant::Bool(offer.is_some()),
        text(world.guide_words(Guide::Computer, land)),
        text(by_day),
        text(by_night),
        Variant::Array(news.to_vec()),
        Variant::Int(choir.voices.into()),
        Variant::Int(choir.newborn.unwrap_or(0).into()),
    ])
}

fn slots(world: &GameWorld, yard: &[Cell]) -> Variant {
    let chests = yard.iter().flat_map(|&cell| {
        let i = world.building_at(cell).unwrap();
        world.buildings[i].chest.as_ref().unwrap().slots
    });
    let slots = world.bag.slots.iter().copied().chain(chests);
    let numbers = slots.flat_map(|slot| [slot.item.0.into(), slot.count.into(), slot.dna]);
    Variant::PackedInt64Array(numbers.collect())
}
