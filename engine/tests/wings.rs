//! Элитры и фейерверк глазами игрока. Покадрово полёт сверяет examples/verify_wings.rs.
use mur_glitch_core::{
    catalog::{
        balance::{FIREWORK_COOLDOWN, FIREWORK_TIME, GLIDE_STALL},
        Item, Tile,
    },
    hero::{Hero, Hurt, Keys},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{Firework, GameWorld, Input, Pace, Player, STEP},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const TILE: f64 = 16.;
/// Пол под небом шириной в сотню клеток.
const LEFT: i32 = 60;
const FLOOR: i32 = 60;
const NOTHING: Input = Input {
    keys: Keys {
        left: false,
        right: false,
        up: false,
        down: false,
        jump: false,
        sprint: false,
    },
    hands: Hands {
        at: Vec2 { x: 0., y: 0. },
        dig: false,
        place: false,
    },
    take: false,
    touch: false,
    points: false,
    pulse: false,
    rocket: false,
    busy: false,
};
const JUMP: Input = Input {
    keys: Keys {
        jump: true,
        ..NOTHING.keys
    },
    ..NOTHING
};
const ROCKET: Input = Input {
    rocket: true,
    ..NOTHING
};

fn sky(items: &[(usize, Item, u32)]) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    for x in LEFT..LEFT + 160 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STONE.0);
    }
    for &(slot, item, count) in items {
        world.bag.slots[slot] = Stack::new(item, count);
    }
    world.bag.selected = 9;
    world
}

/// Котик в воздухе, на столько клеток выше пола. Летит вправо и уже падает.
fn drop_from(world: &mut GameWorld, height: i32) {
    let at = Vec2::new(
        f64::from(LEFT + 20) * TILE,
        f64::from(FLOOR - height) * TILE,
    );
    world.hero = Hero::new(at);
    world.hero.velocity = Vec2::new(120., 200.);
    world.play(NOTHING);
}

/// Нажать на один шаг и отпустить. Ответ — что взлетело.
fn press(world: &mut GameWorld, input: Input) -> Vec<Firework> {
    world.play(input);
    let fired = world.fireworks.clone();
    world.play(NOTHING);
    fired
}

fn live(world: &mut GameWorld, input: Input, seconds: f64) {
    for _ in 0..(seconds / STEP) as i32 {
        world.play(input);
    }
}

fn rockets(world: &GameWorld) -> u32 {
    world.bag.count_of(Item::FIREWORK)
}

const WINGS: (usize, Item, u32) = (20, Item::ELYTRA, 1);
const STOCK: (usize, Item, u32) = (21, Item::FIREWORK, 5);

#[test]
fn second_jump_opens_the_wings_and_the_ground_folds_them() {
    let mut world = sky(&[WINGS]);
    drop_from(&mut world, 40);
    world.play(JUMP);
    assert!(world.hero.glide.is_some());
    assert!(world.ear.cues.iter().any(|cue| cue.sound == Sound::Pickup));
    world.play(NOTHING);
    // Выравнивается и летит далеко вбок, а вниз — потихоньку.
    live(&mut world, NOTHING, 1.);
    let from = world.hero.position;
    live(&mut world, NOTHING, 2.);
    let way = world.hero.position - from;
    assert!(way.x() > 200. && way.x() / way.y() > 2.5, "{way:?}");
    // Даже из пике.
    let dive = Keys {
        down: true,
        ..NOTHING.keys
    };
    while !world.hero.on_ground {
        world.play(Input {
            keys: dive,
            ..NOTHING
        });
    }
    assert!(world.hero.glide.is_none() && world.hero.feats.folded);
    assert_eq!(
        world.hero.hp, world.traits.max_hp,
        "с крыльев садятся мягко"
    );
}

/// Влетел с разгона в стену — над головой звёздочки, но здоровье цело. Шаркнул о неё потихоньку — и их нет.
#[test]
fn a_wall_at_full_speed_makes_the_head_spin() {
    for (speed, crashes) in [(140., false), (400., true)] {
        let mut world = sky(&[WINGS]);
        drop_from(&mut world, 40);
        press(&mut world, JUMP);
        for y in 0..FLOOR {
            world.set_tile(LEFT + 24, y, Tile::STONE.0);
        }
        world.hero.glide.as_mut().unwrap().speed = speed;
        while world.hero.glide.is_some() {
            assert!(!world.hero.feats.crashed);
            world.play(NOTHING);
        }
        assert_eq!(world.hero.feats.crashed, crashes, "{speed}");
        assert_eq!(world.hero.hp, world.traits.max_hp);
        world.play(NOTHING);
        assert!(!world.hero.feats.crashed, "один удар — один раз");
    }
}

#[test]
fn without_elytra_the_cat_just_falls() {
    let mut world = sky(&[]);
    drop_from(&mut world, 40);
    world.play(JUMP);
    assert!(world.hero.glide.is_none());
}

#[test]
fn space_folds_the_wings_and_does_not_open_them_again() {
    let mut world = sky(&[WINGS]);
    drop_from(&mut world, 40);
    press(&mut world, JUMP);
    live(&mut world, NOTHING, 0.3);
    world.play(JUMP);
    assert!(world.hero.glide.is_none() && world.hero.feats.folded);
    live(&mut world, JUMP, 0.2);
    assert!(world.hero.glide.is_none(), "то же нажатие их не раскроет");
    world.play(NOTHING);
    world.play(JUMP);
    assert!(world.hero.glide.is_some(), "а новое раскроет");
}

#[test]
fn dive_buys_speed_and_speed_buys_height() {
    let mut world = sky(&[WINGS]);
    let keys = |up, down| Input {
        keys: Keys {
            up,
            down,
            ..NOTHING.keys
        },
        ..NOTHING
    };
    drop_from(&mut world, 50);
    press(&mut world, JUMP);
    live(&mut world, NOTHING, 1.);
    let calm = world.hero.velocity.length();
    live(&mut world, keys(false, true), 0.5);
    assert!(world.hero.velocity.length() > calm + 60.);
    let mut lowest = world.hero.position.y();
    let mut gain: f64 = 0.;
    for _ in 0..60 {
        world.play(keys(true, false));
        lowest = lowest.max(world.hero.position.y());
        gain = gain.max(lowest - world.hero.position.y());
    }
    assert!(gain > 24., "{gain}");
}

#[test]
fn water_and_a_blow_fold_the_wings() {
    let mut world = sky(&[WINGS]);
    drop_from(&mut world, 40);
    press(&mut world, JUMP);
    assert!(world.hero.strike(5., Vec2::default(), Hurt::Shadow));
    world.play(NOTHING);
    assert!(world.hero.glide.is_none(), "удар сбивает с крыла");

    drop_from(&mut world, 40);
    press(&mut world, JUMP);
    let at = world.hero.position;
    let (x, y) = ((at.x() / TILE) as i32, (at.y() / TILE) as i32);
    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
        world.set_tile(x + dx, y + dy, Tile::WATER.0);
    }
    world.play(NOTHING);
    assert!(world.hero.glide.is_none(), "в воде не летают");
}

#[test]
fn rocket_lifts_the_cat_from_the_ground() {
    let mut world = sky(&[WINGS, STOCK]);
    drop_from(&mut world, 1);
    live(&mut world, NOTHING, 0.5);
    assert!(world.hero.on_ground);
    let ground = world.hero.position.y();
    world.play(ROCKET);
    assert_eq!(world.fireworks, [Firework::Boost(0)]);
    assert!(world.hero.glide.is_some() && world.hero.is_boosting());
    assert_eq!(rockets(&world), 4);
    // Держит клавишу дальше — вторая ракета не уходит.
    live(&mut world, ROCKET, FIREWORK_TIME);
    assert_eq!(rockets(&world), 4);
    let height = (ground - world.hero.position.y()) / TILE;
    assert!(height > 10., "{height}");
    live(&mut world, NOTHING, 0.1);
    assert!(!world.hero.is_boosting() && world.hero.glide.is_some());
}

#[test]
fn rockets_wait_for_each_other_and_run_out() {
    let mut world = sky(&[WINGS, (21, Item::FIREWORK, 2)]);
    drop_from(&mut world, 50);
    assert_eq!(press(&mut world, ROCKET), [Firework::Boost(0)]);
    assert_eq!(press(&mut world, ROCKET), [], "первая ещё только пошла");
    live(&mut world, NOTHING, FIREWORK_COOLDOWN);
    assert_eq!(press(&mut world, ROCKET), [Firework::Boost(0)]);
    live(&mut world, NOTHING, FIREWORK_COOLDOWN);
    world.play(ROCKET);
    assert!(world.fireworks.is_empty());
    assert!(world
        .said
        .iter()
        .any(|words| words.starts_with("Фейерверков нет")));
}

#[test]
fn firework_in_hand_flies_by_the_right_button() {
    let mut world = sky(&[WINGS, (3, Item::FIREWORK, 2), STOCK]);
    world.bag.selected = 3;
    drop_from(&mut world, 40);
    let place = Input {
        hands: Hands {
            at: world.hero.position,
            place: true,
            ..NOTHING.hands
        },
        ..NOTHING
    };
    assert_eq!(press(&mut world, place), [Firework::Boost(0)]);
    // Тратится та, что в лапе.
    assert_eq!(world.bag.slots[3].count, 1);
}

#[test]
fn without_elytra_the_rocket_is_a_salute() {
    let mut world = sky(&[STOCK]);
    drop_from(&mut world, 1);
    live(&mut world, NOTHING, 0.5);
    let at = world.hero.position;
    let fired = press(&mut world, ROCKET);
    let [Firework::Salute { at: from, look }] = fired[..] else {
        panic!("{fired:?}")
    };
    assert!(from.y() < at.y() && look.is_none());
    assert!(world.hero.on_ground && world.hero.glide.is_none());
    assert_eq!(rockets(&world), 4);
}

#[test]
fn slow_wings_sink_until_they_gain_speed() {
    let mut world = sky(&[WINGS]);
    drop_from(&mut world, 50);
    press(&mut world, JUMP);
    let climb = Input {
        keys: Keys {
            up: true,
            ..NOTHING.keys
        },
        ..NOTHING
    };
    // Набирает высоту, пока не потеряет скорость, и тогда нос сам идёт вниз.
    let mut slowest = f64::INFINITY;
    let mut steepest = f64::NEG_INFINITY;
    for _ in 0..240 {
        world.play(climb);
        if let Some(glide) = world.hero.glide {
            (slowest, steepest) = (slowest.min(glide.speed), steepest.max(glide.pitch));
        }
    }
    assert!(
        slowest < GLIDE_STALL && steepest > 0.8,
        "{slowest} {steepest}"
    );
}

#[test]
fn workshop_flight_needs_no_wings() {
    let mut world = sky(&[WINGS]);
    world.clock.pace = Pace::Workshop;
    drop_from(&mut world, 40);
    press(&mut world, JUMP);
    assert!(world.hero.glide.is_some());
    // Второе нажатие подряд — полёт мастерской, и крылья складываются.
    press(&mut world, JUMP);
    assert!(world.hero.flying && world.hero.glide.is_none());
}
