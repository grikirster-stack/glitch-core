//! Сверка директора ночи со свежей выгрузкой tools/night_reference.gd.
use mur_glitch_core::catalog::Catalog;
use mur_glitch_core::cells::Cells;
use mur_glitch_core::godot::Variant;
use mur_glitch_core::light::Lights;
use mur_glitch_core::math::Vec2;
use mur_glitch_core::night::{
    budget, crowd_limit, interval, Body, Event, Ground, Hero, Night, Scene, Shadow, Tonight,
};
use mur_glitch_core::path::Paths;
use mur_glitch_core::terrain::Biome;
use mur_glitch_core::worldgen::{Cell, World};
use std::time::{Duration, Instant};

const STEP: f64 = 1. / 60.;

fn int(data: &Variant, key: &str) -> i64 {
    data.get(key).and_then(Variant::as_int).unwrap()
}

fn ints<'a>(data: &'a Variant, key: &str) -> &'a [i32] {
    match data.get(key) {
        Some(Variant::PackedInt32Array(list)) => list,
        None => &[],
        other => panic!("{key}: {other:?}"),
    }
}

fn floats<'a>(data: &'a Variant, key: &str) -> &'a [f64] {
    match data.get(key) {
        Some(Variant::PackedFloat64Array(list)) => list,
        other => panic!("{key}: {other:?}"),
    }
}

fn list(data: &Variant) -> &[Variant] {
    match data {
        Variant::Array(list) => list,
        other => panic!("{other:?}"),
    }
}

fn point(data: &Variant) -> Vec2 {
    match *data {
        Variant::Vector2([x, y]) => Vec2 { x, y },
        ref other => panic!("{other:?}"),
    }
}

fn cell(data: &Variant) -> Cell {
    match *data {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("{other:?}"),
    }
}

fn names<'a>(roster: impl IntoIterator<Item = &'a Shadow>) -> String {
    let names: Vec<_> = roster.into_iter().map(|kind| kind.id()).collect();
    names.join(",")
}

fn distance(a: Vec2, b: Vec2) -> f64 {
    let (dx, dy) = (a.x - b.x, a.y - b.y);
    f64::from((dx * dx + dy * dy).sqrt())
}

/// Таблицы бюджета, потолка, пауз и состава.
fn formulas(record: &Variant) -> usize {
    let mut numbers = Vec::new();
    for night in [1, 2, 3, 6] {
        for relay in [false, true] {
            for players in [1, 2, 3, 8, 12] {
                for level in (0..60).map(|k| f64::from(k) * 0.25) {
                    numbers.push(budget(level, players, night, relay));
                    numbers.push(crowd_limit(level, players, night, relay).into());
                    numbers.push(interval(level, players));
                }
            }
        }
    }
    assert_eq!(floats(record, "numbers"), numbers, "формулы ночи");
    let Some(Variant::PackedStringArray(godot)) = record.get("rosters") else {
        panic!("нет составов");
    };
    let mut rosters = Vec::new();
    for (burning, lit_pharos, accumulators, fuel) in [
        (0, 0, 0, false),
        (3, 1, 0, false),
        (2, 0, 1, false),
        (4, 0, 2, true),
    ] {
        for night in [1, 3, 5, 6] {
            for relay in [false, true] {
                let tonight = Tonight {
                    relay,
                    burning,
                    lit_pharos,
                    accumulators,
                    fuel,
                    ..Tonight::default()
                };
                for doppels in 0..2 {
                    let points = (0..24).map(|k| f64::from(k) * 1.75);
                    rosters.extend(points.map(|p| names(&tonight.roster(p, night, doppels))));
                }
            }
        }
    }
    assert_eq!(godot, &rosters, "составы ночи");
    numbers.len() + rosters.len()
}

/// Тень, которая вышла и стоит, пока её не подвинут.
struct Standing {
    body: Body,
    at: Vec2,
    hero: usize,
}

struct Stage {
    world: World,
    catalog: Catalog,
    cells: Cells,
    lights: Lights,
    paths: Paths,
    sealed: Vec<Cell>,
    shadows: Vec<Standing>,
}

impl Stage {
    fn new(seed: i64, biome: Biome) -> Self {
        let world = World::generate(seed, biome);
        let catalog = Catalog::new(biome);
        let terminals = world.terminals.iter().map(|terminal| terminal.cell);
        Self {
            cells: Cells::new(&catalog, world.tiles.clone()),
            lights: Lights::new(&catalog, &world.tiles, &world.vents, terminals),
            paths: Paths::new(&catalog, &world.tiles),
            sealed: Vec::new(),
            shadows: Vec::new(),
            catalog,
            world,
        }
    }

    /// Правки игрока перед куском ночи.
    fn change(&mut self, part: &Variant) {
        for &i in ints(part, "killed") {
            self.shadows.remove(i as usize);
        }
        if let Some(came) = part.get("came") {
            let [at, hero, place] = list(came) else {
                panic!("{came:?}");
            };
            let shadow = &mut self.shadows[at.as_int().unwrap() as usize];
            shadow.hero = hero.as_int().unwrap() as usize;
            shadow.at = point(place);
        }
        let edits = ints(part, "tiles").as_chunks().0;
        for &[x, y, tile] in edits {
            self.world.tiles[y as usize * 640 + x as usize] = tile as u8;
            self.paths.set_tile(x, y, tile as u8);
            self.lights.set_tile(x, y, tile as u8);
        }
        if !edits.is_empty() {
            self.cells = Cells::new(&self.catalog, self.world.tiles.clone());
        }
        if let Some(vent) = part.get("grate").map(cell) {
            match self.sealed.iter().position(|&other| other == vent) {
                Some(i) => drop(self.sealed.remove(i)),
                None => self.sealed.push(vent),
            }
        }
    }
}

/// События в том виде, в каком их пишет инструмент.
#[derive(Default, Debug, PartialEq)]
struct Log {
    warnings: Vec<(i64, Cell, String)>,
    /// Шаг, вид, место в битах, стая и сколько секунд идти сквозь свет.
    arrivals: Vec<(i64, String, [u32; 2], i64, f64)>,
    retreats: Vec<(i64, i64)>,
    breaths: Vec<i64>,
}

impl Log {
    fn read(events: &[Variant]) -> Self {
        let mut log = Self::default();
        for event in events {
            let row = list(event);
            let frame = row[1].as_int().unwrap();
            let word = |i: usize| row[i].as_str().unwrap().to_string();
            match row[0].as_str().unwrap() {
                "warning" => log.warnings.push((frame, cell(&row[2]), word(3))),
                "arrival" => {
                    let Vec2 { x, y } = point(&row[3]);
                    let pack = row[4].as_int().unwrap();
                    let seek = row[5].as_float().unwrap();
                    let place = [x.to_bits(), y.to_bits()];
                    log.arrivals.push((frame, word(2), place, pack, seek));
                }
                "retreat" => log.retreats.push((frame, row[2].as_int().unwrap())),
                "breath" => log.breaths.push(frame),
                other => panic!("{other}"),
            }
        }
        log
    }

    fn note(&mut self, frame: i64, event: Event) {
        match event {
            Event::Warning { cell, kind } => {
                self.warnings.push((frame, cell, kind.id().to_string()));
            }
            Event::Arrival {
                kind,
                at,
                pack,
                seek,
                ..
            } => self.arrivals.push((
                frame,
                kind.id().to_string(),
                [at.x.to_bits(), at.y.to_bits()],
                pack.into(),
                seek.unwrap_or(0.),
            )),
            Event::Retreat { .. } => match self.retreats.last_mut() {
                Some((last, count)) if *last == frame => *count += 1,
                _ => self.retreats.push((frame, 1)),
            },
            Event::Breath { .. } => self.breaths.push(frame),
        }
    }
}

#[derive(Default)]
struct Total {
    steps: i64,
    warnings: usize,
    arrivals: usize,
    retreats: usize,
    breaths: usize,
    spent: Duration,
    worst: Duration,
}

fn play(what: &str, record: &Variant, stage: &mut Stage, total: &mut Total) {
    let home = point(record.get("home").unwrap());
    let night = record.get("night").unwrap();
    let mut director = Night::new(int(night, "rng"));
    for (k, part) in list(night.get("parts").unwrap()).iter().enumerate() {
        let what = format!("{what}, кусок {k}");
        stage.change(part);
        let heroes: Vec<(Vec2, bool)> = list(part.get("heroes").unwrap())
            .iter()
            .map(|row| (point(&list(row)[0]), list(row)[1].as_int() == Some(1)))
            .collect();
        for shadow in &mut stage.shadows {
            shadow.body.gap = distance(shadow.at, heroes[shadow.hero].0);
        }
        let &[burning, lit_pharos, accumulators, fuel] = ints(part, "base") else {
            panic!("{what}: база");
        };
        let tonight = Tonight {
            day: int(part, "day") as i32,
            relay: int(part, "relay") != 0,
            signal_sent: int(night, "signal") != 0,
            mission: false,
            players: int(night, "players") as i32,
            burning,
            lit_pharos,
            accumulators,
            fuel: fuel != 0,
            twin_named: false,
        };
        let mut log = Log::default();
        for frame in 0..int(part, "steps") {
            let bodies: Vec<Body> = stage.shadows.iter().map(|shadow| shadow.body).collect();
            let targets: Vec<Hero> = (0..heroes.len())
                .filter(|&i| heroes[i].1)
                .map(|i| Hero {
                    at: heroes[i].0,
                    chased: stage.shadows.iter().filter(|s| s.hero == i).count(),
                })
                .collect();
            let scene = Scene {
                tonight,
                dark: int(part, "dark") != 0,
                scripted: false,
                danger: 1.,
                heroes: &targets,
                home,
                bodies: &bodies,
                base: &[],
            };
            let mut ground = Ground {
                catalog: &stage.catalog,
                cells: &stage.cells,
                surface: &stage.world.surface,
                vents: &stage.world.vents,
                sealed: &stage.sealed,
                lights: &stage.lights,
                paths: &mut stage.paths,
            };
            let mut events = Vec::new();
            let start = Instant::now();
            director.step(STEP, &scene, &mut ground, &mut events);
            let spent = start.elapsed();
            total.spent += spent;
            total.worst = total.worst.max(spent);
            for event in events {
                log.note(frame, event);
                match event {
                    Event::Arrival { kind, at, pack, .. } => stage.shadows.push(Standing {
                        body: Body {
                            kind,
                            pack,
                            gap: distance(at, heroes[0].0),
                            resting: false,
                            on_duty: false,
                            spy: false,
                        },
                        at,
                        hero: 0,
                    }),
                    Event::Breath { .. } => {
                        for shadow in &mut stage.shadows {
                            shadow.body.resting |= shadow.body.gap <= 112.;
                        }
                    }
                    _ => (),
                }
            }
        }
        total.steps += int(part, "steps");
        let godot = Log::read(list(part.get("events").unwrap()));
        assert_eq!(godot, log, "{what}, события (Godot слева)");
        total.warnings += log.warnings.len();
        total.arrivals += log.arrivals.len();
        total.retreats += log.retreats.len();
        total.breaths += log.breaths.len();

        let state = part.get("state").unwrap();
        let text = state.get("roster").and_then(Variant::as_str).unwrap();
        assert_eq!(text, names(&director.roster), "{what}, кто ещё выйдет");
        assert_eq!(int(state, "active") != 0, director.active, "{what}, ночь");
        assert_eq!(int(state, "day"), i64::from(director.day), "{what}, смена");
        assert_eq!(
            int(state, "sent"),
            i64::from(director.sent),
            "{what}, вышло в волне"
        );
        assert_eq!(
            int(state, "bodies"),
            stage.shadows.len() as i64,
            "{what}, теней"
        );
        let rust = [
            director.budget,
            director.spawn_timer,
            director.clock,
            director.crowded,
        ];
        let bits = |list: &[f64]| list.iter().map(|n| n.to_bits()).collect::<Vec<_>>();
        let godot = floats(state, "numbers");
        assert_eq!(
            bits(godot),
            bits(&rust),
            "{what}, часы: {godot:?} и {rust:?}"
        );
        let pending: Vec<_> = list(state.get("pending").unwrap())
            .iter()
            .map(|row| {
                let row = list(row);
                let seconds = row[2].as_float().unwrap().to_bits();
                (cell(&row[0]), row[1].as_str().unwrap(), seconds)
            })
            .collect();
        let rust: Vec<_> = director
            .pending
            .iter()
            .map(|exit| (exit.cell, exit.kind.id(), exit.seconds.to_bits()))
            .collect();
        assert_eq!(pending, rust, "{what}, телеграфы");
        assert_eq!(int(state, "rng"), director.rng_state(), "{what}, ГСЧ");
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл night.bin");
    let bytes = std::fs::read(path).unwrap();
    let mut input = bytes.as_slice();
    let mut next = || {
        let (size, rest) = input.split_first_chunk()?;
        let (record, rest) = rest.split_at(u32::from_le_bytes(*size) as usize);
        input = rest;
        Some(Variant::decode(record).expect("запись повреждена"))
    };
    let tables = formulas(&next().unwrap());
    let mut total = Total::default();
    let mut worlds = 0;
    while let Some(record) = next() {
        let biome = Biome::ALL[worlds % Biome::ALL.len()];
        assert_eq!(
            record.get("biome").and_then(Variant::as_str),
            Some(biome.id())
        );
        let seed = int(&record, "seed");
        let mut stage = Stage::new(seed, biome);
        let what = format!("{seed} {}", biome.id());
        play(&what, &record, &mut stage, &mut total);
        worlds += 1;
    }
    assert!(worlds >= 3 * Biome::ALL.len() && worlds % Biome::ALL.len() == 0);
    println!(
        "Ночь Godot и Rust совпала. Миров {worlds}, шагов {}, телеграфов {}, теней {}, отзывов {}, \
         выдохов {}, ответов формул {tables}. В среднем {:.1} мкс на шаг, худший {:.0} мс",
        total.steps,
        total.warnings,
        total.arrivals,
        total.retreats,
        total.breaths,
        total.spent.as_secs_f64() * 1e6 / total.steps as f64,
        total.worst.as_secs_f64() * 1e3
    );
}
