//! Сверка готовых миров со свежей выгрузкой tools/world_reference.gd.
use mur_glitch_core::lore::ROLES;
use mur_glitch_core::terrain::{Biome, HEIGHT, WIDTH};
use mur_glitch_core::world::GameWorld;
use mur_glitch_core::worldgen::house::{Kind, Roof};
use mur_glitch_core::worldgen::{Area, Cell, Lot, Machine, Place, PlantKind, World};
use std::io::{self, Read};
use std::time::{Duration, Instant};

fn read<const N: usize>(data: &mut &[u8]) -> io::Result<[u8; N]> {
    let mut buf = [0; N];
    data.read_exact(&mut buf)?;
    Ok(buf)
}

fn text<'a>(data: &mut &'a [u8]) -> io::Result<&'a str> {
    let size = u32::from_le_bytes(read(data)?) as usize;
    let (text, rest) = data
        .split_at_checked(size)
        .ok_or(io::ErrorKind::UnexpectedEof)?;
    *data = rest;
    std::str::from_utf8(text).map_err(io::Error::other)
}

fn cell(c: Cell) -> String {
    format!("{} {}", c.x, c.y)
}

fn area(a: Area) -> String {
    format!("{} {} {} {}", a.x, a.y, a.w, a.h)
}

/// Числа с дробной частью сверяем точными битами, как `_bits` в инструменте.
fn bits(n: impl Into<f64>) -> String {
    (n.into().to_bits() as i64).to_string()
}

/// Чертёж дома, как `_house` в инструменте.
fn house(lot: &Lot) -> String {
    let house = &lot.house;
    let (left, right) = house.footprint();
    let mut out = vec![format!(
        "{}, style {}, cols {}, lot {left} {right}, door {}",
        cell(lot.cell),
        house.style,
        house.cols,
        bits(house.door)
    )];
    for b in &house.blocks {
        let roof = match b.roof {
            Roof::Gable => "gable",
            Roof::Steep => "steep",
            Roof::ShedLeft => "shed_l",
            Roof::ShedRight => "shed_r",
            Roof::Flat => "flat",
            Roof::Dome => "dome",
            Roof::Observatory => "obs",
            Roof::Ledge => "ledge",
            Roof::None => "none",
        };
        out.push(format!(
            "block {} {} {} {} {roof} {}{}{}{}",
            b.cols.0,
            b.cols.1,
            b.rows.0,
            b.rows.1,
            bits(b.rise),
            if b.wing { " wing" } else { "" },
            if b.tower { " tower" } else { "" },
            if b.crenel { " crenel" } else { "" }
        ));
    }
    for w in &house.windows {
        let shape = if w.round { "round" } else { "sq" };
        out.push(format!(
            "window {} {} {shape} {}",
            bits(w.x),
            bits(w.y),
            bits(w.size)
        ));
    }
    for &(x, y, width) in &house.flower_boxes {
        out.push(format!("box {} {} {}", bits(x), bits(y), bits(width)));
    }
    for &(x, y) in &house.balconies {
        out.push(format!("balcony {} {}", bits(x), bits(y)));
    }
    if let Some(c) = house.chimney {
        let [x, width, top, base] = [c.x, c.width, c.top, c.base].map(bits);
        out.push(format!("chimney {x} {width} {top} {base}"));
    }
    if let Some(g) = house.garden {
        let tree = g.tree.map_or(String::new(), |(kind, col)| {
            format!("{} {col}", plant(kind))
        });
        out.push(format!(
            "garden {} {} {} fence {} bush {} tree {tree} tulips {} {}",
            g.side,
            g.cols.0,
            g.cols.1,
            g.fence,
            g.bush.map_or(String::new(), |col| col.to_string()),
            g.tulips,
            g.tulip_seed
        ));
    }
    let trade = match (house.kind, house.awning) {
        (Kind::Hall, _) => "hall",
        (Kind::Bakery, _) => "bakery",
        (Kind::Town, Some(shop)) => ["fish", "green", "bank", "toys"][shop],
        (Kind::Town, None) => "home",
        _ => "",
    };
    out.push(format!(
        "bush {} sunflower {} trade {trade}",
        house.big_bush, house.sunflower
    ));
    out.join("; ")
}

/// Те же строки, что пишет `_lines` в инструменте Godot.
fn describe(world: &World) -> String {
    let lore = &world.lore;
    let mut out = Vec::new();
    for cat in &lore.crew {
        out.push(format!(
            "cat {}, {}, {}, {}",
            cat.full_name(),
            cat.genitive(),
            cat.callsign,
            if cat.female { "f" } else { "m" }
        ));
    }
    out.push(format!("impostor {}", lore.impostor));
    out.push(format!("crystal {}", lore.crystal));
    out.extend(lore.tunnels.iter().map(|name| format!("tunnel {name}")));
    for (i, ruin) in world.ruins.iter().enumerate() {
        out.push(format!(
            "ruin {}±{}, {}, {}, {}, {}, {}",
            ruin.cx,
            ruin.half,
            ruin.floor,
            cell(ruin.chest),
            cell(ruin.sign.unwrap()),
            ROLES[lore.ruin_owner[i]],
            lore.ruins[i]
        ));
    }
    for terminal in &world.terminals {
        let place = cell(terminal.cell);
        let chapter = terminal.chapter.map_or(-1, i32::from);
        out.push(format!("terminal {place}, {chapter}"));
    }
    for (at, m) in &world.machines {
        out.push(format!("machine {}, {}", cell(*at), machine(m)));
    }
    out.extend(
        world
            .vents
            .iter()
            .map(|&vent| format!("vent {}", cell(vent))),
    );
    out.push(format!("camp {}", cell(world.camp)));
    out.push(format!("rng {}", world.rng_state));
    describe_village(world, &mut out);
    describe_city(world, &mut out);
    describe_landscape(world, &mut out);
    describe_greens(world, &mut out);
    out.join("\n")
}

/// Виды растений, как в Plant.KINDS.
fn plant(kind: PlantKind) -> &'static str {
    match kind {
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
    }
}

fn describe_greens(world: &World, out: &mut Vec<String>) {
    for p in &world.plants {
        out.push(format!(
            "plant {} {}{}{}",
            plant(p.kind),
            cell(p.ground),
            if p.anchor { " anchor" } else { "" },
            if p.late { " late" } else { "" }
        ));
    }
    for liana in &world.lianas {
        let anchor = liana.anchor.map_or(-1, |i| i as i32);
        out.push(format!(
            "liana {}, {}, {anchor}",
            cell(liana.top),
            liana.len
        ));
    }
    if let Some(cache) = world.sky_cache {
        out.push(format!(
            "sky {} {} {}, chest {}, {}, debris {}",
            cache.left,
            cache.right,
            cache.floor,
            cell(cache.chest),
            cache.title(),
            cache.debris.map_or("нет".to_string(), cell)
        ));
    }
}

fn machine(machine: &Machine) -> String {
    match machine {
        Machine::Chest { items, .. } => {
            let items: Vec<_> = items
                .iter()
                .map(|stack| format!("{}×{}", stack.item.0, stack.count))
                .collect();
            format!("Chest {}", items.join(" "))
        }
        Machine::Pylon => "Pylon".to_string(),
        Machine::SkiRental => "SkiRental".to_string(),
        Machine::Scoreboard => "Scoreboard".to_string(),
        Machine::Lever { on } => format!("Lever {on}"),
        Machine::Ember { dir, coal } => format!("Ember {dir} {coal}"),
        Machine::Drawn(kind, fields) => {
            let field = |key| fields.iter().find(|(name, _)| name == key);
            let number = |key| {
                field(key)
                    .and_then(|(_, value)| value.as_int())
                    .unwrap_or(0)
            };
            match kind.key() {
                "Lever" => format!("Lever {}", number("on") != 0),
                "Ember" => format!("Ember {} {}", number("dir"), number("coal")),
                kind => kind.to_string(),
            }
        }
    }
}

fn describe_village(world: &World, out: &mut Vec<String>) {
    out.extend(
        world
            .houses
            .iter()
            .map(|lot| format!("house {}", house(lot))),
    );
    for lamp in &world.lamps {
        out.push(format!("lamp {}, {}", cell(lamp.post), lamp.side));
    }
    for &rect in &world.protected {
        out.push(format!("protected {}", area(rect)));
    }
    let Some(village) = &world.village else {
        return;
    };
    let place = match village.place {
        Place::Surface => "surface",
        Place::Sky => "sky",
        Place::Deep => "deep",
    };
    out.push(format!(
        "village {place}, {}, star {}, burrow {}",
        cell(village.cell),
        cell(village.star),
        area(village.burrow)
    ));
    out.extend(
        village
            .homes
            .iter()
            .map(|&home| format!("home {}", cell(home))),
    );
}

fn describe_city(world: &World, out: &mut Vec<String>) {
    let Some(city) = &world.city else {
        return;
    };
    let index = |house: Option<usize>| house.map_or(-1, |i| i as i32);
    out.push(format!(
        "city {} {}, bakery {}, hall {}",
        city.span.0,
        city.span.1,
        index(city.bakery),
        index(city.hall)
    ));
    out.extend(city.lots.iter().map(|(a, b)| format!("lot {a} {b}")));
    for (kind, cells) in [
        ("tree", &city.trees),
        ("wheat", &city.wheat),
        ("nest", &city.nests),
        ("rubber", &city.rubber),
    ] {
        out.extend(cells.iter().map(|&c| format!("{kind} {}", cell(c))));
    }
    for stroll in &city.strolls {
        let balcony = stroll.balcony.map(|(house, (x, y))| {
            let Cell { x: left, y: top } = world.houses[house].cell;
            let [x, y] = [(left, x), (top, y)].map(|(cell, by)| bits((cell * 16) as f32 + by));
            format!(", balcony {x} {y}")
        });
        let (from, to) = stroll.walk;
        out.push(format!(
            "stroll {}, {} {}, {}{}",
            stroll.number,
            bits(from),
            bits(to),
            bits(stroll.y as f32),
            balcony.unwrap_or_default()
        ));
    }
    if let Some(cable) = &city.cable {
        let pylons: Vec<_> = cable.pylons.iter().map(|&c| cell(c)).collect();
        out.push(format!(
            "cable {}, lever {}, ember {}, {}",
            pylons.join(" "),
            cell(cable.lever),
            cell(cable.ember),
            if cable.to_village { "village" } else { "edge" }
        ));
    }
}

fn describe_landscape(world: &World, out: &mut Vec<String>) {
    let cells = |list: &[Cell]| list.iter().map(|&c| cell(c)).collect::<Vec<_>>();
    for lake in &world.lakes {
        let fish = lake.fish.map_or(String::new(), |fish| format!(" {fish}"));
        out.push(format!(
            "lake {} {} {} {}{fish}",
            lake.x, lake.w, lake.y, lake.depth
        ));
    }
    if let Some(resort) = world.resort {
        out.push(format!("resort {} {}", resort.x, resort.floor));
    }
    // В Godot канат записан у обеих опор, в порядке их появления.
    let mut links: Vec<(Cell, Vec<Cell>)> = Vec::new();
    for &(a, b) in &world.cables {
        for (from, to) in [(a, b), (b, a)] {
            match links.iter_mut().find(|(c, _)| *c == from) {
                Some((_, ends)) => ends.push(to),
                None => links.push((from, vec![to])),
            }
        }
    }
    for (from, ends) in links {
        out.push(format!("links {}, {}", cell(from), cells(&ends).join(" ")));
    }
    out.extend(cells(&world.cabins).iter().map(|c| format!("cabin {c}")));
    for sign in &world.signs {
        let place = cell(sign.cell);
        out.push(format!("sign {place}, {}, {}", sign.title, sign.notice));
    }
    let mut backs = world.backs.clone();
    backs.sort_unstable_by_key(|(c, _)| (c.y, c.x));
    for (c, back) in backs {
        out.push(format!("back {}, {back}", cell(c)));
    }
    let well = world.way.well;
    let [x, top, bottom] = well.map_or([-1; 3], |well| [well.x, well.top, well.bottom]);
    out.push(format!("well {x} {top} {bottom}"));
    out.extend(
        cells(&world.way.trees)
            .iter()
            .map(|c| format!("way tree {c}")),
    );
    for (liana, tree) in &world.way.lianas {
        out.push(format!("way liana {liana} {tree}"));
    }
    if let Some(murosaur) = world.murosaur {
        let cave = area(murosaur.cave);
        out.push(format!("murosaur {cave}, mark {}", cell(murosaur.mark)));
    }
    if let Some(v) = world.volcano {
        out.push(format!("volcano {} {} {}", v.x, v.peak, v.base));
    }
    out.extend(cells(&world.peaks).iter().map(|c| format!("peak {c}")));
    out.extend(cells(&world.added_sand).iter().map(|c| format!("sand {c}")));
    let spots: Vec<_> = world.tree_spots.iter().map(u16::to_string).collect();
    out.push(format!("trees {}", spots.join(" ")));
}

fn main() -> io::Result<()> {
    let path = std::env::args_os().nth(1).expect("Укажите файл world.bin");
    let bytes = std::fs::read(path)?;
    let mut input = bytes.as_slice();
    let (mut worlds, mut towns, mut failures, mut lines) = (0, 0, 0, 0);
    let mut spent = Duration::ZERO;
    let batch = 2 * Biome::ALL.len();
    let mut batch_seed = 0;
    while !input.is_empty() {
        let home_seed = i64::from_le_bytes(read(&mut input)?);
        let seed = i64::from_le_bytes(read(&mut input)?);
        let canvas = text(&mut input)?;
        let biome = Biome::ALL[worlds % Biome::ALL.len()];
        assert_eq!(text(&mut input)?, biome.id());
        let profile = text(&mut input)?;
        // Последними идут миры серверов — каждый во всех краях.
        let is_town = canvas == "pack";
        towns += usize::from(is_town);
        if !is_town {
            // На каждом сиде (в том числе из --seeds) оба холста и все края в одном порядке.
            if worlds % batch == 0 {
                batch_seed = seed;
            }
            let flat = worlds % batch >= Biome::ALL.len();
            let is_home = flat || worlds < batch;
            let home = seed.wrapping_add(if is_home { 0 } else { 7 });
            assert_eq!((towns, seed, home_seed), (0, batch_seed, home));
            assert_eq!(canvas, if flat { "flat" } else { "world" });
            let expected = if flat {
                GameWorld::flat_text(biome)
            } else {
                String::new()
            };
            assert_eq!(profile, expected, "Холст {biome:?}");
        }
        let surface = read::<WIDTH>(&mut input)?;
        let mut tiles = vec![0; WIDTH * HEIGHT];
        input.read_exact(&mut tiles)?;
        let expected = text(&mut input)?;

        let start = Instant::now();
        let world = match canvas {
            "pack" => World::of_pack(profile, seed, biome).expect("мир сервера"),
            "flat" => World::flat(seed, biome),
            _ => World::visit(home_seed, seed, biome),
        };
        spent += start.elapsed();
        let mut same = true;
        for (field, godot, rust) in [
            ("высота", &surface[..], &world.surface[..]),
            ("клетка", &tiles[..], &world.tiles[..]),
        ] {
            let mut diffs = (0..godot.len()).filter(|&i| godot[i] != rust[i]);
            if let Some(i) = diffs.next() {
                eprintln!(
                    "{seed} {canvas} {} — {field} ({}, {}), Godot {}, Rust {}, всего отличий {}",
                    biome.id(),
                    i % WIDTH,
                    i / WIDTH,
                    godot[i],
                    rust[i],
                    1 + diffs.count()
                );
                same = false;
            }
        }
        let actual = describe(&world);
        if actual != expected {
            // В длинной строке дома показываем только ту часть, где он разошёлся.
            let mut godot = expected.split('\n').flat_map(|line| line.split("; "));
            let mut rust = actual.split('\n').flat_map(|line| line.split("; "));
            let (a, b) = std::iter::from_fn(|| Some((godot.next(), rust.next())))
                .find(|(a, b)| a != b)
                .unwrap();
            eprintln!(
                "{seed} {canvas} {} — Godot «{}», Rust «{}»",
                biome.id(),
                a.unwrap_or("конец"),
                b.unwrap_or("конец")
            );
            same = false;
        }
        lines += expected.lines().count();
        failures += usize::from(!same);
        worlds += 1;
    }
    assert!(worlds - towns >= 3 * batch && (worlds - towns) % batch == 0);
    assert!(towns > 0 && towns % Biome::ALL.len() == 0);
    assert_eq!(failures, 0, "Количество миров с расхождениями");
    println!(
        "Godot и Rust совпали. Миров {worlds}, из них {towns} по файлам серверов, клеток {}, построек, растений и имён \
         {lines}. В среднем {:.0} мс на мир",
        worlds * WIDTH * HEIGHT,
        spent.as_secs_f64() * 1000.0 / worlds as f64
    );
    Ok(())
}
