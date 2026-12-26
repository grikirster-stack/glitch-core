//! Сверка лучей и логики со свежей выгрузкой tools/beam_reference.gd.
//! Поля, постройки и действия берутся из файла, итог каждого шага Rust считает сам.
use mur_glitch_core::{
    beams::{Beams, Cell, Device, Doors, Garland, Placed, Signal},
    canvas::{Canvas, Draw},
    catalog::Tile,
    godot::Variant,
    machines::{lantern, marks, rays},
    terrain::{HEIGHT, WIDTH},
};
use std::fmt::Debug;

const FRAME: f64 = 0.05;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/beam.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/beam_reference.gd");
    let data = Variant::decode(&file).expect("Выгрузка не читается");
    let solid: Vec<_> = data
        .get("solid")
        .unwrap()
        .as_bytes()
        .unwrap()
        .iter()
        .map(|&v| v != 0)
        .collect();
    check_lanterns(list(&data, "lanterns"));
    check_glyphs(data.get("glyphs").unwrap().as_bytes().unwrap());
    let (mut steps, mut segments, mut lit, mut beads, mut failures) = (0, 0, 0, 0, 0);
    let fields = list(&data, "fields");
    for (number, field) in fields.iter().enumerate() {
        match check(field, &solid) {
            Ok((checked, spans, lights, marks)) => {
                steps += checked;
                segments += spans;
                lit += lights;
                beads += marks;
            }
            Err(message) => {
                failures += 1;
                eprintln!("Поле {number}, {message}");
            }
        }
    }
    assert_eq!(
        failures,
        0,
        "Поля с расхождениями, всего полей {}",
        fields.len()
    );
    assert!(steps > 0 && segments > 0, "Сверять нечего");
    assert!(beads > 0, "На лучах нет бусин");
    println!(
        "Лучи Godot и Rust совпали. Полей {}, шагов {steps}, отрезков {segments}, освещённых клеток {lit}, бусин {beads}",
        fields.len()
    );
}

fn check_glyphs(godot: &[u8]) {
    assert_eq!(godot.len(), 7 * 8 * 8);
    for (mask, pixels) in (1..=7).zip(godot.as_chunks::<64>().0) {
        let blocks = marks::glyph(mask);
        for (i, &pixel) in pixels.iter().enumerate() {
            let (x, y) = (i % 8, i / 8);
            let ink =
                (1..=6).contains(&x) && (1..=6).contains(&y) && blocks[(y - 1) / 2][(x - 1) / 2];
            assert_eq!(pixel, u8::from(ink), "Знак {mask}, пиксель ({x}, {y})");
        }
    }
}

/// Рисунок фонарика — тёмный и всех цветов, в клетке (3, 2).
fn check_lanterns(godot: &[Variant]) {
    assert_eq!(godot.len(), 8);
    for (light, godot) in (0..).zip(godot) {
        let mut canvas = Canvas::default();
        lantern(&mut canvas, [3, 2], light);
        let rust = canvas.list.iter().flat_map(|draw| match draw {
            Draw::Rect(at, ink) => [at.x, at.y, at.w, at.h, ink.r, ink.g, ink.b, ink.a],
            other => panic!("Фонарик нарисован не прямоугольниками: {other:?}"),
        });
        let rust = Variant::PackedFloat32Array(rust.collect());
        assert_eq!(*godot, rust, "фонарик цвета {light}");
    }
}

fn check(field: &Variant, solid: &[bool]) -> Result<(usize, usize, usize, usize), String> {
    let mut tiles = vec![0; WIDTH * HEIGHT];
    for rock in ints(field, "rock").chunks(2) {
        tiles[rock[0] as usize] = rock[1] as u8;
    }
    let (mut beams, mut doors) = (Beams::default(), Doors::default());
    for record in list(field, "placed") {
        place(&mut beams, record);
    }
    let (mut segments, mut lit, mut beads) = (0, 0, 0);
    let steps = list(field, "steps");
    for (number, step) in steps.iter().enumerate() {
        let action = list(step, "action");
        act(&mut beams, &mut tiles, action);
        let Some(Variant::Float(time)) = step.get("time") else {
            panic!("шаг без времени")
        };
        beams.clock(*time, &tiles);
        if beams.is_dirty() {
            beams.rebuild(&tiles, solid);
            for (cell, tile) in doors.update(beams.lit_doors(), &tiles, |_| false) {
                tiles[cell] = tile;
                beams.mark_dirty();
            }
        }
        beads += compare(&beams, &tiles, step)
            .and_then(|()| compare_lines(&beams, &tiles, solid, step))
            .map_err(|message| format!("шаг {number} {action:?}\n{message}"))?;
        segments += beams.segments().len();
        lit += beams.light().len();
        beams.advance(FRAME);
    }
    Ok((steps.len(), segments, lit, beads))
}

fn place(beams: &mut Beams, record: &Variant) {
    let Variant::Array(record) = record else {
        panic!("запись {record:?}")
    };
    let [cell, kind, dir, setup] = record.as_slice() else {
        panic!("запись {record:?}")
    };
    let setup = numbers(setup);
    let device = match kind.as_str().unwrap() {
        "Burner" => Device::Burner {
            flame: setup[0] as u8,
            stopped: false,
            order: false,
        },
        "Collector" => Device::Collector { on: setup[0] == 1 },
        "Ember" => Device::Ember {
            color: setup[0] as u8,
            on: setup[1] == 1,
        },
        "Mirror" => Device::Mirror {
            split: setup[0] == 1,
        },
        "Prism" => Device::Prism,
        "Mixer" => Device::mixer(),
        "ColorGlass" => Device::glass(setup[0] as u8),
        "Shutter" => Device::shutter(setup[0] == 1),
        "Lever" => Device::gate(setup[0] == 1),
        "Blinker" => Device::blinker(),
        "Delay" => Device::delay(),
        "Latch" => Device::latch(),
        "Counter" => Device::counter(),
        "Neuron" => {
            let weights = [0, 1, 2, 3].map(|side| setup[side] as i8);
            Device::neuron(weights, setup[4] as i8)
        }
        "Accumulator" => Device::accumulator(f64::from(setup[0]), setup[1] as u8, setup[2] == 1),
        "SignalLamp" => Device::Eye(Default::default()),
        _ => Device::Wall { lit: 0 },
    };
    beams.place(number(cell) as usize, number(dir) as u8, device);
}

fn act(beams: &mut Beams, tiles: &mut [u8], action: &[Variant]) {
    let Some(name) = action.first() else {
        return;
    };
    let cell = number(&action[1]) as usize;
    let mut change =
        |edit: &dyn Fn(&mut Placed)| edit(beams.at_mut(cell).expect("постройка на месте"));
    match name.as_str().unwrap() {
        "turn" => change(&|placed| placed.turn(number(&action[2]) as u8)),
        "lever" => change(&|placed| {
            if let Device::Gate { open, .. } = &mut placed.device {
                *open = !*open;
            }
        }),
        "flame" => change(&|placed| {
            if let Device::Burner { flame, .. } = &mut placed.device {
                *flame = number(&action[2]) as u8;
            }
        }),
        "store" => change(&|placed| {
            if let Device::Accumulator(store) = &mut placed.device {
                store.switch();
            }
        }),
        "remove" => beams.remove(cell),
        "place" => place(beams, &action[2]),
        "tile" => {
            tiles[cell] = number(&action[2]) as u8;
            beams.mark_dirty();
        }
        other => panic!("Неизвестное действие {other}"),
    }
}

fn compare(beams: &Beams, tiles: &[u8], step: &Variant) -> Result<(), String> {
    let same = |name: &str, godot: &dyn Debug, rust: &dyn Debug| {
        let (godot, rust) = (format!("{godot:?}"), format!("{rust:?}"));
        if godot == rust {
            return Ok(());
        }
        Err(format!("  {name}\n  Godot {godot}\n  Rust  {rust}"))
    };
    let mut segments = Vec::new();
    for s in beams.segments() {
        segments.extend([
            s.from[0],
            s.from[1],
            s.to[0],
            s.to[1],
            s.dir.into(),
            s.color.into(),
            s.air,
        ]);
        segments.push(s.thin.into());
    }
    same("отрезки", &ints(step, "segments"), &segments)?;
    let mut breaks = Vec::new();
    for b in beams.breaks() {
        breaks.extend([b.cell[0], b.cell[1], b.color.into(), b.wall.into()]);
        breaks.extend(b.reach.map(|left| left.unwrap_or(-1)));
    }
    same("обрывы", &ints(step, "breaks"), &breaks)?;
    let mut light: Vec<_> = ints(step, "light").chunks(3).map(<[i32]>::to_vec).collect();
    light.sort();
    let rust: Vec<_> = beams
        .light()
        .iter()
        .map(|(&cell, light)| vec![cell as i32, light.any.into(), light.strong.into()])
        .collect();
    same("свет", &light, &rust)?;
    let doors: Vec<_> = beams.lit_doors().iter().map(|&cell| cell as i32).collect();
    same("двери на луче", &ints(step, "doors"), &doors)?;
    let open: Vec<_> = (0..tiles.len() as i32)
        .filter(|&cell| tiles[cell as usize] == Tile::LIGHT_DOOR_OPEN.0)
        .collect();
    same("открытые двери", &ints(step, "open"), &open)?;
    let mut sources: Vec<_> = list(step, "sources").iter().map(numbers).collect();
    sources.sort();
    let cells = |numbers: &[usize]| -> Vec<_> {
        numbers
            .iter()
            .map(|&number| beams.placed()[number].cell as i32)
            .collect()
    };
    let rust: Vec<_> = beams
        .sources()
        .map(|(cell, sources)| [vec![cell as i32], cells(sources)].concat())
        .collect();
    same("источники", &sources, &rust)?;
    for (placed, state) in beams.placed().iter().zip(list(step, "states")) {
        let state = numbers(state);
        // Сундук в игре цвет луча не запоминает.
        if !(state.is_empty() && matches!(placed.device, Device::Wall { .. })) {
            same(&format!("{placed:?}"), &state, &memory(placed))?;
        }
    }
    let stored: Vec<_> = beams.placed().iter().filter_map(stored).collect();
    let Some(Variant::PackedFloat64Array(expected)) = step.get("stored") else {
        panic!("шаг без запасов")
    };
    same("запас накопителей", expected, &stored)?;
    let mut garlands: Vec<_> = list(step, "garlands").iter().map(numbers).collect();
    garlands.sort();
    let lit = |(&start, garland): (&usize, &Garland)| {
        let colors = garland.lit().map(i32::from);
        [start as i32].into_iter().chain(colors).collect()
    };
    let rust: Vec<Vec<_>> = beams.garlands().iter().map(lit).collect();
    same("гирлянды", &garlands, &rust)?;
    let changed = step.get("changed").and_then(Variant::as_int).unwrap();
    same("смен картины", &changed, &beams.changed())
}

/// Лучи на экране: где начало и конец каждой линии, где крест обрыва и куда он смотрит,
/// на месте ли фонарики гирлянд и бусины со знаками цветов.
fn compare_lines(
    beams: &Beams,
    tiles: &[u8],
    solid: &[bool],
    step: &Variant,
) -> Result<usize, String> {
    let is_solid = |[x, y]: Cell| {
        // За краем мира коренная порода, над миром воздух.
        let inside = (0..WIDTH as i32).contains(&x) && y < HEIGHT as i32;
        let tile = |cell: usize| solid[usize::from(tiles[cell])];
        y >= 0 && (!inside || tile(y as usize * WIDTH + x as usize))
    };
    let mut canvas = Canvas::default();
    let world = [[0, 0], [WIDTH as i32, HEIGHT as i32]];
    let mut crosses = Canvas::default();
    rays(&mut canvas, &mut crosses, beams, is_solid, world, 1.);
    canvas.list.append(&mut crosses.list);
    let mut lanterns = Canvas::default();
    for garland in list(step, "garlands") {
        let garland = numbers(garland);
        let [x, y] = [garland[0] % WIDTH as i32, garland[0] / WIDTH as i32];
        for (x, &light) in (x..).zip(&garland[1..]) {
            lantern(&mut lanterns, [x, y], light as u8);
        }
    }
    let mut lines = Vec::new();
    for draw in &canvas.list {
        match draw {
            Draw::Line { from, to, .. } => lines.push([from.x, from.y, to.x, to.y]),
            other => assert!(lanterns.list.contains(other), "Лишнее: {other:?}"),
        }
    }
    let drawn = canvas.list.len() - lines.len();
    assert_eq!(
        drawn,
        lanterns.list.len(),
        "Фонариков нарисовано не столько"
    );
    let (spans, crosses) = lines.split_at(beams.segments().len());
    let mut rust = spans.concat();
    for cross in crosses.chunks(2) {
        // Первый штрих поперёк луча, 10 точек, второй вдоль, 7 точек.
        let [x0, y0, x1, y1] = cross[1];
        let face = [(x1 - x0) / 7., (y1 - y0) / 7.];
        let at = [(x0 + x1) / 2., (y0 + y1) / 2.];
        let side = [-face[1] * 5., face[0] * 5.];
        let across = [
            at[0] - side[0],
            at[1] - side[1],
            at[0] + side[0],
            at[1] + side[1],
        ];
        assert_eq!(cross[0], across, "Штрихи креста стоят не поперёк");
        rust.extend([at[0], at[1], face[0], face[1]]);
    }
    let Some(Variant::PackedFloat32Array(godot)) = step.get("lines") else {
        panic!("шаг без линий")
    };
    let mut godot = godot.clone();
    for cross in godot[spans.len() * 4..].chunks_mut(4) {
        // Без луча рядом крест стоит по осям мира.
        if cross[2..] == [0., 0.] {
            cross[2] = 1.;
        }
    }
    if godot != rust {
        return Err(format!("  линии\n  Godot {godot:?}\n  Rust  {rust:?}"));
    }
    let godot = ints(step, "beads");
    let rust: Vec<_> = marks::beads(beams)
        .into_iter()
        .flat_map(|([x, y], mask)| [x, y, i32::from(mask)])
        .collect();
    if godot != rust {
        return Err(format!("  бусины\n  Godot {godot:?}\n  Rust  {rust:?}"));
    }
    Ok(rust.len() / 3)
}

fn stored(placed: &Placed) -> Option<f64> {
    match placed.device {
        Device::Accumulator(store) => Some(store.stored),
        _ => None,
    }
}

/// Память постройки в том же порядке, что у `_state` в beam_reference.gd.
fn memory(placed: &Placed) -> Vec<i32> {
    let code = |signal: Option<Signal>| {
        signal.map_or(0, |s| 64 | i32::from(s.dir) << 3 | i32::from(s.color))
    };
    match placed.device {
        Device::Burner { stopped, order, .. } => vec![stopped.into(), order.into()],
        Device::Mixer {
            colors,
            reach,
            reach_now,
            ..
        } => {
            vec![colors.last.into(), colors.now.into(), reach, reach_now]
        }
        Device::Glass { passed, .. } => vec![passed.last.into(), passed.now.into()],
        Device::Shutter { side, passed, .. } => {
            let through = [passed.last, passed.now].map(|color| i32::from(color != 0));
            vec![side.last.into(), side.now.into(), through[0], through[1]]
        }
        Device::Gate { passed, .. } => vec![(passed.last != 0).into(), (passed.now != 0).into()],
        Device::Blinker { open, passed } => {
            vec![
                open.into(),
                (passed.last != 0).into(),
                (passed.now != 0).into(),
            ]
        }
        Device::Delay(delay) => {
            let state = [
                code(delay.last),
                code(delay.now),
                code(delay.out),
                delay.head as i32,
            ];
            state.into_iter().chain(delay.ring.map(code)).collect()
        }
        Device::Latch { on, out, input } => vec![
            on.into(),
            out.color.into(),
            out.dir.into(),
            code(input.last),
            code(input.now),
            input.was_lit.into(),
            input.primed.into(),
        ],
        Device::Counter {
            value,
            carry,
            out,
            input,
        } => vec![
            value.into(),
            carry.map_or(-1, |until| until as i32),
            out.color.into(),
            out.dir.into(),
            code(input.last),
            code(input.now),
            input.was_lit.into(),
            input.primed.into(),
        ],
        Device::Neuron { firing, sides, .. } => {
            vec![firing.into(), sides.last.into(), sides.now.into()]
        }
        Device::Accumulator(store) => vec![
            store.color.into(),
            store.emitting.into(),
            (store.fed.last != 0).into(),
            (store.fed.now != 0).into(),
            store.fed.now.into(),
        ],
        Device::Eye(seen) => vec![seen.last.into(), seen.now.into()],
        Device::Wall { lit } => vec![lit.into()],
        _ => Vec::new(),
    }
}

fn list<'a>(data: &'a Variant, key: &str) -> &'a [Variant] {
    match data.get(key) {
        Some(Variant::Array(items)) => items,
        other => panic!("{key} — {other:?}"),
    }
}

fn ints(data: &Variant, key: &str) -> Vec<i32> {
    numbers(data.get(key).expect(key))
}

fn numbers(value: &Variant) -> Vec<i32> {
    match value {
        Variant::PackedInt32Array(items) => items.clone(),
        other => panic!("ожидались числа, а не {other:?}"),
    }
}

fn number(value: &Variant) -> i64 {
    value.as_int().unwrap()
}
