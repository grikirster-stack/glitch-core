//! Полёт мастерской (ADR-011, tools/scenarios/creative_fly.gd).
use mur_glitch_core::{
    body::{center, TILE},
    catalog::Tile,
    hero::{Hero, Keys, SIZE},
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Pace, Player, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;

/// Пустое небо над помостом. Котик начинает в воздухе.
fn workshop() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.clock.pace = Pace::Workshop;
    for x in 98..=102 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero = Hero::new(center((100, 8)));
    world.hero.safe = true;
    world
}

fn play(world: &mut GameWorld, keys: Keys, steps: usize) {
    for _ in 0..steps {
        world.play(Input {
            keys,
            ..Input::default()
        });
    }
}

#[test]
fn only_two_fresh_space_presses_inside_the_window_toggle_flight() {
    let world = workshop();
    let idle = Keys::default();
    let space = Keys { jump: true, ..idle };
    let up = Keys { up: true, ..idle };
    // Две равные половины дают ровно 0,35 с без накопления погрешности за 21 шаг.
    let taps = |first, middle, last, gap: f64| {
        let mut hero = world.hero;
        for (keys, dt) in [(first, STEP), (middle, gap / 2.), (last, gap / 2.)] {
            hero.step(&world.space(), &world, &world.traits, keys, dt);
        }
        hero.flying
    };
    assert!(taps(space, idle, space, 0.349));
    assert!(!taps(space, idle, space, 0.35));
    assert!(!taps(space, idle, space, 0.60));
    assert!(!taps(space, space, space, 0.10));
    assert!(!taps(up, idle, up, 0.10));
    assert!(!taps(space, idle, up, 0.10));
}

#[test]
fn leaving_the_workshop_ends_flight_and_blocks_both_controls() {
    let mut world = workshop();
    let idle = Keys::default();
    let space = Keys { jump: true, ..idle };
    let double = |world: &mut GameWorld| {
        for keys in [space, idle, space, idle] {
            play(world, keys, 1);
        }
    };
    double(&mut world);
    assert!(world.hero.flying);
    double(&mut world);
    assert!(!world.hero.flying);
    assert!(world.set_flying(true));
    assert!(!world.set_flying(true));
    world.clock.pace = Pace::Game;
    play(&mut world, idle, 1);
    assert!(!world.hero.flying);
    double(&mut world);
    assert!(!world.hero.flying);
    assert!(!world.set_flying(true));
    assert!(!world.hero.flying);
}

#[test]
fn hovering_at_the_top_and_landing_on_the_platform() {
    let mut world = workshop();
    let idle = Keys::default();
    let up = Keys { up: true, ..idle };
    let down = Keys { down: true, ..idle };
    world.hero.velocity = Vec2::new(0., 180.);
    let start = world.hero.position;
    assert!(world.set_flying(true));
    play(&mut world, idle, 30);
    assert_eq!(world.hero.position, start);
    play(&mut world, up, 45);
    assert_eq!(world.hero.position.y(), 2. * TILE + SIZE.y() * 0.5);
    assert_eq!(world.hero.velocity, Vec2::default());
    assert!(world.hero.flying && !world.hero.on_ground);
    play(&mut world, down, 60);
    assert!(!world.hero.flying && world.hero.on_ground);
    let feet = world.hero.position.y() + SIZE.y() * 0.5;
    assert!((feet - f64::from(FLOOR) * TILE).abs() < 0.1);

    // Коснулся пола по инерции, уже отпустив «вниз»: полёт продолжается.
    assert!(world.set_flying(true));
    world.hero.velocity.y = 80.;
    play(&mut world, idle, 1);
    assert_eq!(world.hero.velocity.y(), 0.);
    assert!(world.hero.flying && !world.hero.on_ground);
}

#[test]
fn reopening_keeps_position_and_velocity_but_not_flight() {
    let mut world = workshop();
    let right = Keys {
        right: true,
        ..Keys::default()
    };
    assert!(world.set_flying(true));
    play(&mut world, right, 5);
    assert!(world.hero.flying && world.hero.velocity.x() > 0.);
    let file = encode(&world.save());
    let mut opened = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert!(opened.is_workshop() && !opened.hero.flying);
    assert_eq!(opened.hero.position, world.hero.position);
    assert_eq!(opened.hero.velocity, world.hero.velocity);
    play(&mut opened, Keys::default(), 1);
    assert!(opened.hero.velocity.y() > 0.);
}
