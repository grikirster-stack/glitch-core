//! Что убывает из лапы в игре и в мастерской (Player._spend_hand).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Input, Pace, Player},
    worldgen::Cell,
};

const ROW: i32 = 9;

fn island(workshop: bool) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(4242, Biome::Meadow, player);
    if workshop {
        world.clock.pace = Pace::Workshop;
        world.hero.safe = true;
    }
    for x in 96..=108 {
        for y in 0..=ROW {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, ROW + 1, Tile::GRASS.0);
    }
    world.hero.position = center((102, ROW)).offset(0., -3.);
    world
}

/// Нажать ПКМ с последней вещью в лапе и отпустить.
fn use_last(world: &mut GameWorld, x: i32, item: Item, keep: bool) {
    world.bag.slots[0] = Stack::new(item, 1);
    let hands = Hands {
        at: center((x, ROW)),
        place: true,
        ..Hands::default()
    };
    world.play(Input {
        hands,
        ..Input::default()
    });
    assert_eq!(world.bag.count_of(item), u32::from(keep), "{item:?}");
    world.play(Input::default());
}

#[test]
fn workshop_keeps_the_seed_block_wall_and_chest() {
    for workshop in [false, true] {
        let mut world = island(workshop);
        let before = world.plants.len();
        use_last(&mut world, 100, Item::SEED_APPLE, workshop);
        assert_eq!(world.plants.len(), before + 1);
        use_last(&mut world, 104, Item::PLANK_WALL, workshop);
        assert_eq!(world.backs[ROW as usize * WIDTH + 104], 2);
        use_last(&mut world, 104, Item::STONE, workshop);
        assert_eq!(world.cells.tile(104, ROW), Tile::STONE.0);
        let cell = Cell { x: 105, y: ROW };
        use_last(&mut world, cell.x, Item::CHEST, workshop);
        let chest = &world.buildings[world.building_at(cell).unwrap()];
        assert_eq!(chest.kind, Machine::Chest);
        assert_eq!(chest.chest.as_ref().unwrap().owner, Some(0));
    }
}

#[test]
fn even_in_the_workshop_the_rope_costs_a_cable() {
    for workshop in [false, true] {
        let mut world = island(workshop);
        world.clock.set_clock(3);
        use_last(&mut world, 100, Item::PYLON, workshop);
        world.bag.slots[1] = Stack::new(Item::CABLE, 1);
        use_last(&mut world, 104, Item::PYLON, workshop);
        assert_eq!(world.cable.ropes().count(), 1);
        assert_eq!(world.bag.count_of(Item::CABLE), 0);
        use_last(&mut world, 104, Item::GONDOLA, workshop);
        assert_eq!(world.cable.cabins.len(), 1);
    }
}

#[test]
fn food_stars_and_water_containers_still_leave_the_paw() {
    for workshop in [false, true] {
        let mut world = island(workshop);
        world.hero.hp = 50.;
        use_last(&mut world, 104, Item::APPLE, false);
        assert!(world.hero.hp > 50.);
        use_last(&mut world, 104, Item::NINJA_STAR, false);
        assert!(!world.stars.is_empty());
        world.set_tile(100, ROW, Tile::WATER.0);
        use_last(&mut world, 100, Item::BUCKET, false);
        assert_eq!(world.bag.count_of(Item::BUCKET_WATER), 1);
        world.set_tile(100, ROW, Tile::WATER.0);
        use_last(&mut world, 100, Item::FLASK, false);
        assert_eq!(world.bag.count_of(Item::FLASK_WATER), 1);
    }
}
