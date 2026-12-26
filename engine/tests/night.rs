//! Директор ночи без выгрузки. Полная сверка с Godot — verify_night.
use mur_glitch_core::catalog::Catalog;
use mur_glitch_core::cells::Cells;
use mur_glitch_core::light::Lights;
use mur_glitch_core::math::Vec2;
use mur_glitch_core::night::{Body, Event, Ground, Hero, Night, Scene, Shadow, Tonight};
use mur_glitch_core::path::Paths;
use mur_glitch_core::terrain::Biome;
use mur_glitch_core::worldgen::{Cell, World};

const STEP: f64 = 1. / 60.;

/// Мир с одним героем у лагеря.
struct Camp {
    world: World,
    catalog: Catalog,
    cells: Cells,
    lights: Lights,
    paths: Paths,
    hero: Vec2,
}

impl Camp {
    fn new(seed: i64) -> Self {
        let world = World::generate(seed, Biome::Meadow);
        let catalog = Catalog::new(world.biome);
        let terminals = world.terminals.iter().map(|terminal| terminal.cell);
        Self {
            cells: Cells::new(&catalog, world.tiles.clone()),
            lights: Lights::new(&catalog, &world.tiles, &world.vents, terminals),
            paths: Paths::new(&catalog, &world.tiles),
            hero: Vec2 {
                x: (world.camp.x * 16 + 8) as f32,
                y: (world.camp.y * 16 + 8) as f32,
            },
            catalog,
            world,
        }
    }

    /// Ближайшие к герою вентиляции, когда эти под решёткой.
    fn vents(&mut self, sealed: &[Cell]) -> Vec<Cell> {
        let hero = self.hero;
        self.ground(sealed).vents_near(hero)
    }

    fn ground<'a>(&'a mut self, sealed: &'a [Cell]) -> Ground<'a> {
        Ground {
            catalog: &self.catalog,
            cells: &self.cells,
            surface: &self.world.surface,
            vents: &self.world.vents,
            sealed,
            lights: &self.lights,
            paths: &mut self.paths,
        }
    }

    /// Ведёт ночь столько секунд. Тени выходят и стоят на месте, пока их не прогонят.
    fn play(&mut self, night: &mut Night, tonight: Tonight, seconds: u32) -> Vec<(f64, Event)> {
        let heroes = [Hero {
            at: self.hero,
            chased: 0,
        }];
        let (mut log, mut bodies) = (Vec::new(), Vec::new());
        for step in 0..seconds * 60 {
            let scene = Scene {
                tonight,
                dark: true,
                scripted: false,
                danger: 1.,
                heroes: &heroes,
                home: self.hero,
                bodies: &bodies,
                base: &[],
            };
            let mut events = Vec::new();
            night.step(STEP, &scene, &mut self.ground(&[]), &mut events);
            for event in events {
                if let Event::Arrival { kind, pack, .. } = event {
                    bodies.push(Body {
                        kind,
                        pack,
                        gap: 400.,
                        resting: false,
                        on_duty: false,
                        spy: false,
                    });
                }
                log.push((f64::from(step) * STEP, event));
            }
        }
        log
    }
}

fn day(day: i32) -> Tonight {
    Tonight {
        day,
        players: 1,
        ..Tonight::default()
    }
}

#[test]
fn first_nights_bring_one_echo_at_a_time() {
    let mut camp = Camp::new(31337);
    let mut night = Night::new(1);
    let log = camp.play(&mut night, day(1), 90);
    let arrived: Vec<_> = log
        .iter()
        .filter_map(|(_, event)| match event {
            Event::Arrival { kind, .. } => Some(*kind),
            _ => None,
        })
        .collect();
    // Тень стоит, поэтому вторая не выходит, хотя очков хватает на двух.
    assert_eq!(arrived, [Shadow::Echo]);
    assert_eq!(night.budget, 2.);
    assert_eq!(night.roster, [Shadow::Echo]);
}

#[test]
fn steam_warns_two_seconds_before_a_shadow() {
    for seed in [31337, 4242, 12345] {
        let log = Camp::new(seed).play(&mut Night::new(seed), day(6), 90);
        let mut waiting = Vec::new();
        for (at, event) in log {
            match event {
                Event::Warning { kind, .. } => waiting.push((at, kind)),
                Event::Arrival { kind, .. } => {
                    if let Some(i) = waiting.iter().position(|&(_, other)| other == kind) {
                        assert!((at - waiting.remove(i).0 - 2.).abs() < 0.05);
                    }
                }
                _ => (),
            }
        }
    }
}

#[test]
fn waves_come_and_go_by_half_minutes() {
    let mut camp = Camp::new(4242);
    let base = Tonight {
        burning: 4,
        lit_pharos: 2,
        ..day(5)
    };
    let log = camp.play(&mut Night::new(7), base, 90);
    let warned = |from: f64, to: f64| {
        let mut events = log.iter();
        events.any(|(at, event)| matches!(event, Event::Warning { .. }) && (from..to).contains(at))
    };
    assert!(warned(0., 30.) && warned(60., 90.));
    assert!(!warned(30., 60.), "вторые полминуты — передышка");
    let retreat = log
        .iter()
        .find(|(_, event)| matches!(event, Event::Retreat { .. }));
    assert!((retreat.unwrap().0 - 30.).abs() < 0.1);
}

#[test]
fn stronger_base_calls_stronger_shadows() {
    let open = |tonight: Tonight| Shadow::ALL.map(|kind| tonight.is_open(kind, tonight.day));
    assert_eq!(open(day(2)), [true, false, false, false, false]);
    assert_eq!(open(day(5)), [true, false, false, true, false]);
    let factory = Tonight {
        burning: 3,
        accumulators: 1,
        ..day(6)
    };
    assert_eq!(open(factory), [true; 5]);
    // В главе кампании место двойника занято котом.
    let chapter = Tonight {
        mission: true,
        relay: true,
        ..factory
    };
    assert!(!chapter.is_open(Shadow::Doppel, 6));
}

#[test]
fn nobody_leaves_a_grated_vent() {
    let mut camp = Camp::new(31337);
    let near = camp.vents(&[]);
    assert!((1..=3).contains(&near.len()));
    let left = camp.vents(&near[..1]);
    assert!(!left.contains(&near[0]));
    assert_eq!(left[..near.len() - 1], near[1..]);
}
