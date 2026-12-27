//! Последняя ночь у котолёта глазами игрока: когда начинается заправка, кто приходит и что решает
//! крепость. Покадрово её сверяет examples/verify_siege.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Machine, Tile},
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player, VoyageEvent, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 40;
/// Столбец доски, а в двух клетках от неё встаёт котолёт.
const HOME: i32 = 100;
const PAD: i32 = HOME + 2;
const ALL: u8 = 0x3F;

/// Утро, ровный двор под открытым небом. На площадке стоит загруженный котолёт.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 60..=HOME + 60 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
        world.land.surface[x as usize] = FLOOR as _;
    }
    let ground = |x| Cell { x, y: FLOOR - 1 };
    world.build(Machine::Storage, ground(HOME)).unwrap();
    world.build(Machine::Chest, ground(HOME - 1)).unwrap();
    world.hero.position = Vec2::new(center((HOME - 20, 0)).x(), f64::from(FLOOR * 16 - 11));
    live(&mut world, 0.3);
    let chest = world.store_chests()[0];
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, line) in slots.iter_mut().zip(&world.voyage.cargo) {
        *slot = Stack::new(line.item, line.need);
    }
    assert_eq!(world.build_rocket(), None);
    assert_eq!(world.voyage.rocket.as_ref().unwrap().cell, ground(PAD));
    live(&mut world, 4.1);
    world
}

/// Ядро в стольких клетках от котолёта, все дуги горят.
fn core(world: &mut GameWorld, dx: i32) {
    let cell = Cell {
        x: PAD + dx,
        y: FLOOR - 1,
    };
    world.build(Machine::RainbowCore, cell).unwrap();
    world.rainbow.arcs = ALL;
}

/// Прожить столько секунд и собрать, что случилось. Тени котику не помеха, он тут не герой.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<VoyageEvent> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
        told.append(&mut world.voyage.events);
    }
    told
}

/// То же, но враги исчезают, едва придут.
fn live_in_peace(world: &mut GameWorld, seconds: f64) -> Vec<VoyageEvent> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        told.append(&mut live(world, STEP));
        world.phantoms.clear();
        world.ninjas.clear();
    }
    told
}

fn fuel(world: &GameWorld) -> f64 {
    world.voyage.rocket.as_ref().unwrap().fuel
}

fn wall(world: &mut GameWorld, dx: i32, rows: std::ops::Range<i32>, tile: Tile) {
    for up in rows {
        world.set_tile(PAD + dx, FLOOR - 1 - up, tile.0);
    }
}

#[test]
fn core_beside_the_rocket_brings_the_last_night() {
    let mut world = yard();
    assert!(!world.clock.is_night());
    core(&mut world, 10);
    let told = live(&mut world, STEP);
    assert_eq!(told, [VoyageEvent::LastNight]);
    let words = told[0].words(&world);
    assert!(words.starts_with("Последняя ночь! Котолёт заправляется 90 с,"));
    assert!(words.ends_with("Крепость «Палатка» держит их!"), "{words}");
    assert!(world.voyage.siege.fuels && world.clock.is_night());
    // Из четырёх ниндзя и четырёх теней сразу приходят один и две, остальные — потом.
    assert_eq!((world.ninjas.len(), world.phantoms.len()), (1, 2));
}

#[test]
fn arcs_lit_for_the_signal_leave_an_empty_rocket_alone() {
    let mut world = yard();
    core(&mut world, 10);
    let cargo = world.voyage.rocket.as_mut().unwrap().hold.take();
    assert_eq!(live(&mut world, 1.0), []);
    let siege = &world.voyage.siege;
    assert_eq!((siege.core, siege.arcs, siege.fuels), (true, 6, false));
    assert!(!world.clock.is_night());
    // Погрузили — и сразу последняя ночь.
    world.voyage.rocket.as_mut().unwrap().hold = cargo;
    assert_eq!(live(&mut world, STEP), [VoyageEvent::LastNight]);
}

#[test]
fn far_core_or_a_missing_arc_does_not_fuel() {
    let mut world = yard();
    core(&mut world, 17);
    assert_eq!(live(&mut world, 1.0), []);
    assert!(!world.voyage.siege.core && !world.voyage.siege.fuels);

    let mut world = yard();
    core(&mut world, 16);
    world.rainbow.arcs = 0b1_1111;
    assert_eq!(live(&mut world, 1.0), []);
    let siege = &world.voyage.siege;
    assert_eq!((siege.core, siege.arcs, siege.need), (true, 5, 6));
    // В знакомый край летают на трёх дугах.
    world.voyage.visited.push(Biome::Snow);
    world.rainbow.arcs = 0b111;
    assert_eq!(live(&mut world, STEP), [VoyageEvent::LastNight]);
}

#[test]
fn tank_fills_in_ninety_seconds_and_waves_come_on_the_way() {
    let mut world = yard();
    core(&mut world, 5);
    let told = live_in_peace(&mut world, 89.0);
    let raid = |last| VoyageEvent::Raid { last };
    assert_eq!(told, [VoyageEvent::LastNight, raid(false), raid(true)]);
    assert!(fuel(&world) < 1.0 && world.voyage.siege.fuels);
    assert_eq!(live_in_peace(&mut world, 1.1), [VoyageEvent::Full]);
    assert_eq!(fuel(&world), 1.0);
    assert!(!world.voyage.siege.fuels);
    // Полный бак второй раз не наполняют.
    assert_eq!(live_in_peace(&mut world, 2.0), []);
}

#[test]
fn dawn_sends_the_other_waves_away() {
    let mut world = yard();
    core(&mut world, 5);
    live_in_peace(&mut world, 1.0);
    world.clock.time = 0.3;
    assert_eq!(live_in_peace(&mut world, 89.5), [VoyageEvent::Full]);
}

#[test]
fn gnawed_shield_stops_the_fuel_until_it_grows() {
    let mut world = yard();
    core(&mut world, 5);
    live_in_peace(&mut world, 1.0);
    let before = fuel(&world);
    // Тень у самого корпуса точит щит по четыре в секунду.
    world.voyage.rocket.as_mut().unwrap().hp = 0.05;
    let raider = center((PAD + 2, FLOOR - 1));
    world.beckon(
        Cell {
            x: PAD + 2,
            y: FLOOR - 1,
        },
        mur_glitch_core::night::Shadow::Echo,
    );
    let mut told = Vec::new();
    while world.phantoms.is_empty() {
        world.voyage.rocket.as_mut().unwrap().hp = 0.05;
        told.append(&mut live(&mut world, STEP));
    }
    assert!(world.phantoms[0].position.distance_to(raider) < 32.0);
    told.append(&mut live(&mut world, 0.2));
    assert_eq!(told, [VoyageEvent::Paused(true)]);
    assert!(world.voyage.siege.paused);
    let watch = world.watch_rocket().unwrap();
    assert_eq!(watch.text, "Прогони всех от котолёта!");
    assert!(
        watch.detail.contains("— пауза! · щит 0/100"),
        "{}",
        watch.detail
    );

    let stopped = fuel(&world);
    assert!(stopped > before);
    let told = live_in_peace(&mut world, 6.4);
    assert_eq!((told, fuel(&world)), (vec![], stopped));
    let watch = world.watch_rocket().unwrap();
    assert_eq!((watch.text, watch.need), ("Щит котолёта растёт", 40));
    // До сорока он отрастает за семь секунд без малого.
    assert_eq!(live_in_peace(&mut world, 0.6), [VoyageEvent::Resumed]);
    assert!(fuel(&world) > stopped);
}

#[test]
fn fuel_waits_while_the_core_is_away() {
    let mut world = yard();
    core(&mut world, 5);
    live_in_peace(&mut world, 1.0);
    world.rainbow.arcs = 0b1_1111;
    assert_eq!(live_in_peace(&mut world, 1.0), [VoyageEvent::Paused(false)]);
    assert!(world.watch_rocket().is_none(), "об этом скажет само ядро");
    world.rainbow.arcs = ALL;
    assert_eq!(live_in_peace(&mut world, 1.0), [VoyageEvent::Resumed]);
}

#[test]
fn walls_towers_lamps_and_a_roof_make_a_fortress() {
    let mut world = yard();
    let strength = |world: &mut GameWorld| {
        live(world, 1.1);
        (world.voyage.siege.fort, world.voyage.siege.rank)
    };
    assert_eq!(strength(&mut world), (0, 0));
    wall(&mut world, 4, 0..4, Tile::STONE);
    assert_eq!(strength(&mut world), (4, 0));
    // Пятый блок делает столбец башней.
    wall(&mut world, 4, 4..5, Tile::STONE);
    assert_eq!(strength(&mut world), (15, 0));
    // Навес, под которым есть пол, — укрытие.
    wall(&mut world, -5, 3..4, Tile::LOG);
    assert_eq!(strength(&mut world), (26, 0));
    let lamp = Cell {
        x: PAD + 8,
        y: FLOOR - 1,
    };
    world.build(Machine::Burner, lamp).unwrap();
    assert_eq!(strength(&mut world), (31, 1));
    // Светильников считают не больше шести, а дальше двенадцати клеток — уже не двор.
    wall(&mut world, 9, 1..12, Tile::LIGHT_CRYSTAL);
    wall(&mut world, 13, 0..9, Tile::STONE);
    assert_eq!(strength(&mut world), (56, 1));
    for dx in 5..=7 {
        wall(&mut world, dx, 0..5, Tile::STONE);
    }
    assert_eq!(strength(&mut world), (101, 2));

    // За стенами каменного замка врагов вдвое меньше.
    core(&mut world, -8);
    let told = live(&mut world, STEP);
    assert!(told[0].words(&world).contains("Крепость «Каменный замок»"));
    let last = VoyageEvent::Raid { last: true };
    assert_eq!((world.ninjas.len(), world.phantoms.len()), (0, 1));
    assert_eq!(live_in_peace(&mut world, 89.0).last(), Some(&last));
}

#[test]
fn siege_goes_on_after_the_file_is_opened() {
    use mur_glitch_core::world::save::{decode, encode};
    let mut world = yard();
    core(&mut world, 5);
    live_in_peace(&mut world, 40.0);
    let file = encode(&world.save());
    let mut copy = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(fuel(&copy), fuel(&world));
    // Прошедшие волны не повторяются, а нынешняя приходит сразу.
    let told = live(&mut copy, STEP);
    assert_eq!(told, [VoyageEvent::LastNight]);
    assert_eq!((copy.ninjas.len(), copy.phantoms.len()), (1, 1));
}
