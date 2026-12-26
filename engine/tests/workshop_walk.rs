//! «Пройтись котиком» и возврат в редактор карты (ADR-011).
use mur_glitch_core::{
    beams::Device,
    body::center,
    catalog::{Item, Machine, Tile},
    drops::Drop,
    godot::Variant,
    hero::Nap,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player},
    worldgen::Cell,
};

fn workshop() -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    GameWorld::new_workshop(4242, Biome::Meadow, player, 1)
}

#[test]
fn landing_prefers_a_full_floor_and_skips_machines() {
    let mut world = workshop();
    let at = |x| center((x, 5)).offset(0., -4.);
    let point = center((100, 5));
    // Вода годится для свободного места, а половинка снега за пол не считается.
    world.set_tile(100, 5, Tile::WATER.0);
    world.set_tile(100, 6, Tile::SNOW_HALF.0);
    assert_eq!(world.stand_near(point), at(100));
    for x in [99, 101] {
        world.set_tile(x, 6, Tile::STONE.0);
    }
    assert_eq!(world.stand_near(point), at(99));
    world.build(Machine::Plate, Cell { x: 99, y: 5 }).unwrap();
    world.walk_from_editor(point);
    assert_eq!(world.hero.position, at(101));
    assert!(!world.hero.on_ground);
    assert_eq!(world.hero.velocity, Vec2::default());
}

#[test]
fn editing_keeps_the_home_and_releases_the_plate_and_the_item() {
    let mut world = workshop();
    world.clock.set_clock(2);
    let plate = Cell { x: 100, y: 8 };
    world.set_tile(100, 9, Tile::STONE.0);
    world.build(Machine::Plate, plate).unwrap();
    let i = world.building_at(plate).unwrap();
    let pressed = |world: &GameWorld| {
        matches!(
            &world.beams.placed()[i].device,
            Device::Gate { open: true, .. }
        )
    };
    let at = center((100, 8)).offset(0., -4.);
    world.hero.teleport(at);
    let stack = Stack::new(Item::GLASS, 2);
    let mut drop = Drop::new(stack, at.offset(32., 0.));
    drop.delay = 0.;
    world.drops.list.push(drop);
    world.play(Input::default());
    assert!(pressed(&world) && world.drops.list[0].is_pulled());

    let home = world.hero.position;
    let glass = world.bag.count_of(Item::GLASS);
    let clock = world.clock;
    assert!(world.set_flying(true));
    world.hero.velocity = Vec2::new(200., 20.);
    world.paws.aim = Some((101, 9));
    world.begin_editing();
    assert!(!world.hero.flying && world.paws.aim.is_none());
    for x in [0., 10240., -64., 11000.] {
        for _ in 0..6 {
            world.step_editing(Vec2::new(x, 2880.));
            assert_eq!(world.hero.position, home);
        }
    }
    assert!(!pressed(&world));
    assert_eq!(world.hero.velocity, Vec2::default());
    assert_eq!(world.clock.time, clock.time);
    assert!(world.clock.seconds > clock.seconds);
    assert_eq!(world.bag.count_of(Item::GLASS), glass);
    let drop = &world.drops.list[0];
    assert!(!drop.is_pulled() && drop.position.y > home.y);
    assert_eq!(drop.stack, stack);
    let saved = world.save();
    assert_eq!(
        saved.get("player").unwrap().get("pos"),
        Some(&Variant::Vector2([home.x, home.y]))
    );

    world.walk_from_editor(at);
    world.hero.sleep(Nap::Bed);
    world.hand = Stack::new(Item::GLASS, 1);
    world.begin_editing();
    assert!(world.hero.nap.is_none() && world.hand.is_empty());
    assert_eq!(world.bag.count_of(Item::GLASS), glass + 1);
}
