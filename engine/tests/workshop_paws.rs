//! Копка и рубка в мастерской (ADR-011, tools/scenarios/creative_fly.gd).
use mur_glitch_core::{
    body::center,
    catalog::Tile,
    math::Vec2,
    paws::{Event, Hands, Refusal},
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Pace, Player, Tended},
    worldgen::Area,
};

const ROW: i32 = 10;

/// Пустая площадка над лугом. Справа до края доходит лапа.
fn workshop() -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(4242, Biome::Meadow, player);
    world.clock.pace = Pace::Workshop;
    world.hero.safe = true;
    for x in 99..=105 {
        for y in 0..=ROW {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, ROW + 1, Tile::STEEL.0);
    }
    world.hero.teleport(center((100, ROW)).offset(0., -3.1));
    world
}

fn dig(world: &mut GameWorld, at: Vec2, steps: usize) {
    let hands = Hands {
        at,
        dig: true,
        place: false,
    };
    for _ in 0..steps {
        world.play(Input {
            hands,
            ..Input::default()
        });
    }
}

#[test]
fn first_click_is_instant_and_holding_breaks_one_stone_at_a_time() {
    let mut world = workshop();
    for x in 101..=105 {
        world.set_tile(x, ROW, Tile::STONE.0);
    }
    let at = center((105, ROW));
    let gone = |world: &GameWorld| {
        (101..=105)
            .filter(|&x| world.cells.tile(x, ROW) == Tile::AIR.0)
            .count()
    };
    dig(&mut world, at, 1);
    assert_eq!(gone(&world), 1);
    assert_eq!(world.cells.tile(101, ROW), Tile::AIR.0);

    // Отпустили на один кадр. Новый клик не ждёт конца паузы.
    world.play(Input::default());
    dig(&mut world, at, 1);
    assert_eq!(gone(&world), 2);
    // После шести вычитаний 1/60 из 0,1 у Godot остаётся положительный остаток.
    dig(&mut world, at, 6);
    assert_eq!(gone(&world), 2);
    dig(&mut world, at, 1);
    assert_eq!(gone(&world), 3);
    dig(&mut world, at, 8);
    assert_eq!(gone(&world), 4);
    assert_eq!(world.cells.tile(105, ROW), Tile::STONE.0);
    assert!(world.drops.list.is_empty());
}

#[test]
fn workshop_can_break_a_protected_foundation_but_not_bedrock() {
    let mut world = workshop();
    let x = 102;
    world.land.protected.push(Area {
        x,
        y: ROW,
        w: 1,
        h: 1,
    });
    world.set_tile(x, ROW, Tile::STEEL.0);
    world.set_tile(x + 1, ROW, Tile::BEDROCK.0);
    let guarded = Event::Refused {
        cell: (x, ROW),
        why: Refusal::Guarded,
    };
    world.clock.pace = Pace::Game;
    world.hero.safe = false;
    let tap = center((x, ROW));
    assert!(world.aim_to_dig(tap, false).is_none());
    dig(&mut world, center((x, ROW)), 1);
    assert!(world.paws.events.contains(&guarded));
    assert_eq!(world.paws.aim, None);
    assert_eq!(world.cells.tile(x, ROW), Tile::STEEL.0);
    world.play(Input::default());

    world.clock.pace = Pace::Workshop;
    world.hero.safe = true;
    assert_eq!(world.aim_to_dig(tap, false).unwrap().at, tap);
    dig(&mut world, tap, 1);
    assert!(!world.paws.events.contains(&guarded));
    assert_eq!(world.cells.tile(x, ROW), Tile::AIR.0);
    world.play(Input::default());
    assert!(world.aim_to_dig(center((x + 1, ROW)), false).is_none());
    dig(&mut world, center((x + 1, ROW)), 10);
    assert_eq!(world.paws.aim, None);
    assert_eq!(world.cells.tile(x + 1, ROW), Tile::BEDROCK.0);
}

#[test]
fn unsupported_trunk_and_crown_fall_without_dropping_logs() {
    let mut world = workshop();
    let x = 102;
    world.set_tile(x, ROW, Tile::STONE.0);
    world.set_tile(x, ROW - 1, Tile::TREE.0);
    world.set_tile(x, ROW - 2, Tile::TREE.0);
    world.set_tile(x, ROW - 3, Tile::LEAVES.0);
    dig(&mut world, center((x, ROW)), 1);
    for y in ROW - 3..=ROW {
        assert_eq!(world.cells.tile(x, y), Tile::AIR.0);
    }
    assert!(world.drops.list.is_empty());
}

#[test]
fn chopping_a_live_tree_takes_nine_steps_and_still_gives_seeds() {
    let mut world = workshop();
    let tree = world
        .plants
        .iter()
        .position(|p| {
            !p.anchor
                && p.is_grown(world.clock.seconds)
                && p.kind.is_tree()
                && p.kind.breed().chop >= 1.
        })
        .unwrap();
    let seed = world.plants[tree].kind.breed().seed;
    let at = world.plants[tree].root.offset(0., -16.);
    world.hero.teleport(at.offset(-24., 0.));
    assert!(world.set_flying(true));
    assert_eq!(world.chop_target(at), Some(tree));
    dig(&mut world, at, 8);
    assert!(world.plants[tree].alive && world.paws.progress > 0.);
    dig(&mut world, at, 1);
    let Some(Tended::Felled { plant, seeds }) = world.tended else {
        panic!("дерево не срублено за 0,15 с");
    };
    assert_eq!(plant, tree);
    assert!(!world.plants[tree].alive);
    assert!((1..=2).contains(&seeds));
    let dropped = world.drops.list.iter().map(|drop| drop.stack);
    let actual: u32 = dropped.filter(|s| s.item == seed).map(|s| s.count).sum();
    assert_eq!(actual, seeds);
    let saved = world.save();
    assert_eq!(saved.get("player").unwrap().int("chopped", 0), 1);
}
