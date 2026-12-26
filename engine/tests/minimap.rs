use mur_glitch_core::{
    art::pal,
    minimap::{self, Minimap, HEIGHT, WIDTH},
    skills::Skills,
    terrain::{self, tile, Biome},
    world::{GameWorld, Player},
    worldgen::{Cell, Terminal},
};

fn meadow() -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    GameWorld::new(31337, Biome::Meadow, player)
}

#[test]
fn rock_replaced_with_sand_changes_color_after_one_second() {
    let mut world = meadow();
    let y = i32::from(world.land.surface[0]);
    world.set_tile(0, y, tile::STONE);
    let mut map = Minimap::new(&world);
    let bottom = HEIGHT as i32 - 1;
    assert_eq!(map.image().get(0, bottom), pal::M_BASE);
    world.set_tile(0, y, tile::SAND);
    for _ in 0..59 {
        map.step(&world);
    }
    assert_eq!(map.image().get(0, bottom), pal::M_BASE);
    map.step(&world);
    assert_eq!(map.image().get(0, bottom), pal::SAND);
}

#[test]
fn ground_and_sky_building_use_the_two_roundings_of_the_hud() {
    let mut world = meadow();
    for x in 0..4 {
        world.land.surface[x] = 45;
        for y in 0..45 {
            world.set_tile(x as i32, y, tile::AIR);
        }
    }
    world.set_tile(0, 45, tile::SAND);
    let mut map = Minimap::new(&world);
    assert_eq!(map.image().get(0, 12), pal::SAND);
    world.set_tile(3, 44, tile::STEEL);
    map.refresh(&world);
    assert_eq!(map.image().get(0, 12), pal::METAL);
    world.set_tile(3, 44, tile::AIR);
    map.refresh(&world);
    assert_eq!(map.image().get(0, 12), map.image().get(0, 11));
    map.refresh(&world);
    assert_ne!(map.image().get(0, 12), pal::SAND);
}

#[test]
fn last_column_of_the_last_pixel_counts_but_leaves_do_not() {
    let mut world = meadow();
    let x = terrain::WIDTH as i32 - 1;
    let px = WIDTH as i32 - 1;
    for col in x - 2..=x {
        for row in 0..4 {
            world.set_tile(col, row, tile::AIR);
        }
    }
    let mut map = Minimap::new(&world);
    let sky = map.image().get(px, 0);
    world.set_tile(x, 3, tile::STEEL);
    map.refresh(&world);
    assert_eq!(map.image().get(px, 0), pal::METAL);
    world.set_tile(x, 3, tile::LEAVES);
    map.refresh(&world);
    assert_eq!(map.image().get(px, 0), sky);
}

#[test]
fn objects_need_the_center_of_the_pixel_and_camp_terminals_stay_hidden() {
    let mut world = meadow();
    let cell = Cell { x: 3, y: 3 };
    world.land.vents = vec![cell];
    let read = |chapter| Terminal {
        cell,
        chapter: Some(chapter),
    };
    world.land.terminals = vec![read(1), read(2)];
    world.explored.fill(0);
    world.explored[3 * terrain::WIDTH + 3] = 1;
    assert!(!minimap::open(&world, 0, 0));
    assert_eq!(minimap::vents(&world).count(), 0);
    assert_eq!(minimap::ruins(&world).count(), 0);
    world.explored[terrain::WIDTH + 1] = 1;
    assert!(minimap::open(&world, 0, 0));
    assert!(minimap::vents(&world).eq([(cell, false)]));
    assert!(minimap::ruins(&world).eq([cell]));
}
