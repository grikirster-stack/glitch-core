//! Мир, записанный словами и числами: так же его описывает tools/load_reference.gd.
//! Общее для проверок `verify_load` и `verify_play`, каждая берёт не всё.
#![allow(dead_code)]

use mur_glitch_core::{
    beams::{Break, Delay, Device, Pulse, Seen, Segment, Signal},
    canvas::Rect,
    catalog::{self, Item, Machine, Tile},
    clockwork::Cmd,
    dna,
    drops::Drop,
    fair,
    godot::Variant,
    inventory::Stack,
    machines::Ladder,
    math::Vec2,
    night::Shadow,
    skills::Skills,
    sound::{Cue, Sound},
    terrain::{Biome, Lands, WIDTH},
    world::{
        work::{Cast, Deal, Job, Order},
        Barter, Building, ConsoleOp, FairAct, GameWorld, Guest, Letter, Load, Loot, Omen, Pay,
        Plant, Player, Press, PressState, Purse, RequestOp, Shut, Sister, Sower, Trade, Work,
        WorldId, STEP,
    },
    worldgen::{Cell, Place, PlantKind},
};
use std::collections::BTreeSet;

/// Игрок на ПК с навыками из выгрузки.
pub fn player(case: &Variant) -> Player {
    Player {
        hotbar: 10,
        skills: Skills(case.int("skills", 0)),
        auto_step: false,
    }
}

pub fn numbers<'a>(case: &'a Variant, key: &str) -> &'a [f64] {
    match case.get(key) {
        Some(Variant::PackedFloat64Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

pub fn floats<'a>(case: &'a Variant, key: &str) -> &'a [f32] {
    match case.get(key) {
        Some(Variant::PackedFloat32Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

/// Сверить всех теней кадра. Числа их идут подряд, сначала — сколько теней.
pub fn meet(when: &str, world: &GameWorld, shades: &mut &[f32]) -> bool {
    const SHADE: usize = 19;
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

/// Сверить всех ниндзя и звёздочки кадра (`_all_ninjas` в инструменте).
pub fn meet_ninjas(when: &str, world: &GameWorld, saved: &mut &[f64]) -> bool {
    let squad = world.ninjas.iter();
    let squad = squad.map(|ninja| with_rolls(ninja.numbers(), ninja.rolls()));
    let stars = world.stars.iter().map(|star| star.numbers());
    meet_all::<19>(when, "ниндзя", squad, saved) & meet_all(when, "звёздочка", stars, saved)
}

/// Сверить всех диких червей кадра (`_all_wilds` в инструменте). Куда повернуть, им подсказывает случай, а
/// последние биты синуса у Godot на Windows и на Linux свои. Такую разницу прощаем, и дальше червь ползёт из
/// той же точки, что и в игре.
pub fn meet_wilds(when: &str, world: &mut GameWorld, saved: &mut &[f64]) -> bool {
    const WILD: usize = 28;
    /// Где голова, куда она смотрит и где кончается хвост.
    const PLACES: [(usize, f64); 6] = [
        (1, 1e-3),
        (2, 1e-3),
        (3, 1e-6),
        (4, 1e-6),
        (8, 1e-3),
        (9, 1e-3),
    ];
    let godot = saved[1..].as_chunks::<WILD>().0;
    let mut wilds = Vec::new();
    for (i, worm) in world.wilds.iter_mut().enumerate() {
        let mut rust = with_rolls::<27, WILD>(worm.numbers(), worm.rolls());
        if let Some(godot) = godot.get(i).filter(|_| i < saved[0] as usize) {
            for (place, slack) in PLACES {
                if (rust[place] - godot[place]).abs() < slack {
                    rust[place] = godot[place];
                }
            }
        }
        let [_, x, y, right, down, ..] = rust;
        (worm.position, worm.dir) = (Vec2::new(x, y), Vec2::new(right, down));
        wilds.push(rust);
    }
    meet_all(when, "дикий червь", wilds.into_iter(), saved)
}

/// Числа и младшие биты своего случая.
fn with_rolls<const N: usize, const M: usize>(numbers: [f64; N], rolls: i64) -> [f64; M] {
    const { assert!(M == N + 1) };
    let last = (rolls & 0xFF_FFFF) as f64;
    core::array::from_fn(|i| numbers.get(i).copied().unwrap_or(last))
}

/// Сверить всех таких жителей мира. Числа их идут подряд, сначала — сколько жителей.
fn meet_all<const N: usize>(
    when: &str,
    name: &str,
    rust: impl Iterator<Item = [f64; N]>,
    saved: &mut &[f64],
) -> bool {
    let (count, rest) = saved.split_first().unwrap();
    let (godot, rest) = rest.split_at(*count as usize * N);
    *saved = rest;
    let (godot, rust) = (godot.as_chunks::<N>().0, rust.collect::<Vec<_>>());
    if godot.len() != rust.len() {
        eprintln!("{when}, {name}: {} и {}", godot.len(), rust.len());
    }
    let pairs = godot.iter().zip(&rust).enumerate();
    let wrong = pairs.filter(|(_, (godot, rust))| godot != rust);
    let wrong = wrong.inspect(|(i, (godot, rust))| {
        eprintln!("{when}, {name} {i}\n  Godot {godot:?}\n  Rust  {rust:?}");
    });
    wrong.count() == 0 && godot.len() == rust.len()
}

/// Позвать тень, как инструмент: место и номер вида.
pub fn beckon(world: &mut GameWorld, order: &[Variant]) {
    let Variant::Vector2i([x, y]) = order[1] else {
        panic!("место тени {:?}", order[1]);
    };
    let kind = order[2].as_int().unwrap() as usize;
    world.beckon(Cell { x, y }, Shadow::ALL[kind]);
}

/// Когда клюнет у героя, в игре решает случай. Берём, как вышло там, но только у того, кто закинул на
/// этом шаге: `cast` — удочки, где поплавок был на воде и раньше.
fn share_bites(world: &mut GameWorld, saved: &[f64], cast: &mut BTreeSet<Cell>) {
    let mut from = 0;
    for building in &mut world.buildings {
        from += match &mut building.work {
            Work::Pail(_) => 1,
            Work::Mail(_) => 2,
            Work::Place(place) => match &mut place.job {
                Job::Rod(rod) => {
                    let is_new = matches!(rod.cast, Cast::Waits(_)) && cast.insert(building.cell);
                    match &mut rod.cast {
                        Cast::Waits(left) if is_new && saved[from + 3] == 1.0 => {
                            let godot = saved[from + 4];
                            let ratio = (godot + STEP) / (*left + STEP);
                            // Случай меняет время на треть в обе стороны.
                            assert!(
                                (0.53..1.87).contains(&ratio),
                                "клюнет через {godot} и {left}"
                            );
                            *left = godot;
                        }
                        Cast::Waits(_) => {}
                        Cast::Idle | Cast::Bites(_) => _ = cast.remove(&building.cell),
                    }
                    6
                }
                // Сколько человек в очереди, записано перед ними.
                Job::Stall(_) => 5 + 4 * saved[from + 4] as usize,
                _ => 3,
            },
            _ => 0,
        };
    }
}

/// Сверить работников и копилки кадра (`_note_frame` в инструменте).
pub fn meet_workers(
    when: &str,
    world: &mut GameWorld,
    saved: &mut &[f64],
    cast: &mut BTreeSet<Cell>,
) -> bool {
    share_bites(world, saved, cast);
    let mut same = true;
    for (i, building) in world.buildings.iter().enumerate() {
        let rust = match &building.work {
            Work::Pail(pail) => {
                let [fish, _, level, robbed, day, _] = pail.numbers();
                let robbed = if day == world.clock.day { robbed } else { 0 };
                let locked = i64::from(world.is_pail_locked(i));
                vec![(fish + level * 100 + locked * 1000 + robbed * 10000) as f64]
            }
            Work::Mail(pad) => {
                let [service, away, till] = [pad.service as i32, pad.away.into(), pad.till];
                vec![(service * 1000 + away * 500 + till).into(), pad.flight]
            }
            Work::Place(place) => {
                let numbers = place.numbers();
                let [duty, why, ..] = numbers.map(|number| number as u32);
                let order = match world.beams.placed()[i].device {
                    Device::Order(seen) => seen.last,
                    _ => 0,
                };
                let mut code = duty | why << 3 | u32::from(place.joy > 0.0) << 11;
                code |= u32::from(order) << 12;
                let mut at = Vec2::default();
                if let Some(cat) = place.worker {
                    let stand = place.stand;
                    code |= u32::from(cat.name + 1) << 15 | u32::from(cat.stars) << 20;
                    code |= u32::from(stand.facing > 0) << 7 | u32::from(stand.walks) << 8;
                    code |= u32::from(stand.smokes) << 9 | u32::from(stand.climbs) << 10;
                    at = stand.at;
                }
                let mut row = vec![code.into(), numbers[6], at.x() * 4096.0 + at.y()];
                if let Job::Rod(rod) = &place.job {
                    let (cast, left) = match rod.cast {
                        Cast::Idle => (0.0, 0.0),
                        Cast::Waits(left) => (1.0, left),
                        Cast::Bites(left) => (2.0, left),
                    };
                    row.extend([cast, left, rod.splash]);
                }
                if let Job::Stall(stall) = &place.job {
                    row.extend([f64::from(stall.trade as u8), stall.queue.len() as f64]);
                    row.extend(stall.guests().flat_map(|(guest, spot)| {
                        let seen = u8::from(spot.is_shown) + 2 * u8::from(spot.is_smoke);
                        [
                            f64::from(guest.step as u8) * 100.0 + f64::from(guest.who),
                            guest.patience,
                            spot.at.x() * 4096.0 + spot.at.y(),
                            seen.into(),
                        ]
                    }));
                }
                row
            }
            _ => continue,
        };
        let (godot, rest) = saved.split_at(rust.len().min(saved.len()));
        *saved = rest;
        if godot != rust {
            let kind = building.kind;
            eprintln!(
                "{when}, {kind:?} {i}\n  Godot {}\n  Rust  {}",
                worker(godot),
                worker(&rust)
            );
            same = false;
        }
    }
    same
}

/// Числа работника словами.
fn worker(numbers: &[f64]) -> String {
    let &[code, timer, at, ref own @ ..] = numbers else {
        return format!("{numbers:?}");
    };
    let bits = |from: u32, count: u32| code as u32 >> from & ((1 << count) - 1);
    let (x, y) = ((at / 4096.0).round(), at - (at / 4096.0).round() * 4096.0);
    format!(
        "дело {} причина {}, лицом {} идёт {} дым {} лезет {}, сердечко {}, приказ {}, имя {} \
         звёзд {}, таймер {timer}, ноги {x} {y}, поплавок или очередь {own:?}",
        bits(0, 3),
        bits(3, 4),
        bits(7, 1),
        bits(8, 1),
        bits(9, 1),
        bits(10, 1),
        bits(11, 1),
        bits(12, 3),
        bits(15, 5),
        bits(20, 2),
    )
}

/// Что игра ответила на выбор образца или заказа.
fn answer(act: &[Variant], at: usize, said: &str) {
    assert_eq!(act[at].as_str(), Some(said), "ответ на {:?}", &act[..at]);
}

/// Нажать строку-кнопку доски. Что игра ответила, лежит с места `at`: вышло ли и какими словами.
fn buy(world: &mut GameWorld, deal: Deal, act: &[Variant], at: usize) {
    let (is_done, words) = match world.make_deal(deal) {
        None => (false, String::new()),
        Some(Ok(words)) => (true, words),
        Some(Err(words)) => (false, words),
    };
    assert_eq!(act[at].as_int(), Some(is_done.into()), "{words}, {act:?}");
    answer(act, at + 1, &words);
}

/// Из чего она предлагала выбрать.
fn offer(act: &[Variant], at: usize, choices: &[Item]) {
    let godot = act[at].as_array().unwrap().iter();
    let godot: Vec<i64> = godot.filter_map(Variant::as_int).collect();
    let rust: Vec<i64> = choices.iter().map(|item| item.0.into()).collect();
    assert_eq!(godot, rust, "список для {:?}", &act[..3]);
}

/// Что лесорубы несут, в игре отчасти решает случай: он даёт второе семечко. Берём, как вышло.
pub fn share_luck(world: &mut GameWorld, expected: &Variant) {
    for row in expected.list("luck") {
        let [place, carried] = row.as_array().unwrap() else {
            panic!("не ноша, а {row:?}");
        };
        let carried = carried.as_array().unwrap().iter().map(|row| {
            let row = row.as_array().unwrap();
            let [id, count] = [0, 1].map(|i| row[i].as_int().unwrap());
            Stack::new(Item(id as u16), count as u32)
        });
        let godot: Vec<Stack> = carried.collect();
        let building = &mut world.buildings[place.as_int().unwrap() as usize];
        let Work::Place(place) = &mut building.work else {
            panic!("не рабочее место: {:?}", building.kind);
        };
        let Job::Lumber(lumber) = &mut place.job else {
            panic!("не пенёк: {:?}", place.job);
        };
        // Одна ноша длиннее другой ровно на семечко.
        let spare = |long: &[Stack], short: &[Stack]| {
            let mut seeds = (1..long.len()).filter(|&i| long[i].count == 1);
            seeds.any(|i| [&long[..i], &long[i + 1..]].concat() == short)
        };
        if spare(&godot, &lumber.cargo) || spare(&lumber.cargo, &godot) {
            lumber.cargo = godot;
        }
    }
}

/// Сверить, что игра говорит о каждом месте и о каждом заказе (`_talk` в инструменте).
pub fn compare_talk(when: &str, expected: &Variant, world: &GameWorld) -> usize {
    let talks = |&i: &usize| world.workplace(i).is_some() || world.mail_pad(i).is_some();
    let places = (0..world.buildings.len()).filter(talks);
    let mut wrong = 0;
    let rows = expected.list("talk");
    let places: Vec<usize> = places.collect();
    assert_eq!(rows.len(), places.len(), "{when}: рабочих мест");
    for (row, i) in rows.iter().zip(places) {
        let words = row.as_array().unwrap().iter().filter_map(Variant::as_str);
        let godot: Vec<&str> = words.collect();
        let note = world.note_over(i).unwrap_or_default();
        let mut rust = match world.pad_hint(i) {
            Some(hint) => vec![hint],
            None => vec![world.place_status(i), note.to_owned()],
        };
        if let Some(orders) = world.buildings[i].orders() {
            rust.push(world.orders_line(i));
            let trouble = |order: &Order| world.order_trouble(i, order.item).unwrap_or_default();
            rust.extend(orders.rows.iter().flatten().map(trouble));
        }
        if world.stall(i).is_some() {
            rust.push(world.place_hint(i).unwrap_or_default());
        }
        if godot != rust {
            let kind = world.buildings[i].kind;
            eprintln!("{when}, {kind:?} {i} говорит\n  Godot {godot:?}\n  Rust  {rust:?}");
            wrong += 1;
        }
    }
    wrong
}

/// Сверить норы и кормушки кадра (`_note_frame` в worm_reference.gd).
pub fn meet_homes(when: &str, world: &GameWorld, saved: &mut &[f64]) -> bool {
    let mut same = true;
    for (i, building) in world.buildings.iter().enumerate() {
        let rust = match &building.work {
            Work::Burrow(home) => home.numbers().to_vec(),
            Work::Feeder(feeder) => feeder.numbers().to_vec(),
            _ => continue,
        };
        let (godot, rest) = saved.split_at(rust.len().min(saved.len()));
        *saved = rest;
        if godot != rust {
            let kind = building.kind;
            eprintln!("{when}, {kind:?} {i}\n  Godot {godot:?}\n  Rust  {rust:?}");
            same = false;
        }
    }
    same
}

/// Сверить, что игра говорит о норах и кормушках (`_pet_words` в worm_reference.gd).
pub fn compare_pets(when: &str, expected: &Variant, world: &GameWorld) -> usize {
    let mut wrong = 0;
    let mut godot = expected.list("pets").iter();
    for (i, building) in world.buildings.iter().enumerate() {
        let Some(hint) = world.pet_hint(i) else {
            continue;
        };
        let mut rust = vec![hint];
        if let Work::Burrow(home) = &building.work {
            let status = home.worm.as_ref().and(world.pet_status(i));
            let miss = world.worm_feeder(i).and_then(|n| world.bypass_words(n));
            rust.extend([status, miss].map(Option::unwrap_or_default));
        }
        let words = godot.next().and_then(Variant::as_array).unwrap();
        let words: Vec<&str> = words.iter().filter_map(Variant::as_str).collect();
        if words != rust {
            let kind = building.kind;
            eprintln!("{when}, {kind:?} {i} говорит\n  Godot {words:?}\n  Rust  {rust:?}");
            wrong += 1;
        }
    }
    assert!(godot.next().is_none(), "{when}: нор и кормушек больше");
    wrong
}

/// Сверить груз гондол и ждут ли его на их линиях (`_freight` в инструменте).
pub fn compare_freight(when: &str, expected: &Variant, world: &GameWorld) -> usize {
    let rust = world.cable.cabins.iter().map(|cabin| {
        let cargo = world.cargo_brief(cabin).unwrap_or_default();
        let waits = world.buildings.iter().any(|pylon| {
            let hangs = world.cable.cabin_on_line(pylon.cell);
            hangs.is_some_and(|other| other.id == cabin.id) && world.has_freight(pylon.cell)
        });
        format!("{cargo} {waits}")
    });
    let rust: Vec<String> = rust.collect();
    let godot = expected
        .list("freight")
        .iter()
        .map(|row| match row.as_array() {
            Some([Variant::String(cargo), Variant::Bool(waits)]) => format!("{cargo} {waits}"),
            other => panic!("не груз, а {other:?}"),
        });
    let godot: Vec<String> = godot.collect();
    if godot != rust {
        eprintln!("{when}, груз\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    usize::from(godot != rust)
}

/// Сверить таблички над постройками: где их рамки и на сколько они подняты (`_plates`).
pub fn compare_plates(when: &str, expected: &Variant, world: &GameWorld) -> usize {
    let mut ladder = Ladder::new(world);
    let rust = (0..world.buildings.len()).filter_map(|i| {
        let (plate, lift) = ladder.plate(i)?;
        let Rect { x, y, w, .. } = plate.area();
        Some([x, y, w, lift].map(f64::from))
    });
    let rust: Vec<[f64; 4]> = rust.collect();
    let godot = numbers(expected, "plates").as_chunks::<4>().0;
    if godot != rust {
        eprintln!("{when}, таблички\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    usize::from(godot != rust)
}

/// Что случилось во дворе в начале секунды (`_happen` в инструменте).
pub fn happen(world: &mut GameWorld, act: &Variant) {
    let act = act.as_array().unwrap();
    let number = |i: usize| act[i].as_int().unwrap();
    let place = |i: usize| match act[i] {
        Variant::Vector2([x, y]) => Vec2 { x, y },
        ref other => panic!("не точка, а {other:?}"),
    };
    match act[0].as_str().unwrap() {
        "clock" => world.clock.time = act[1].as_float().unwrap(),
        "hire" => _ = world.hire(place(1)),
        "tile" => world.set_tile(number(1) as i32, number(2) as i32, number(3) as u8),
        "chest" => {
            let slots = act[2].as_array().unwrap().iter().map(|slot| {
                let slot = slot.as_array().unwrap();
                let [id, count] = [0, 1].map(|i| slot[i].as_int().unwrap());
                Stack::new(Item(id as u16), count as u32)
            });
            let chest = world.buildings[number(1) as usize].chest.as_mut().unwrap();
            chest.slots = slots.collect::<Vec<_>>().try_into().unwrap();
        }
        "sample" => {
            let i = number(1) as usize;
            let choices = world.sample_choices(i);
            answer(act, 3, &world.choose_sample(i, Item(number(2) as u16)));
            offer(act, 4, &choices);
        }
        "step" => {
            let more = matches!(act[3], Variant::Bool(true));
            let said = world.step_order(number(1) as usize, number(2) as usize, more);
            answer(act, 4, &said);
        }
        "order" => {
            let (i, row) = (number(1) as usize, number(2) as usize);
            let choices = world.order_choices(i, row);
            answer(act, 4, &world.choose_order(i, row, Item(number(3) as u16)));
            offer(act, 5, &choices);
        }
        "fruit" => world.plants[number(1) as usize].fruit = number(2) as u8,
        "stock" => {
            let water = &mut world.waters.list[number(1) as usize];
            [water.fish, water.fed] = [2, 3].map(|i| act[i].as_float().unwrap());
        }
        "return" => world.critters.list[number(1) as usize].gone = act[2].as_float().unwrap(),
        "bag" => {
            let stack = Stack::new(Item(number(2) as u16), number(3) as u32);
            world.bag.slots[number(1) as usize] = stack;
        }
        "hurry" => {
            let [next, left] = [2, 3].map(|i| act[i].as_float().unwrap());
            let building = &mut world.buildings[number(1) as usize];
            let Work::Place(place) = &mut building.work else {
                panic!("не рабочее место: {:?}", building.kind);
            };
            let Job::Stall(stall) = &mut place.job else {
                panic!("не прилавок: {:?}", place.job);
            };
            stall.next = next;
            if left >= 0.0 {
                stall.queue[0].patience = left;
            }
        }
        "worm" => {
            let Work::Burrow(home) = &mut world.buildings[number(1) as usize].work else {
                panic!("не нора: {act:?}");
            };
            home.worm.as_mut().unwrap().timer = act[2].as_float().unwrap();
        }
        "treats" => {
            let Work::Feeder(feeder) = &mut world.buildings[number(1) as usize].work else {
                panic!("не кормушка: {act:?}");
            };
            let treats = act[2]
                .as_array()
                .unwrap()
                .iter()
                .filter_map(Variant::as_int);
            feeder.stock = treats.map(|id| Item(id as u16)).collect();
        }
        "ask" | "keep" => {
            let cargo = number(2) as usize;
            let op = match act[3] {
                Variant::Bool(up) => RequestOp::Keep { cargo, up },
                _ => RequestOp::Ask(cargo),
            };
            let cell = world.buildings[number(1) as usize].cell;
            let words = world.edit_request(cell, op).unwrap();
            answer(act, act.len() - 1, &words);
        }
        "press" => world.flip(number(1) as usize),
        "fish" => {
            let Work::Pail(pail) = &mut world.buildings[number(1) as usize].work else {
                panic!("не копилка: {act:?}");
            };
            pail.fish = number(2) as i32;
        }
        "way" => {
            let rows = world.calls.board.sections.iter();
            let rows = rows.flat_map(|section| &section.rows);
            let mut rows = rows.filter(|row| row.cell.is_some());
            let row = rows.nth(number(1) as usize).unwrap().clone();
            world.show_way(&row);
        }
        "feast" => buy(world, Deal::Feast, act, 1),
        "fair" => {
            let target = number(2);
            let id = target as fair::Id;
            let deed = match number(1) {
                1 => FairAct::Join,
                3 => FairAct::Focus(fair::Lane::ALL[target as usize]),
                4 => FairAct::Invite(id),
                5 => FairAct::Accept(id),
                6 => FairAct::Peace(id),
                7 => FairAct::Trade,
                8 => FairAct::Raid(id),
                9 => FairAct::AllowRaids(target == 1),
                other => panic!("дела {other} на ярмарке нет"),
            };
            buy(world, Deal::Fair(deed), act, 3);
        }
        "teach" => {
            let [name, stars] = [number(1) & 15, number(1) >> 4].map(|part| part as u8);
            buy(world, Deal::Lesson { name, stars }, act, 2);
        }
        "drop" => {
            let (item, count) = (Item(number(1) as u16), number(2) as u32);
            world.drops.toss(Stack::new(item, count), place(3));
            world.drops.list.last_mut().unwrap().velocity = place(4);
        }
        "attic" => {
            let caches = world.land.sky_cache.iter();
            let chest = caches.map(|cache| cache.chest).next();
            world.open_bag(chest);
        }
        "break" => {
            let lying = world.drops.list.len();
            world.damage(number(1) as usize, 1e6, 1.0);
            land(world, lying, act.get(2));
        }
        "stand" => {
            world.hero.position = place(1);
            world.hero.velocity = Vec2::default();
        }
        "console" => command(world, act),
        "worlds" => world.sisters = act[1].as_array().unwrap().iter().map(sister).collect(),
        "paid" => {
            let goods = goods(&act[3]);
            let pay = goods.first().map(|&(item, count)| Pay::Goods(item, count));
            world.open_letter(&Letter {
                from: WorldId::named(act[1].as_str().unwrap()).unwrap(),
                title: act[2].as_str().unwrap().into(),
                load: Load::Payment(0, pay.unwrap_or(Pay::Fish(number(4) as i32))),
            });
        }
        "ball" => {
            let ball = &mut world.balls.list[number(1) as usize];
            (ball.position, ball.velocity) = (place(2), Vec2::default());
        }
        other => panic!("{other} неизвестно"),
    }
}

fn goods(rows: &Variant) -> Vec<(Item, u32)> {
    let row = |row: &Variant| {
        let row = row.as_array().unwrap();
        let [item, count] = [0, 1].map(|i| row[i].as_int().unwrap());
        (Item(item as u16), count as u32)
    };
    rows.as_array().unwrap().iter().map(row).collect()
}

/// Соседний мир, каким его написал mail_reference.gd.
fn sister(row: &Variant) -> Sister {
    let row = row.as_array().unwrap();
    let words = |i: usize| row[i].as_str().unwrap();
    let mut lands = Biome::ALL.into_iter();
    Sister {
        id: WorldId::named(words(0)).unwrap(),
        name: words(1).into(),
        biome: lands.find(|land| land.id() == words(2)).unwrap(),
        hosts: Vec::new(),
        port: 1,
        players: 0,
        seats: 8,
        rests: (!matches!(row[3], Variant::Bool(true))).then_some(Shut::Asleep),
        trade: Trade {
            keeper: words(4).into(),
            asks: goods(&row[5]),
            gives: goods(&row[6]),
        },
        news: Default::default(),
    }
}

/// Посылки в другие миры за эту секунду. Счёт сошедшихся — второй.
pub fn compare_parcels(when: &str, expected: &Variant, world: &mut GameWorld) -> (usize, usize) {
    let sent = std::mem::take(&mut world.outbox).into_iter();
    let sent = sent.map(|(to, load)| {
        let Load::Parcel { nick, goods, back } = load else {
            panic!("не посылка: {load:?}");
        };
        let mut row = vec![to.as_str().into(), nick.as_str().into()];
        let mut numbers: Vec<i64> = vec![goods.0 .0.into(), goods.1.into()];
        if let Some((uid, Barter { item, count, fish })) = back {
            numbers.extend([uid, item.0.into(), count.into(), fish.into()]);
        }
        row.extend(numbers.into_iter().map(Variant::Int));
        Variant::Array(row)
    });
    let sent: Vec<Variant> = sent.collect();
    let godot = expected.list("parcels");
    if godot != sent {
        eprintln!("{when}, посылки\n  Godot {godot:?}\n  Rust  {sent:?}");
    }
    (usize::from(godot != sent), sent.len())
}

/// Команда из окна пульта и что на неё ответили (`_ask` в clockwork_reference.gd).
fn command(world: &mut GameWorld, act: &[Variant]) {
    let number = |i: usize| act[i].as_int().unwrap();
    let place = |i: usize| number(i) as usize;
    let Variant::Vector2i([x, y]) = act[1] else {
        panic!("не клетка: {act:?}");
    };
    let op = match act[2].as_str().unwrap() {
        "add" => ConsoleOp::Add(place(3), Cmd::numbered(number(4)).unwrap()),
        "erase" => ConsoleOp::Erase(place(3)),
        "times" => ConsoleOp::Repeat(place(3), number(4) as u8),
        "clear" => ConsoleOp::Clear,
        "load" => ConsoleOp::Load(act[3].as_bytes().unwrap().try_into().unwrap()),
        "run" => ConsoleOp::Run,
        "stop" => ConsoleOp::Stop,
        "home" => ConsoleOp::Home,
        "slow" => ConsoleOp::Slow(number(3) == 1),
        "want" => ConsoleOp::Want(Item(number(3) as u16)),
        other => panic!("окно пульта не умеет {other}"),
    };
    let lying = world.drops.list.len();
    let words = world
        .adjust_console(Cell { x, y }, op)
        .expect("пульт на месте");
    answer(act, act.len() - 2, &words);
    land(world, lying, act.last());
}

/// Вещи, которые выпали с номера `lying`, подпрыгнут туда же, куда в игре.
fn land(world: &mut GameWorld, lying: usize, tosses: Option<&Variant>) {
    let Some(Variant::PackedFloat64Array(tosses)) = tosses else {
        panic!("куда подпрыгнуло, не записано");
    };
    let mut tosses = tosses.as_chunks().0.iter();
    let fresh = world.drops.list[lying..].iter_mut();
    fresh.for_each(|drop| settle(drop, tosses.next()));
    assert_eq!(tosses.count(), 0, "в игре выпало больше вещей");
}

/// Останется ли от постройки, которую сломала тень, предмет, решает случай. Инструмент такие
/// предметы убирает, уберём и мы. Постройку из раздатчика, она ждёт меньше, и ящик, который опрокинул
/// дикий червь, он не трогает: сломанный ящик трещит, а этот нет.
pub fn sweep_wrecks(world: &mut GameWorld) {
    let wrecked = |omen: &Omen| matches!(omen, Omen::Wrecked { .. });
    if world.taken.is_none() && world.omens.iter().any(wrecked) {
        let cracks = |cue: &Cue| cue.sound == Sound::Break && cue.volume == -6.0;
        let is_broken = world.ear.cues.iter().any(cracks);
        let catalog = &world.catalog;
        let by_chance = |drop: &Drop| {
            let item = drop.stack.item;
            matches!(catalog.item(item).place, catalog::Place::Machine(_))
                && (item != Item::REQUEST_BOX || is_broken)
        };
        let drops = &mut world.drops.list;
        drops.retain(|drop| drop.age > 0.0 || drop.delay <= 0.3 || !by_chance(drop));
    }
}

/// Друг из выгрузки. Где он стоит и что у него в рюкзаке, знает файл мира.
pub fn guest(case: &Variant) -> Guest {
    Guest {
        uid: case.int("uid", 0),
        player: player(case),
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: sower(case),
        look: Some(case.int("look", 0) as u16),
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    }
}

/// Нашивка, окрас и ник котика из выгрузки (`_dress` в инструменте).
pub fn sower(case: &Variant) -> Sower {
    let coat = case.int("look", 0) as u8;
    Sower {
        dna: dna::patch(case.text("patch", "")).map_or(0, |patch| dna::of(&patch, coat)),
        coat: coat & 15,
        nick: case.text("nick", "").into(),
    }
}

/// Куда подпрыгнула новая вещь и два ли вышло семечка, в игре решает случай. Берём, как вышло
/// там.
pub fn settle(drop: &mut Drop, toss: Option<&[f64; 3]>) {
    let &[x, y, count] = toss.expect("в игре выпало меньше вещей");
    drop.velocity = Vec2::new(x, y);
    let count = count as u32;
    let lucky = PlantKind::from_seed(drop.stack.item).is_some() && (1..=2).contains(&count);
    if lucky && (1..=2).contains(&drop.stack.count) {
        drop.stack.count = count;
    }
    assert_eq!(drop.stack.count, count, "выпало {:?}", drop.stack);
}

pub fn compare(when: &str, expected: &Variant, parts: Vec<(&str, Variant)>) -> usize {
    let differs = |(part, actual): &(&str, Variant)| expected.get(part).expect(part) != actual;
    let wrong: Vec<_> = parts.into_iter().filter(differs).collect();
    for (part, actual) in &wrong {
        let places = differ(expected.get(part).unwrap(), actual);
        eprintln!("{when}, {part}: {places}");
    }
    wrong.len()
}

/// Сверить свет в клетках, где его измерила игра (`_lit` в инструменте).
pub fn compare_light(when: &str, case: &Variant, world: &GameWorld) -> usize {
    let [Variant::PackedInt32Array(places), Variant::PackedFloat64Array(power)] = case.list("lit")
    else {
        panic!("в выгрузке нет света");
    };
    let width = WIDTH as i32;
    let wrong = places.iter().zip(power).filter(|(place, godot)| {
        let (x, y) = (*place % width, *place / width);
        let rust = world.lights.at(x, y);
        let same = godot.to_bits() == rust.to_bits();
        if !same {
            eprintln!("{when}, свет в {x} {y}: {godot} и {rust}");
        }
        !same
    });
    wrong.count()
}

/// Усталость сверяет `verify_rest`, список шлюзов не читает и сама игра. А пряток в вентиляции и счётчика
/// данных в ней больше нет: в старых мирах их поля переходят из файла в файл.
const WAITING: [&str; 4] = [
    ".player.fatigue",
    ".player.hide_",
    ".game.research",
    ".world.airlocks",
];
/// То же у построек: счётчики маяка, которые никто не читает.
const MACHINES: [&str; 2] = [".heals", ".revealed"];

/// Поле, которое в двух файлах разное. `None` — его там нет.
struct Gap<'a> {
    path: String,
    godot: Option<&'a Variant>,
    rust: Option<&'a Variant>,
}

impl Gap<'_> {
    /// Так и задумано. `whole` — ядро обязано записать каждое поле, которое пишет игра.
    fn is_known(&self, whole: bool) -> bool {
        let machine = self.path.starts_with(".machines");
        let waiting = WAITING.iter().any(|known| self.path.starts_with(known))
            || machine && MACHINES.iter().any(|known| self.path.ends_with(known));
        waiting
            || match (self.godot, self.rust) {
                // Новой постройке ядро пишет не всё, остальное у неё пока пусто. И в книгах ярмарки
                // пустых отметок ядро не держит, а игра их обнуляет.
                (Some(godot), None) => {
                    let book = self.path.starts_with(".game.neighbor_fair")
                        || self.path.ends_with(".mail.drip_left");
                    !whole || (machine || book) && is_blank(godot)
                }
                // Сразу после загрузки игра до первого такта не знает, горел ли вход.
                (None, Some(_)) => self.path.ends_with(".beam_memory"),
                // Сид, от которого пошёл случай, игра не хранит, и в записке он лишний.
                (Some(godot), Some(rust)) if self.path.starts_with(".tech.fragments") => {
                    let note = |saved: &Variant| {
                        let (words, luck) = saved.as_str()?.split_once('\u{6}')?;
                        Some((words.to_owned(), luck.split_once(':')?.1.to_owned()))
                    };
                    note(godot).is_some() && note(godot) == note(rust)
                }
                _ => false,
            }
    }
}

/// Файл, который записала игра, деревом разделов.
pub fn tree(case: &Variant, key: &str) -> Variant {
    let file = case.get(key).and_then(Variant::as_bytes);
    file.and_then(Variant::decode).expect(key)
}

/// Сверить файл, который пишет ядро, с тем, что пишет игра (`Save.gather`). Не `whole` —
/// старый мир, где игра дописывает нули вместо полей, которых тогда не было, или новый,
/// где ядро пишет только то, что само умеет.
pub fn compare_save(when: &str, godot: Variant, world: &GameWorld, whole: bool) -> usize {
    compare_trees(when, godot, world.save(), whole)
}

/// То же, если файл ядра уже собран.
pub fn compare_trees(when: &str, mut godot: Variant, mut rust: Variant, whole: bool) -> usize {
    // Края, из которых улетели, игра держит в соседних файлах, а когда их записали, знают сами файлы.
    for section in ["parks", "parked"] {
        rust.set_or_drop(section, None::<Variant>);
    }
    // Вещи на земле и список виденного ядро хранит в своём порядке.
    for tree in [&mut godot, &mut rust] {
        sort(tree.get_mut("items").unwrap());
        let player = tree.get_mut("player").unwrap();
        sort(player.get_mut("seen").unwrap());
        if let Some(Variant::Dictionary(friends)) = tree.get_mut("players") {
            let friends = friends.0.iter_mut();
            let cats = friends.filter_map(|(_, entry)| entry.get_mut("state")?.get_mut("seen"));
            cats.for_each(sort);
        }
    }
    let game = godot.get_mut("game").unwrap();
    // Список плодов другой длины игра не читает, а пустой значит, что все плоды на местах.
    if game.list("flora").len() != game.list("plants").len() {
        for tree in [&mut godot, &mut rust] {
            tree.get_mut("game").unwrap().set("flora", Variant::Nil);
        }
    }
    let mut gaps = Vec::new();
    diverge(String::new(), &godot, &rust, &mut gaps);
    gaps.retain(|gap| !gap.is_known(whole));
    let short = |value: Option<&Variant>| -> String {
        let text = value.map_or("нет".into(), |value| format!("{value:?}"));
        text.chars().take(160).collect()
    };
    for Gap { path, godot, rust } in gaps.iter().take(20) {
        eprintln!(
            "{when}, файл{path}\n  Godot {}\n  Rust  {}",
            short(*godot),
            short(*rust)
        );
    }
    gaps.len()
}

/// Сверить одну часть файла. Порядок полей в ней не важен, а пустые можно и не писать.
pub fn compare_part(when: &str, godot: &Variant, rust: &Variant) -> usize {
    let mut gaps = Vec::new();
    diverge(String::new(), godot, rust, &mut gaps);
    gaps.retain(|gap| gap.rust.is_some() || !gap.godot.is_some_and(is_blank));
    for Gap { path, godot, rust } in gaps.iter().take(12) {
        eprintln!("{when}{path}\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    gaps.len()
}

fn sort(list: &mut Variant) {
    if let Variant::Array(items) = list {
        items.sort_by_key(|item| format!("{item:?}"));
    }
}

fn is_blank(value: &Variant) -> bool {
    match value {
        Variant::Dictionary(fields) => fields.0.is_empty(),
        Variant::Array(items) => items.is_empty(),
        _ => value.as_float() == Some(0.0),
    }
}

fn diverge<'a>(path: String, godot: &'a Variant, rust: &'a Variant, gaps: &mut Vec<Gap<'a>>) {
    match (godot, rust) {
        (Variant::Dictionary(a), Variant::Dictionary(b)) => {
            let named = |key: &Variant| match key.as_str() {
                Some(name) => format!("{path}.{name}"),
                None => format!("{path}.{key:?}"),
            };
            for (key, godot) in &a.0 {
                match b.0.iter().find(|(other, _)| other == key) {
                    Some((_, rust)) => diverge(named(key), godot, rust, gaps),
                    None => gaps.push(Gap {
                        path: named(key),
                        godot: Some(godot),
                        rust: None,
                    }),
                }
            }
            let extra =
                b.0.iter()
                    .filter(|(key, _)| !a.0.iter().any(|(other, _)| other == key));
            gaps.extend(extra.map(|(key, rust)| Gap {
                path: named(key),
                godot: None,
                rust: Some(rust),
            }));
        }
        (Variant::Array(a), Variant::Array(b)) if a.len() == b.len() => {
            for (i, (godot, rust)) in a.iter().zip(b).enumerate() {
                diverge(format!("{path}[{i}]"), godot, rust, gaps);
            }
        }
        _ if godot != rust => gaps.push(Gap {
            path,
            godot: Some(godot),
            rust: Some(rust),
        }),
        _ => {}
    }
}

/// Кадр в двух числах, как `_trace` в инструменте.
pub fn trace(world: &GameWorld) -> [i32; 2] {
    let gate = |i: usize| match world.buildings[i].kind {
        Machine::Lever | Machine::Button | Machine::Plate | Machine::Sensor => {
            matches!(
                world.beams.placed()[i].device,
                Device::Gate { open: true, .. }
            )
        }
        _ => false,
    };
    let numbers = (0..world.buildings.len()).filter(|&i| gate(i));
    let gates = numbers.map(|i| (i as i32 + 1).pow(2)).sum();
    let doors = world.cells.tiles().iter();
    let doors = doors
        .filter(|&&tile| tile == Tile::LIGHT_DOOR_OPEN.0)
        .count();
    [gates, (world.beams.segments().len() * 1000 + doors) as i32]
}

/// Что меняется, пока мир живёт.
pub fn relive(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let bytes = |layer: &[u8]| Variant::PackedByteArray(layer.to_vec());
    let clock = world.clock;
    let clock = format!("{} {} {}", clock.day, bits(clock.time), bits(clock.seconds));
    let buildings = lines(0..world.buildings.len(), |i| building(world, i));
    vec![
        ("clock", Variant::String(clock)),
        ("tiles", bytes(world.cells.tiles())),
        ("buildings", buildings),
        ("rays", rays(world)),
        ("explored", bytes(&world.explored)),
        ("plants", lines(&world.plants, plant)),
        ("waters", waters(world)),
        ("critters", critters(world)),
    ]
}

/// Рыба в озёрах и прудах, `_all_waters` в инструменте.
pub fn waters(world: &GameWorld) -> Variant {
    lines(&world.waters.list, |water| {
        let lake = water.lake.map_or(-1, |lake| lake as i64);
        let (fish, fed) = (bits(water.fish), bits(water.fed));
        let (cap, cells, owner) = (water.cap, water.cells, water.owner.unwrap_or(-1));
        let cell = cell(water.cell);
        format!("{cell}, {lake}, {fish} of {cap}, {cells}, fed {fed}, owner {owner}")
    })
}

/// Рыбки, рачки и таблички запаса, `_all_critters` в инструменте.
pub fn critters(world: &GameWorld) -> Variant {
    let life = &world.critters;
    let count = |count: usize| [count as f64];
    let list = life.list.iter().flat_map(|critter| critter.numbers());
    let labels = life.labels.iter().flat_map(|label| label.numbers());
    let numbers = count(life.list.len()).into_iter().chain(list);
    let numbers = numbers.chain(count(life.labels.len())).chain(labels);
    Variant::PackedFloat64Array(numbers.collect())
}

/// Где разошлись: первая строка текста или первый байт слоя.
pub fn differ(godot: &Variant, rust: &Variant) -> String {
    match (godot, rust) {
        (Variant::String(godot), Variant::String(rust)) => {
            let lines = godot.lines().zip(rust.lines()).enumerate();
            let first = lines.into_iter().find(|(_, (a, b))| a != b);
            let count = |text: &str| text.lines().count();
            first.map_or_else(
                || format!("строк {} и {}", count(godot), count(rust)),
                |(i, (a, b))| format!("строка {i}\n  Godot {a}\n  Rust  {b}"),
            )
        }
        (Variant::PackedByteArray(godot), Variant::PackedByteArray(rust)) => {
            let wrong = |i: &usize| godot.get(*i) != rust.get(*i);
            let all: Vec<_> = (0..godot.len().max(rust.len())).filter(wrong).collect();
            let i = all[0];
            let (x, y) = (i % WIDTH, i / WIDTH);
            let (a, b) = (godot.get(i), rust.get(i));
            format!("{} клеток, первая {x} {y}: {a:?} и {b:?}", all.len())
        }
        (Variant::PackedInt32Array(godot), Variant::PackedInt32Array(rust)) => {
            let first = godot.iter().zip(rust).position(|(a, b)| a != b);
            let from = first.unwrap_or(godot.len().min(rust.len()));
            let part =
                |numbers: &[i32]| format!("{:?}", &numbers[from..numbers.len().min(from + 8)]);
            let (a, b) = (godot.len(), rust.len());
            format!(
                "чисел {a} и {b}, с {from}: {} и {}",
                part(godot),
                part(rust)
            )
        }
        (Variant::PackedFloat64Array(godot), Variant::PackedFloat64Array(rust)) => {
            let first = godot.iter().zip(rust).position(|(a, b)| a != b);
            let from = first.unwrap_or(godot.len().min(rust.len()));
            let part =
                |numbers: &[f64]| format!("{:?}", &numbers[from..numbers.len().min(from + 12)]);
            let (a, b) = (godot.len(), rust.len());
            format!(
                "чисел {a} и {b}, с {from}\n  Godot {}\n  Rust  {}",
                part(godot),
                part(rust)
            )
        }
        _ => format!("{godot:?} и {rust:?}"),
    }
}

pub fn describe(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let bytes = |layer: &[u8]| Variant::PackedByteArray(layer.to_vec());
    let queue = world.cells.water_queue().iter().map(|&i| i as i32);
    vec![
        ("tiles", bytes(world.cells.tiles())),
        ("fluid", bytes(world.cells.water())),
        ("lava", bytes(world.cells.lava())),
        ("queue", Variant::PackedInt32Array(queue.collect())),
        ("explored", bytes(&world.explored)),
        ("backs", bytes(&world.backs)),
        ("surface", bytes(&world.land.surface)),
        ("walls", bytes(&world.walls)),
        ("places", Variant::String(places(world))),
        (
            "buildings",
            lines(0..world.buildings.len(), |i| building(world, i)),
        ),
        ("rays", rays(world)),
        ("plants", lines(&world.plants, plant)),
        ("loot", things(world)),
        ("hero", Variant::String(hero(world))),
    ]
}

fn lines<T>(items: impl IntoIterator<Item = T>, line: impl Fn(T) -> String) -> Variant {
    let lines: Vec<_> = items.into_iter().map(line).collect();
    Variant::String(lines.join("\n"))
}

/// Дробные числа — точными битами.
pub fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}

pub fn cell(Cell { x, y }: Cell) -> String {
    format!("{x} {y}")
}

fn point(Vec2 { x, y }: Vec2) -> String {
    format!("{} {}", bits(x.into()), bits(y.into()))
}

fn stack(stack: &Stack) -> String {
    let Item(id) = stack.item;
    if stack.is_empty() {
        "-".into()
    } else {
        format!("{id}×{} {}", stack.count, stack.dna)
    }
}

fn places(world: &GameWorld) -> String {
    let land = &world.land;
    let title = if world.title.is_empty() {
        "-"
    } else {
        &world.title
    };
    let village = land.village.as_ref().expect("деревня есть в каждом мире");
    let mode = match village.place {
        Place::Surface => 0,
        Place::Sky => 1,
        Place::Deep => 2,
    };
    let clock = world.clock;
    let mut out = vec![
        title.to_owned(),
        land.biome.id().to_owned(),
        land.seed.to_string(),
        format!(
            "day {}, {}, {}",
            clock.day,
            bits(clock.time),
            bits(clock.seconds)
        ),
        format!("camp {}", cell(land.camp)),
        format!("spawn {}", point(world.spawn)),
        format!(
            "village {mode} {}, star {}",
            cell(village.cell),
            cell(village.star)
        ),
        format!("sky {}", land.sky_cache.is_some()),
    ];
    for terminal in &land.terminals {
        out.push(format!(
            "terminal {}, {}",
            cell(terminal.cell),
            terminal.chapter.map_or(-1, i32::from)
        ));
    }
    out.extend(
        land.vents
            .iter()
            .map(|&vent| format!("vent {}", cell(vent))),
    );
    out.extend(
        land.houses
            .iter()
            .map(|lot| format!("house {}", cell(lot.cell))),
    );
    let lianas = land.lianas.iter();
    out.extend(lianas.map(|liana| format!("liana {} {}", cell(liana.top), liana.len)));
    out.join("\n")
}

fn building(world: &GameWorld, number: usize) -> String {
    let m: &Building = &world.buildings[number];
    let placed = &world.beams.placed()[number];
    let place = m.cell.y as usize * WIDTH + m.cell.x as usize;
    assert_eq!(
        placed.cell, place,
        "постройки и лучи идут под одними номерами"
    );
    let mut out = vec![
        format!(
            "{} {}, {}, hp {} {}, {} {}",
            m.kind.key(),
            cell(m.cell),
            placed.dir,
            bits(m.hp),
            bits(m.max_hp),
            bits(m.progress),
            bits(m.work_time)
        ),
        format!(
            "{} {} {} {} by {}",
            m.permanent, m.turn_free, m.kept, m.broken, m.builder
        ),
    ];
    if let Some(chest) = &m.chest {
        out.push(format!(
            "owner {} {}",
            chest.owner.unwrap_or(-1),
            chest.locked
        ));
        let slots = chest.slots.iter();
        out.extend(slots.map(|slot| format!("{} +{}", stack(slot), slot.crop)));
    }
    let state = match (m.kind, &placed.device) {
        (Machine::Pharos, Device::Wall { lit }) => vec![(*lit).into()],
        (Machine::SignalLamp, Device::Eye(seen)) => vec![seen.last.into(), seen.now.into()],
        (Machine::Dispenser | Machine::Launcher, Device::Eye(seen)) => {
            [seen.last, seen.now].map(|lit| (lit != 0).into()).to_vec()
        }
        (Machine::Pail, Device::Order(seen)) => [seen.last, seen.now]
            .map(|order| (order & 1).into())
            .to_vec(),
        (_, Device::Order(seen)) => vec![seen.last.into(), seen.now.into()],
        // Сколько света прошло сквозь них, игра не помнит.
        (Machine::Goal | Machine::Hoop, Device::Gate { open, .. }) => vec![(*open).into(), 0, 0],
        (_, device) => state(device),
    };
    if !state.is_empty() {
        let numbers: Vec<_> = state.iter().map(i64::to_string).collect();
        out.push(format!("beam {}", numbers.join(" ")));
    }
    if let Some(work) = work(m, &placed.device) {
        out.push(format!("work {work}"));
    }
    out.join("; ")
}

/// Чем занят пресс, словами его скрипта.
pub fn press_state(broken: bool, press: &Press) -> &'static str {
    match press.state() {
        _ if broken => "сломан",
        PressState::Idle => "Ждёт волокно",
        PressState::Working => "Прессует",
        PressState::Full => "Выход полон",
        PressState::WrongSide => "Не та сторона",
    }
}

/// То же, что `_work` в инструменте.
fn work(m: &Building, device: &Device) -> Option<String> {
    Some(match (&m.work, device) {
        (Work::Barrel(barrel), _) => format!("{} {}", bits(barrel.water), barrel.open),
        (Work::Dispenser(dispenser), _) => {
            let (gift, empty, locked) = (dispenser.gift, dispenser.empty, dispenser.locked);
            let Item(waits) = dispenser.waits.unwrap_or_default();
            let flash = bits(dispenser.flash);
            format!("{gift} {empty} {locked} {waits} {flash}")
        }
        (Work::FlowerLamp(lamp), _) => lamp.petal.to_string(),
        (Work::Console(console), _) => {
            let numbers = console.numbers().into_iter();
            let numbers: Vec<_> = numbers.map(|number| bits(number).to_string()).collect();
            format!(
                "{}; {}; {:?}",
                numbers.join(" "),
                console.tape.text(),
                console.paint
            )
        }
        (Work::Goal(score) | Work::Hoop(score), _) => {
            let (flash, swish) = (bits(score.flash), bits(score.swish));
            let (hits, held) = score.marks();
            format!("{} {flash} {swish} {hits} {held}", score.count)
        }
        (Work::Oven(oven), _) => {
            let rows = |stock: &[Stack]| {
                let rows = stock.iter().map(|s| format!("{}×{}", s.item.0, s.count));
                rows.collect::<Vec<_>>().join(" ")
            };
            let (stock, in_work) = (rows(&oven.stock), rows(&oven.in_work));
            let (bake, inside) = (oven.bake as u8, oven.inside as u8);
            let (baking, job) = (oven.job.is_some(), bits(oven.job.unwrap_or(0.0)));
            format!("{stock}, {in_work}, {bake} {inside}, {baking} {job}")
        }
        (Work::Cauldron(cauldron), _) => {
            let ids = |gifts: &[Item]| gifts.iter().map(|gift| gift.0).collect::<Vec<_>>();
            let (pot, job) = (ids(&cauldron.pot), bits(cauldron.job.unwrap_or(0.0)));
            let last = cauldron.last.as_ref();
            let hits = last.map_or(-1, |last| i32::from(last.hits));
            let last = last.map_or(Vec::new(), |last| ids(&last.pot));
            let (brewing, puff) = (cauldron.job.is_some(), bits(cauldron.puff));
            format!("{pot:?}, {brewing} {job}, {last:?}, {hits}, {puff}")
        }
        (Work::Launcher(launcher), _) => bits(launcher.rest).to_string(),
        (Work::Bud(bud), _) => {
            let (grow, lead, colors) = (bits(bud.grow), bud.lead(), bud.colors());
            let (bloom, lit, harvests) = (bud.bloom, bud.lit, bud.harvests);
            format!("{grow} {bloom} {lit} {lead} {colors} {harvests}")
        }
        (Work::Press(press), _) => {
            let (batch, queued, panels) = (press.batch, press.queued, press.panels);
            let (job, flash) = (bits(press.job), bits(press.flash));
            let state = press_state(m.broken, press);
            format!("{batch} {queued} {job} {panels} {flash} {state}")
        }
        (Work::Siren(siren), _) => format!("{} {}", bits(siren.charge), siren.charging),
        (Work::SporeBed(bed), _) => format!("{} {} {}", bed.tray, bits(bed.grow), bed.lit),
        (Work::Burner(burner), _) => {
            let fuel: Vec<_> = burner.fuel.iter().map(stack).collect();
            let (left, color) = (bits(burner.left), burner.color);
            format!("{}, {left} {color} {}", fuel.join("; "), burner.enabled)
        }
        (Work::Ember(ember), _) => format!("{} {}", ember.coal, bits(ember.left)),
        (_, Device::Accumulator(store)) => bits(store.stored).to_string(),
        (Work::Button(left), _) => bits(*left).to_string(),
        (Work::Pharos(pharos), _) => {
            let (color, dome) = (pharos.color, bits(pharos.dome_hp));
            format!("{color} {} {dome}", pharos.dome_up)
        }
        (Work::Place(place), _) => {
            let (name, stars) = place.worker.map_or((0, 0), |cat| (cat.name + 1, cat.stars));
            let numbers = place.numbers().map(|number| bits(number).to_string());
            let (owner, nick) = (place.owner.unwrap_or(-1), &place.nick);
            let (numbers, details) = (numbers.join(" "), place.details());
            format!("{owner} «{nick}», {name} {stars}, {numbers}; {details:?}")
        }
        (Work::Mail(pad), _) => {
            let (owner, nick) = (pad.owner.unwrap_or(-1), &pad.nick);
            format!("{owner} «{nick}» {:?}", pad.numbers())
        }
        (Work::Pail(pail), _) => {
            let [fish, mail, level, robbed, day, held] = pail.numbers();
            let (owner, nick) = (pail.owner.unwrap_or(-1), &pail.nick);
            format!("{fish} {mail} {level}, {owner} «{nick}», {robbed} {day} {held}")
        }
        _ => return None,
    })
}

/// Луч одним числом, как у задержки: 64 — есть, сторона, цвет.
fn code(signal: Option<Signal>) -> i64 {
    signal.map_or(0, |s| 64 | i64::from(s.dir) << 3 | i64::from(s.color))
}

/// То же, что `_state` в инструменте.
fn state(device: &Device) -> Vec<i64> {
    let seen = |seen: &Seen| [i64::from(seen.last != 0), i64::from(seen.now != 0)];
    let colors = |seen: &Seen| [i64::from(seen.last), i64::from(seen.now)];
    let pulse = |pulse: &Pulse| {
        let known = [pulse.was_lit, pulse.primed].map(i64::from);
        [code(pulse.last), code(pulse.now), known[0], known[1]]
    };
    match device {
        Device::Burner { stopped, order, .. } => vec![(*stopped).into(), (*order).into()],
        Device::Mixer {
            colors: seen,
            reach,
            reach_now,
            ..
        } => [&colors(seen)[..], &[(*reach).into(), (*reach_now).into()]].concat(),
        Device::Glass { passed, .. } => colors(passed).to_vec(),
        Device::Shutter { side, passed, .. } => [colors(side), seen(passed)].concat(),
        Device::Gate { open, passed } | Device::Blinker { open, passed } => {
            [&[i64::from(*open)][..], &seen(passed)].concat()
        }
        Device::Delay(Delay {
            ring,
            head,
            last,
            now,
            out,
        }) => {
            let mut state = vec![code(*last), code(*now), code(*out), *head as i64];
            state.extend(ring.iter().map(|&signal| code(signal)));
            state
        }
        Device::Latch { on, out, input } => {
            let [last, now, was_lit, known] = pulse(input);
            let (color, dir) = (out.color.into(), out.dir.into());
            vec![(*on).into(), color, dir, last, now, was_lit, known]
        }
        Device::Start { input, .. } => {
            let lit = [
                input.last.is_some(),
                input.now.is_some(),
                input.was_lit,
                input.primed,
            ];
            lit.map(i64::from).to_vec()
        }
        Device::Counter {
            value,
            carry,
            out,
            input,
        } => {
            let [last, now, was_lit, recalled] = pulse(input);
            let (color, dir) = (out.color.into(), out.dir.into());
            let until = carry.unwrap_or(-1);
            vec![
                (*value).into(),
                until,
                color,
                dir,
                last,
                now,
                was_lit,
                recalled,
            ]
        }
        Device::Neuron {
            weights,
            threshold,
            firing,
            sides,
        } => {
            let mut state = vec![(*firing).into()];
            state.extend(colors(sides));
            state.extend(weights.map(i64::from));
            state.push((*threshold).into());
            state
        }
        Device::Accumulator(store) => {
            let [fed_last, fed_now] = seen(&store.fed);
            let color = store.color.into();
            vec![
                color,
                store.emitting.into(),
                fed_last,
                fed_now,
                store.fed.now.into(),
            ]
        }
        _ => Vec::new(),
    }
}

fn rays(world: &GameWorld) -> Variant {
    let mut out: Vec<i32> = Vec::new();
    for &Segment {
        from,
        to,
        dir,
        color,
        air,
        thin,
    } in world.beams.segments()
    {
        out.extend(from.into_iter().chain(to));
        out.extend([dir.into(), color.into(), air, thin.into()]);
    }
    out.push(-1);
    for &Break {
        cell, color, wall, ..
    } in world.beams.breaks()
    {
        out.extend([cell[0], cell[1], color.into(), wall.into()]);
    }
    out.push(-1);
    for (&cell, light) in world.beams.light() {
        out.extend([cell as i32, light.any.into(), light.strong.into()]);
    }
    Variant::PackedInt32Array(out)
}

fn plant(plant: &Plant) -> String {
    let kind = match plant.kind {
        PlantKind::Sakura => "sakura",
        PlantKind::Apple => "apple",
        PlantKind::Bush => "bush",
        PlantKind::Palm => "palm",
        PlantKind::Spruce => "spruce",
        PlantKind::Mushroom => "mushroom",
        PlantKind::Rubber => "rubber",
        PlantKind::Wheat => "wheat",
        PlantKind::Nest => "nest",
        PlantKind::Cow => "cow",
        PlantKind::Boletus => "boletus",
    };
    format!(
        "{kind} {}, {} {}, {}, dna {} «{}», fruit {} {}, {}, {} {}",
        cell(plant.ground),
        plant.anchor,
        plant.alive,
        bits(plant.born),
        plant.dna,
        plant.by,
        plant.fruit,
        bits(plant.ripe.into()),
        cell(plant.landing.unwrap_or(Cell { x: -1, y: -1 })),
        point(plant.root),
        plant.floats()
    )
}

/// Могилки словами, как `_all_graves` в инструменте.
pub fn graves(world: &GameWorld) -> Variant {
    let lines = world.graves.iter().map(|grave| {
        format!(
            "{} {} {} «{}» {}, {} {} {} {} {} {}, {}, {}",
            grave.cell.x,
            grave.cell.y,
            grave.spot.name(),
            grave.nick,
            grave.coat,
            grave.day,
            grave.cause,
            grave.flowers,
            grave.life,
            grave.seed,
            grave.depth,
            grave.carried,
            point(grave.at)
        )
    });
    Variant::String(lines.collect::<Vec<_>>().join("\n"))
}

/// Вещи на земле по алфавиту: мешки и чужое ядро держит отдельно от остальных.
pub fn things(world: &GameWorld) -> Variant {
    let common = world
        .drops
        .list
        .iter()
        .filter(|drop| !drop.stack.is_empty());
    let common = common.map(|&drop| Loot {
        drop,
        bag: Vec::new(),
        bag_owner: None,
    });
    let mut all: Vec<_> = common
        .chain(world.loot.iter().cloned())
        .map(|loot| thing(&loot))
        .collect();
    all.sort();
    Variant::String(all.join("\n"))
}

fn thing(loot: &Loot) -> String {
    let drop: &Drop = &loot.drop;
    let bag: Vec<_> = loot.bag.iter().map(stack).collect();
    let pin = drop.pin.map_or(String::new(), |(x, y)| {
        format!(" pin {}", cell(Cell { x, y }))
    });
    format!(
        "{}, {}, {}, {}, {} {} {}, bag {} [{}], {} {}{pin}",
        stack(&drop.stack),
        point(drop.position),
        point(drop.velocity),
        drop.grounded,
        bits(drop.age),
        !drop.keeps,
        bits(drop.delay),
        loot.bag_owner.unwrap_or(0),
        bag.join("; "),
        drop.thrown,
        drop.kept_for
    )
}

pub fn hero(world: &GameWorld) -> String {
    let (hero, bag, traits) = (&world.hero, &world.bag, &world.traits);
    let slots: Vec<_> = bag.slots.iter().map(stack).collect();
    let items = (0..Item::COUNT as u16).filter(|&id| bag.seen.contains(Item(id)));
    let seen: Vec<_> = items.map(|id| id.to_string()).collect();
    let gifts = [
        traits.speed,
        traits.jump,
        traits.swim,
        traits.air,
        traits.lava,
        traits.dig,
        traits.food,
        traits.magnet,
        traits.max_hp,
        traits.safe_fall,
    ];
    format!(
        "{}, {}, {} {}, hp {}, {} {}, air {}, gifts {}, slot {} of {} {}, [{}], seen {}",
        point(hero.position),
        point(hero.velocity),
        hero.on_ground,
        hero.facing,
        bits(hero.hp),
        bits(hero.invuln),
        bits(hero.regen),
        bits(hero.air),
        gifts.map(|gift| bits(gift).to_string()).join(" "),
        bag.selected,
        bag.hotbar(),
        bag.open(),
        slots.join("; "),
        seen.join(" ")
    )
}
