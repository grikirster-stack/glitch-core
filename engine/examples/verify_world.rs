//! Сверка миров до деревни со свежей выгрузкой tools/world_reference.gd.
use mur_glitch_core::lore::ROLES;
use mur_glitch_core::terrain::{Biome, HEIGHT, WIDTH};
use mur_glitch_core::worldgen::{Cell, World};
use std::io::{self, Read};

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

/// Те же строки, что пишет `_lines` в инструменте Godot.
fn describe(world: &World) -> String {
    let cell = |c: Cell| format!("{} {}", c.x, c.y);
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
            cell(ruin.sign),
            ROLES[lore.ruin_owner[i]],
            lore.ruins[i]
        ));
    }
    for terminal in &world.terminals {
        let place = cell(terminal.cell);
        out.push(format!("terminal {place}, {}", terminal.chapter));
    }
    for chest in &world.chests {
        let items: Vec<_> = chest
            .items
            .iter()
            .map(|stack| format!("{}×{}", stack.item, stack.count))
            .collect();
        out.push(format!("chest {}, {}", cell(chest.cell), items.join(" ")));
    }
    out.extend(
        world
            .vents
            .iter()
            .map(|&vent| format!("vent {}", cell(vent))),
    );
    out.push(format!("camp {}", cell(world.camp)));
    out.push(format!("rng {}", world.rng_state));
    out.join("\n")
}

fn main() -> io::Result<()> {
    let path = std::env::args_os().nth(1).expect("Укажите файл world.bin");
    let bytes = std::fs::read(path)?;
    let mut input = bytes.as_slice();
    let (mut worlds, mut failures, mut lines) = (0, 0, 0);
    while !input.is_empty() {
        let seed = i64::from_le_bytes(read(&mut input)?);
        // Порядок биомов проверяем тоже, чтобы пропуск мира ронял CI.
        let biome = Biome::ALL[worlds % Biome::ALL.len()];
        assert_eq!(text(&mut input)?, biome.id());
        let surface = read::<WIDTH>(&mut input)?;
        let mut tiles = vec![0; WIDTH * HEIGHT];
        input.read_exact(&mut tiles)?;
        let expected = text(&mut input)?;

        let world = World::generate(seed, biome);
        let mut same = true;
        for (field, godot, rust) in [
            ("высота", &surface[..], &world.surface[..]),
            ("клетка", &tiles[..], &world.tiles[..]),
        ] {
            let mut diffs = (0..godot.len()).filter(|&i| godot[i] != rust[i]);
            if let Some(i) = diffs.next() {
                eprintln!(
                    "{seed} {} — {field} ({}, {}), Godot {}, Rust {}, всего отличий {}",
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
            let (mut godot, mut rust) = (expected.lines(), actual.lines());
            let (a, b) = std::iter::from_fn(|| Some((godot.next(), rust.next())))
                .find(|(a, b)| a != b)
                .unwrap();
            eprintln!(
                "{seed} {} — Godot «{}», Rust «{}»",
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
    assert!(worlds >= 3 * Biome::ALL.len() && worlds % Biome::ALL.len() == 0);
    assert_eq!(failures, 0, "Количество миров с расхождениями");
    println!(
        "Godot и Rust совпали. Миров {worlds}, клеток {}, построек и имён {lines}",
        worlds * WIDTH * HEIGHT
    );
    Ok(())
}
