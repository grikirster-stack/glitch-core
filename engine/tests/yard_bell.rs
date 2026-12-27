//! Колокольчик у лагеря и выбор цели в настоящем дворе.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Tile},
    inventory::Stack,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{Deed, GameWorld, Player, Reply, Tap, Target},
    worldgen::Cell,
    yard,
};

const MISS: Cell = Cell { x: -1, y: -1 };

fn courtyard() -> (GameWorld, Target) {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let camp = world.land.camp;
    let cell = Cell {
        x: camp.x - 1,
        y: camp.y,
    };
    assert!(yard::visible(&world));
    world.bag.slots.fill(Stack::EMPTY);
    world.hero.teleport(yard::bell_center(camp));
    (
        world,
        Target {
            cell,
            deed: Deed::Bell,
        },
    )
}

#[test]
fn each_press_rings_once_and_does_not_spend_what_is_in_the_paw() {
    let (mut w, bell) = courtyard();
    let slot = w.bag.selected;
    let stack = Stack::new(Item::APPLE, 3);
    w.bag.slots[slot] = stack;
    assert_eq!(w.target(bell.cell), Some(bell));
    assert_eq!(w.target(MISS), Some(bell));
    w.ear.cues.clear();
    for answered in [true, false] {
        assert_eq!(w.touch(bell.cell, true), Some(Reply::Rang(answered)));
        for _ in 0..60 {
            assert_eq!(w.touch(bell.cell, true), None);
        }
        assert_eq!(w.touch(bell.cell, false), None);
    }
    assert_eq!(w.bag.slots[slot], stack);
    assert_eq!(w.ear.cues.len(), 2);
    for cue in w.ear.cues {
        assert_eq!(cue.sound, Sound::GondolaBell);
        assert_eq!(cue.volume, -6.0);
        assert_eq!(cue.pitch, (1.05..=1.2).into());
        assert_eq!(cue.at, None);
    }
}

#[test]
fn tapping_above_the_bell_leaves_the_players_own_action_alone() {
    let (mut w, bell) = courtyard();
    let at = yard::bell_center(w.land.camp);
    let above = at.offset(0., -18.);
    assert_eq!(w.tap(above, true), Some(Tap::Use));
    for item in [Item::STONE, Item::APPLE, Item::PETAL_R, Item::PETAL_RAINBOW] {
        w.bag.slots[w.bag.selected] = Stack::new(item, 1);
        assert_eq!(w.tap(at, true), Some(Tap::Use));
        assert_eq!(w.tap(above, true), None);
        assert_eq!(w.tap(above, false), Some(Tap::Use));
    }
    w.hero.teleport(at.offset(0., -28.));
    assert_eq!(w.target(bell.cell), Some(bell));
    w.hero.teleport(at.offset(0., -28.01));
    assert_ne!(w.target(bell.cell), Some(bell));
    assert_eq!(w.tap(at, false), None);
}

#[test]
fn a_direct_aim_wins_and_the_closer_target_wins_without_it() {
    let (mut w, bell) = courtyard();
    let camp = w.land.camp;
    let at = yard::bell_center(camp);
    let door = Cell {
        x: camp.x - 2,
        y: camp.y,
    };
    w.set_tile(door.x, door.y, Tile::DOOR.0);
    let gate = Target {
        cell: door,
        deed: Deed::Door,
    };
    assert_eq!(w.target(door), Some(gate));
    assert_eq!(w.target(MISS), Some(bell));
    let threshold = center((door.x, door.y));
    w.hero.teleport(threshold);
    assert_eq!(w.target(bell.cell), Some(bell));
    assert_eq!(w.target(MISS), Some(gate));
    w.hero.teleport((threshold + at) * 0.5);
    assert_eq!(w.target(MISS), Some(gate));
    w.hero.teleport(at);
    w.land.has_yard = false;
    assert_eq!(w.target(bell.cell), Some(gate));
    w.land.has_yard = true;
    assert_eq!(w.target(bell.cell), Some(bell));
}

#[test]
fn the_chest_at_camp_opens_without_ringing_the_bell() {
    let (mut w, bell) = courtyard();
    let camp = w.land.camp;
    let at = yard::bell_center(camp);
    let chest = Cell {
        x: camp.x + 1,
        y: camp.y,
    };
    if w.building_at(chest).is_none() {
        w.build(mur_glitch_core::catalog::Machine::Chest, chest)
            .unwrap();
    }
    let open = Target {
        cell: chest,
        deed: Deed::Open,
    };
    assert_eq!(w.target(chest), Some(open));
    assert_eq!(w.target(MISS), Some(bell));
    assert_eq!(w.touch(chest, true), Some(Reply::Foreign(chest)));
    assert_eq!(w.touch(chest, false), None);
    assert_eq!(w.tap(center((chest.x, chest.y)), false), Some(Tap::Use));
    w.hero.teleport(at.offset(17., 0.));
    assert_eq!(w.target(MISS), Some(open));
    assert_eq!(w.target(bell.cell), Some(bell));
    assert_eq!(w.touch(bell.cell, true), Some(Reply::Rang(true)));
}
