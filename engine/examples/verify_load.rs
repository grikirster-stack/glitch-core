//! Сверка открытия миров из файлов игры со свежей выгрузкой tools/load_reference.gd.
use mur_glitch_core::{
    beams::{Break, Delay, Device, Pulse, Seen, Segment, Signal},
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::WIDTH,
    world::{Building, GameWorld, Loot, Plant, Work},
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
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.list("worlds");
    let mut failures = fresh(dump.list("fresh"));
    let (mut opened, mut lived) = (Duration::ZERO, Duration::ZERO);
    let (mut buildings, mut steps) = (0, 0);
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let start = Instant::now();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, HOTBAR).expect("мир открывается");
        opened += start.elapsed();
        buildings += world.buildings.len();
        let title = format!("Мир {number}, {}", world.land.biome.id());
        failures += compare(&format!("{title}, открыт"), case, describe(&world));
        for (second, expected) in case.list("life").iter().enumerate() {
            for action in expected.list("actions") {
                act(&mut world, action.as_array().unwrap());
            }
            let mut frames = Vec::new();
            for _ in 0..60 {
                let start = Instant::now();
                world.step();
                lived += start.elapsed();
                frames.extend(trace(&world));
            }
            steps += 60;
            let when = format!("{title}, секунда {}", second + 1);
            let mut parts = relive(&world);
            parts.insert(0, ("trace", Variant::PackedInt32Array(frames)));
            failures += compare(&when, expected, parts);
        }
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
        "и прожили в них одинаково {steps} шагов, в среднем {:.0?} на шаг",
        lived / steps
    );
}

/// Новая игра в ядре — тот же мир, что игра записала сразу после генерации.
fn fresh(files: &[Variant]) -> usize {
    let same = |file: &Variant| {
        let save = LegacySave::read(file.as_bytes().unwrap()).expect("файл читается");
        let saved = GameWorld::open(save, HOTBAR).expect("мир открывается");
        let (seed, biome) = (saved.land.seed, saved.land.biome);
        let new = GameWorld::new(seed, biome, HOTBAR);
        let parts = describe(&new).into_iter().zip(describe(&saved));
        // Туман и героя новой игре задаёт её начало, а не генератор.
        let parts = parts.filter(|((part, _), _)| !matches!(*part, "hero" | "explored"));
        let wrong = parts.filter(|(new, saved)| new != saved);
        let wrong = wrong.inspect(|((part, new), (_, saved))| {
            let places = differ(saved, new);
            eprintln!("Новая игра, {seed}, {}, {part}: {places}", biome.id());
        });
        wrong.count()
    };
    files.iter().map(same).sum()
}

fn compare(when: &str, expected: &Variant, parts: Vec<(&str, Variant)>) -> usize {
    let differs = |(part, actual): &(&str, Variant)| expected.get(part).expect(part) != actual;
    let wrong: Vec<_> = parts.into_iter().filter(differs).collect();
    for (part, actual) in &wrong {
        let places = differ(expected.get(part).unwrap(), actual);
        eprintln!("{when}, {part}: {places}");
    }
    wrong.len()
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
        _ => panic!("неизвестное действие {name}"),
    }
}

/// Кадр в двух числах, как `_trace` в инструменте.
fn trace(world: &GameWorld) -> [i32; 2] {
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
fn relive(world: &GameWorld) -> Vec<(&'static str, Variant)> {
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
    ]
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
        _ => format!("{godot:?} и {rust:?}"),
    }
}

fn describe(world: &GameWorld) -> Vec<(&'static str, Variant)> {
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
        ("loot", lines(&world.loot, loot)),
        ("hero", Variant::String(hero(world))),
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
    if let Some(work) = work(&m.work, &placed.device) {
        out.push(format!("work {work}"));
    }
    out.join("; ")
}

/// То же, что `_work` в инструменте.
fn work(work: &Work, device: &Device) -> Option<String> {
    Some(match (work, device) {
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

fn hero(world: &GameWorld) -> String {
    let (hero, bag) = (&world.hero, &world.bag);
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
