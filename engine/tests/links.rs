//! Кто с каким сундуком работает: рамки и стрелки, которые хозяин видит у своих построек. Полная сверка с Godot —
//! examples/verify_work.rs.
use mur_glitch_core::{
    body::center,
    catalog::{
        balance::{BASKET_REACH, PET_LINK_CELLS, WORK_CHEST_CELLS},
        Machine, Tile,
    },
    skills::Skills,
    terrain::Biome,
    world::{
        work::links::{Flow::*, Links, Reach},
        GameWorld, Player, Purse,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;

fn at(right: i32) -> Cell {
    Cell {
        x: 100 + right,
        y: FLOOR - 1,
    }
}

/// Ровный двор в небе с этими постройками.
fn yard(built: &[(Machine, i32)]) -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in 60..=140 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = center((100, FLOOR - 1)).offset(0., -3.);
    let purse = Purse {
        fish: Some(3),
        ..Purse::default()
    };
    world.take_purse(purse, 7);
    for &(kind, right) in built {
        world.build(kind, at(right)).unwrap();
    }
    world
}

fn links(world: &GameWorld, right: i32) -> Links {
    let i = world.building_at(at(right)).unwrap();
    assert!(world.has_links(i));
    world.links(i)
}

#[test]
fn arrows_lead_to_the_chests_a_place_works_with() {
    let built = [
        (Machine::Bench, 0),
        (Machine::Chest, -3),
        (Machine::Chest, 5),
        (Machine::RequestBox, 2),
        (Machine::Chest, 9),
        (Machine::Basket, 7),
    ];
    let mut world = yard(&built);
    let near = |right| (at(right), WORK_CHEST_CELLS, Reach::Chests);
    // Мастер берёт и из ящика червя, но кладёт только в сундуки. До дальнего сундука ему не достать.
    let bench = links(&world, 0);
    assert_eq!(bench.frames, [near(0)]);
    let takes = [2, -3, 5].map(|chest| (at(chest), at(0), Takes));
    let puts = [-3, 5].map(|chest| (at(0), at(chest), Puts));
    assert_eq!(bench.lines, [&takes[..], &puts].concat());

    let basket = links(&world, 7);
    assert_eq!(
        basket.frames,
        [near(7), (at(7), BASKET_REACH, Reach::Trees)]
    );
    assert_eq!(basket.lines, [5, 9].map(|chest| (at(7), at(chest), Puts)));

    // Те же стрелки видны и от сундука.
    let chest = links(&world, 5);
    assert_eq!(chest.frames, [near(5)]);
    let work = [
        (at(5), at(0), Takes),
        (at(0), at(5), Puts),
        (at(7), at(5), Puts),
    ];
    assert_eq!(chest.lines, work);

    // Сундук с замочком хозяйство не трогает, и связей у него нет.
    let locked = world.building_at(at(5)).unwrap();
    world.buildings[locked].chest.as_mut().unwrap().locked = true;
    assert_eq!(links(&world, 5), Links::default());
    assert_eq!(links(&world, 7).lines, [(at(7), at(9), Puts)]);
}

#[test]
fn a_cart_and_a_burrow_have_links_of_their_own() {
    let built = [
        (Machine::Chest, -1),
        (Machine::Cart, 0),
        (Machine::Burner, 4),
        (Machine::Chest, 8),
        (Machine::WormBurrow, 14),
        (Machine::WormFeeder, 11),
        (Machine::RequestBox, 18),
    ];
    let world = yard(&built);
    let cart = links(&world, 0);
    assert_eq!(cart.frames, []);
    assert_eq!(cart.lines, [(at(-1), at(0), Takes), (at(0), at(4), Puts)]);
    let burrow = links(&world, 14);
    assert_eq!(burrow.frames, [(at(14), PET_LINK_CELLS, Reach::Chests)]);
    assert_eq!(
        burrow.lines,
        [(at(11), at(14), Takes), (at(14), at(18), Puts)]
    );
    let burner = world.building_at(at(4)).unwrap();
    assert!(!world.has_links(burner));
}

/// Пока постройка в лапе, видно, кого она достанет, а сундук ведёт к тому, кому он нужен.
#[test]
fn links_are_seen_before_the_thing_is_placed() {
    let built = [
        (Machine::Bench, 0),
        (Machine::Basket, 9),
        (Machine::Chest, 13),
    ];
    let world = yard(&built);
    let near = |right| (at(right), WORK_CHEST_CELLS, Reach::Chests);
    let chest = world.links_ahead(Machine::Chest, at(3));
    assert_eq!(chest.frames, [near(3)]);
    let work = [
        (at(3), at(0), Takes),
        (at(0), at(3), Puts),
        (at(9), at(3), Puts),
    ];
    assert_eq!(chest.lines, work);
    // Далеко ото всех: у корзины сундук уже есть, а верстаку он нужен.
    let far = world.links_ahead(Machine::Chest, at(-10));
    assert_eq!(far.lines, []);
    let needs = (at(0), WORK_CHEST_CELLS, Reach::Needs);
    assert_eq!(far.frames, [near(-10), needs]);
    let stall = world.links_ahead(Machine::Stall, at(16));
    assert_eq!(stall.lines, [(at(13), at(16), Takes)]);
}
