//! Сверка открытия миров из файлов игры со свежей выгрузкой tools/load_reference.gd.
use mur_glitch_core::{
    beams::{Break, Delay, Device, Pulse, Seen, Segment, Signal},
    catalog::{Item, Machine},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    terrain::WIDTH,
    world::{Building, GameWorld, Hero, Loot, Plant},
    worldgen::{Cell, Place, PlantKind},
};
use std::time::{Duration, Instant};

/// Ячеек в быстром ряду у игры на ПК.
const HOTBAR: usize = 10;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/load.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/load_reference.gd");
    let Some(Variant::Array(cases)) = Variant::decode(&file) else {
        panic!("Выгрузка {path} не читается");
    };
    let mut failures = 0;
    let mut spent = Duration::ZERO;
    let mut buildings = 0;
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let start = Instant::now();
        let save = LegacySave::read(file).expect("файл читается");
        let world = GameWorld::open(save, HOTBAR).expect("мир открывается");
        spent += start.elapsed();
        buildings += world.buildings.len();
        for (part, actual) in describe(&world) {
            let expected = case.get(part).expect(part);
            if *expected != actual {
                failures += 1;
                let name = &world.land.biome.id();
                eprintln!(
                    "Мир {number}, {name}, {part}: {}",
                    differ(expected, &actual)
                );
            }
        }
        for (place, godot) in lit(case) {
            let rust = world.lights.at(place.x, place.y);
            if godot.to_bits() != rust.to_bits() {
                failures += 1;
                eprintln!("Мир {number}, свет в {}: {godot} и {rust}", cell(place));
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Godot и Rust открыли одинаково {} миров, построек {buildings}, в среднем {:.0?} на мир",
        cases.len(),
        spent / cases.len() as u32
    );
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

/// Где разошлись: первая строка текста или первый байт слоя.
fn differ(godot: &Variant, rust: &Variant) -> String {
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
            let (a, b) = (godot.len(), rust.len());
            format!("чисел {a} и {b}, первое другое — {first:?}")
        }
        _ => format!("{godot:?} и {rust:?}"),
    }
}

fn describe(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let bytes = |layer: &[u8]| Variant::PackedByteArray(layer.to_vec());
    let queue = world.cells.water_queue().iter().map(|&i| i as i32);
    let hero = world.hero.as_ref().map_or(String::new(), hero);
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
        ("loot", lines(&world.loot, loot)),
        ("hero", Variant::String(hero)),
    ]
}

fn lines<T>(items: impl IntoIterator<Item = T>, line: impl Fn(T) -> String) -> Variant {
    let lines: Vec<_> = items.into_iter().map(line).collect();
    Variant::String(lines.join("\n"))
}

/// Дробные числа — точными битами.
fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}

fn cell(Cell { x, y }: Cell) -> String {
    format!("{x} {y}")
}

fn point([x, y]: [f32; 2]) -> String {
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
            terminal.chapter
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
    out.extend(m.output.iter().map(|item| format!("out {}", stack(item))));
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
        (_, device) => state(device),
    };
    if !state.is_empty() {
        let numbers: Vec<_> = state.iter().map(i64::to_string).collect();
        out.push(format!("beam {}", numbers.join(" ")));
    }
    if let Device::Accumulator(store) = &placed.device {
        out.push(bits(store.stored).to_string());
    }
    out.join("; ")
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
            let [last, now, was_lit, recalled] = pulse(input);
            let (color, dir) = (out.color.into(), out.dir.into());
            vec![(*on).into(), color, dir, last, now, was_lit, recalled]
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
        "{kind} {}, {} {}, {}, dna {} «{}», fruit {}, {}",
        cell(plant.ground),
        plant.anchor,
        plant.alive,
        bits(plant.born),
        plant.dna,
        plant.by,
        plant.fruit,
        cell(plant.landing.unwrap_or(Cell { x: -1, y: -1 }))
    )
}

fn loot(loot: &Loot) -> String {
    let bag: Vec<_> = loot.bag.iter().map(stack).collect();
    format!(
        "{}, {}, {}, {}, {} {} {}, bag {} [{}], {} {}",
        stack(&loot.stack),
        point(loot.position),
        point(loot.velocity),
        loot.grounded,
        bits(loot.age),
        loot.fades,
        bits(loot.delay),
        loot.bag_owner,
        bag.join("; "),
        loot.dropped,
        loot.kept_for
    )
}

fn hero(hero: &Hero) -> String {
    let bag = &hero.inventory;
    let slots: Vec<_> = bag.slots.iter().map(stack).collect();
    let items = (0..Item::COUNT as u16).filter(|&id| bag.seen.contains(Item(id)));
    let seen: Vec<_> = items.map(|id| id.to_string()).collect();
    format!(
        "{}, {}, {} {}, hp {}, {} {}, slot {} of {}, [{}], seen {}",
        point(hero.position),
        point(hero.velocity),
        hero.on_ground,
        hero.facing,
        bits(hero.hp),
        bits(hero.invuln),
        bits(hero.regen),
        bag.selected,
        bag.hotbar(),
        slots.join("; "),
        seen.join(" ")
    )
}
