//! Котик устаёт, спит, гибнет и просыпается дома — глазами игрока. Полная сверка с Godot —
//! examples/verify_rest.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::RESPAWN_DELAY, Item, Machine, Tile},
    hero::{Hurt, Keys, Nap},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Player, Plight, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец, где стоит котик.
const FLOOR: i32 = 14;
const HOME: i32 = 100;

/// Утро, каменная площадка в небе, котик здоров, бодр и умеет уставать.
fn terrace() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 20..=HOME + 20 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = Vec2::new(center((HOME, 0)).x(), f64::from(FLOOR * 16 - 11));
    world.tires = true;
    world.play(Input::default());
    world
}

fn hold(keys: Keys) -> Input {
    Input {
        keys,
        ..Input::default()
    }
}

/// Прожить столько секунд и собрать, что случилось с котиком.
fn live(world: &mut GameWorld, input: Input, seconds: f64) -> Vec<Plight> {
    let steps = 0..(seconds / STEP).round() as usize;
    let mut told = Vec::new();
    for _ in steps {
        world.play(input);
        told.extend(world.plight);
    }
    told
}

/// Лежанка под лапами и клавиша E на ней.
fn go_to_bed(world: &mut GameWorld) -> Option<Plight> {
    let cell = Cell {
        x: HOME,
        y: FLOOR - 1,
    };
    if world.building_at(cell).is_none() {
        world.build(Machine::CatBed, cell).unwrap();
    }
    let hands = Hands {
        at: center((cell.x, cell.y)),
        ..Hands::default()
    };
    world.play(Input::default());
    world.play(Input {
        hands,
        touch: true,
        ..Input::default()
    });
    world.plight
}

const JUMP: Keys = Keys {
    jump: true,
    left: false,
    right: false,
    up: false,
    down: false,
    sprint: false,
};
const RUN: Keys = Keys {
    right: true,
    sprint: true,
    jump: false,
    ..JUMP
};

#[test]
fn a_tired_cat_yawns_slows_down_and_falls_asleep_where_it_stands() {
    let mut world = terrace();
    world.hero.fatigue = 69.99;
    assert_eq!(live(&mut world, Input::default(), 1.0), [Plight::Tired]);
    let run = |world: &mut GameWorld| {
        world.hero.position = Vec2::new(center((HOME - 15, 0)).x(), f64::from(FLOOR * 16 - 11));
        live(world, hold(RUN), 0.5);
        world.hero.velocity.x()
    };
    let fresh = run(&mut world);
    world.hero.fatigue = 89.99;
    assert_eq!(live(&mut world, Input::default(), 1.0), [Plight::Drowsy]);
    let tired = run(&mut world);
    assert!(fresh > 240.0 && tired < 140.0, "{fresh} и {tired}");

    world.hero.fatigue = 99.99;
    assert_eq!(live(&mut world, Input::default(), 1.0), [Plight::Collapsed]);
    assert_eq!(world.hero.nap, Some(Nap::Floor));
    // На земле он спит крепко: клавиша его не будит, но напомнит об этом не чаще раза в три
    // секунды.
    let place = world.hero.position;
    let mut told = Vec::new();
    for _ in 0..5 {
        told.extend(live(&mut world, hold(JUMP), 0.5));
        told.extend(live(&mut world, Input::default(), 0.5));
    }
    assert_eq!(told, [Plight::Sound, Plight::Sound]);
    assert_eq!(
        (world.hero.nap, world.hero.position),
        (Some(Nap::Floor), place)
    );
    let told = live(&mut world, Input::default(), 16.0);
    assert_eq!((told, world.hero.nap), (vec![Plight::Groggy], None));
}

#[test]
fn a_bed_rests_and_heals_until_a_key_wakes_the_cat() {
    let mut world = terrace();
    assert_eq!(go_to_bed(&mut world), Some(Plight::Fresh));
    assert_eq!(world.hero.nap, None);

    (world.hero.fatigue, world.hero.hp) = (50.0, 60.0);
    // Клавишу держали ещё до сна: она не будит, а нажатая заново — будит.
    let told = live(&mut world, hold(RUN), 0.05);
    assert_eq!(told, []);
    assert_eq!(go_to_bed(&mut world), Some(Plight::Slept));
    assert_eq!(live(&mut world, hold(JUMP), 0.5), []);
    live(&mut world, Input::default(), 0.5);
    assert!(world.hero.fatigue < 40.0 && world.hero.hp > 70.0);
    assert_eq!(live(&mut world, hold(JUMP), 0.05), [Plight::Roused]);

    assert_eq!(go_to_bed(&mut world), Some(Plight::Slept));
    assert_eq!(live(&mut world, Input::default(), 5.0), [Plight::Rested]);
    assert_eq!((world.hero.fatigue < 1.0, world.hero.hp), (true, 100.0));

    world.hero.fatigue = 50.0;
    go_to_bed(&mut world);
    assert!(world.hero.strike(5.0, Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
    assert_eq!(
        (world.plight, world.hero.nap),
        (Some(Plight::Startled), None)
    );
}

#[test]
fn fatigue_is_off_until_the_player_wants_it() {
    let mut world = terrace();
    world.tires = false;
    world.hero.fatigue = 99.0;
    assert_eq!(live(&mut world, hold(RUN), 0.5), []);
    assert_eq!(world.hero.fatigue, 0.0);
}

/// Быстрый ряд полон камней, а на два ряда ниже лежат алмазы.
fn pack(world: &mut GameWorld) {
    for slot in &mut world.bag.slots[..10] {
        *slot = Stack::new(Item::STONE, 7);
    }
    world.bag.slots[12] = Stack::new(Item::CRYSTAL, 3);
    world.bag.selected = 2;
}

fn kill(world: &mut GameWorld) {
    world.hero.invuln = 0.0;
    assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
    assert_eq!(world.plight, Some(Plight::Fell));
}

#[test]
fn the_dead_cat_leaves_a_sack_and_wakes_up_at_home() {
    let mut world = terrace();
    pack(&mut world);
    let place = world.hero.position;
    let (day, time) = (world.clock.day, world.clock.time);
    kill(&mut world);
    assert_eq!((world.bag.count_of(Item::STONE), world.loot.len()), (0, 1));
    assert_eq!(world.bag.count_of(Item::CRYSTAL), 3, "остальное при нём");
    assert_eq!(world.sleeps_for(), Some(RESPAWN_DELAY - STEP));
    // Погибший ничего не делает, даже если клавиши зажаты.
    let told = live(&mut world, hold(RUN), 2.9);
    assert_eq!((told, world.hero.position), (vec![], place));
    assert_eq!(live(&mut world, Input::default(), 0.2), [Plight::Home]);
    assert!(world.hero.position.distance_to(world.spawn) < 16.0);
    assert_eq!((world.hero.hp, world.sleeps_for()), (100.0, None));
    assert!(world.hero.invuln > 1.0);
    let clock = world.clock;
    assert!(
        clock.day == day && clock.time - time < 0.02,
        "днём часы идут как шли"
    );

    // Мешок ждёт без срока и сам летит в лапы. Что не влезло, остаётся в нём.
    live(&mut world, Input::default(), 400.0);
    let [sack] = &world.loot[..] else {
        panic!("мешок пропал")
    };
    assert_eq!(sack.bag, [Stack::new(Item::STONE, 7); 10]);
    let most = world.catalog.item(Item::STONE).stack.into();
    world.bag.slots.fill(Stack::new(Item::CRYSTAL, 1));
    world.bag.slots[0] = Stack::new(Item::STONE, most - 30);
    world.hero.position = place.offset(20.0, 0.0);
    live(&mut world, Input::default(), 1.0);
    let left: u32 = world.loot[0].bag.iter().map(|stack| stack.count).sum();
    assert_eq!((world.bag.count_of(Item::STONE), left), (most, 40));
    world.bag.slots.fill(Stack::EMPTY);
    live(&mut world, Input::default(), 2.0);
    assert_eq!((world.bag.count_of(Item::STONE), world.loot.len()), (40, 0));
}

#[test]
fn a_night_death_ends_the_night() {
    let mut world = terrace();
    world.clock.time = 0.8;
    let day = world.clock.day;
    kill(&mut world);
    assert!(world.loot.is_empty(), "терять нечего — мешка нет");
    live(&mut world, Input::default(), 3.1);
    assert_eq!(world.clock.day, day + 1);
    assert!(!world.clock.is_night());
}

#[test]
fn nine_lives_save_the_cat_once_a_day() {
    let mut world = terrace();
    world.traits.lives = true;
    assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
    assert_eq!((world.plight, world.hero.hp), (Some(Plight::Spared), 15.0));
    // Подарок помнит и файл мира.
    let file = encode(&world.save());
    let again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(again.save().get("player"), world.save().get("player"));
    kill(&mut world);
    live(&mut world, Input::default(), 3.1);
    world.clock.day += 1;
    world.hero.invuln = 0.0;
    world.hero.strike(500.0, Vec2::default(), Hurt::Shadow);
    world.play(Input::default());
    assert_eq!(world.plight, Some(Plight::Spared));
}

/// «Одна жизнь»: погиб — и дома уже не проснётся, сколько ни жди. Правило помнит файл мира.
#[test]
fn the_only_life_ends_the_world() {
    let mut world = terrace();
    assert!(world.one_life().is_none() && !world.is_over());
    world.set_one_life();
    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(world.one_life(), Some(Biome::Meadow));
    assert!(!world.is_over());

    // «Девять жизней» выручают и здесь: их котик заслужил сам.
    world.traits.lives = true;
    world.hero.strike(500.0, Vec2::default(), Hurt::Shadow);
    world.play(Input::default());
    assert_eq!(world.plight, Some(Plight::Spared));
    assert!(!world.is_over());

    kill(&mut world);
    assert!(world.is_over() && world.hero.is_dead());
    assert_eq!(live(&mut world, Input::default(), 5.0), []);
    world.wake_home();
    assert!(world.is_over() && world.hero.is_dead());
    let results = world.results();
    assert_eq!((results.day, results.mined), (1, 0));
    assert!(results.tasks[1] > 0 && results.seconds > 5.0);
}

#[test]
fn a_walled_up_home_lets_the_cat_in_beside() {
    let mut world = terrace();
    let (x, y) = mur_glitch_core::body::cell_of(world.spawn);
    for y in y - 2..=y + 1 {
        for x in x - 2..=x + 2 {
            world.set_tile(x, y, Tile::STONE.0);
        }
    }
    kill(&mut world);
    world.wake_home();
    let hero = world.hero.position;
    let (x, y) = mur_glitch_core::body::cell_of(hero);
    assert_eq!(world.cells.tile(x, y), Tile::AIR.0);
    assert!(hero.distance_to(world.spawn) < 100.0);
    assert_eq!((world.hero.hp, world.sleeps_for()), (100.0, None));
}

#[test]
fn nothing_hurts_in_the_workshop() {
    let mut world = terrace();
    let mut file = decode(&encode(&world.save())).unwrap();
    file.data.get_mut("game").unwrap().set("creative", 1);
    world = GameWorld::open(file, PLAYER).unwrap();
    assert!(!world.hero.strike(500.0, Vec2::new(90.0, 0.0), Hurt::Shadow));
    let (x, y) = mur_glitch_core::body::cell_of(world.hero.position);
    world.set_tile(x, y, Tile::LAVA.0);
    live(&mut world, Input::default(), 2.0);
    assert_eq!(world.hero.hp, 100.0);
}
