//! Новая мастерская на обычном холсте (ADR-011, CreativeSlots.session).
use mur_glitch_core::{
    catalog::{balance::START_TIME, Item},
    hero::{Hurt, MAX_HP},
    inventory::{Inventory, Stack},
    math::Vec2,
    skills::{Skill, Skills},
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Pace, Player, Purse, Unready,
    },
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: true,
};

#[test]
fn workshop_starts_with_the_same_land_kit_and_skills_as_a_game() {
    let mut player = PLAYER;
    player.skills.set(Skill::Health, 2);
    let mut game = GameWorld::new(4242, Biome::Snow, player);
    game.give_kit();
    let mut shop = GameWorld::new_workshop(4242, Biome::Snow, player, 2);
    assert_eq!(shop.title, "Мастерская 2");
    assert_eq!(shop.land.biome, Biome::Snow);
    assert_eq!(shop.land.seed, 4242);
    assert_eq!(shop.hero.position, game.spawn);
    assert!(shop.cells.tiles() == game.cells.tiles() && shop.explored == game.explored);
    assert_eq!((shop.clock.day, shop.clock.time), (1, START_TIME));
    assert_eq!(shop.clock.pace, Pace::Workshop);
    assert_eq!(shop.traits, game.traits);
    assert!(shop.hero.hp > MAX_HP && shop.hero.hp == shop.traits.max_hp);
    assert_eq!(shop.bag.hotbar(), player.hotbar);
    assert_eq!(shop.bag.slots, game.bag.slots);
    assert_eq!(shop.bag.seen, game.bag.seen);
    assert_eq!(shop.bag.open(), Inventory::SIZE);
    assert!(game.bag.open() < Inventory::SIZE);
    for plan in [Item::COLLECTOR, Item::SPORE_BED] {
        assert!(shop.team.blueprints.contains(plan));
    }

    let purse = Purse {
        fish: Some(100),
        ..Purse::default()
    };
    shop.take_purse(purse, 7);
    assert_eq!(shop.purse.fish, None);
    assert_eq!(shop.learn(Skill::Run), Err(Unready::Workshop));
    assert_eq!(shop.skills, player.skills);
    assert!(!shop.has_gifts());

    game.tires = true;
    shop.tires = true;
    assert!(game.fatigue_on());
    assert!(!shop.fatigue_on());
    game.play(Input::default());
    shop.play(Input::default());
    assert!(game.hero.fatigue > 0.);
    assert_eq!(shop.hero.fatigue, 0.);
    assert!(shop.clock.time > START_TIME);
}

#[test]
fn reopening_keeps_the_clock_and_bag_without_giving_the_kit_again() {
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 0);
    assert_eq!(world.title, "Мастерская 1");
    world.bag.slots[0] = Stack::EMPTY;
    world.bag.slots[Inventory::SIZE - 1] = Stack::new(Item::STONE, 8);
    world.clock.day = 3;
    world.clock.set_clock(3);
    let saved = decode(&encode(&world.save())).unwrap();
    let mut opened = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(opened.title, world.title);
    assert_eq!(opened.bag, world.bag);
    assert_eq!(opened.clock, world.clock);
    for shop in [&mut world, &mut opened] {
        assert!(shop.hero.safe && shop.is_workshop());
        assert_eq!(shop.danger(), 0.);
        assert!(!shop.hero.strike(500., Vec2::default(), Hurt::Shadow));
        shop.tires = true;
        for _ in 0..60 {
            shop.play(Input::default());
        }
        assert_eq!(shop.hero.fatigue, 0.);
        assert_eq!(shop.clock.time, 0.85);
        assert!(shop.phantoms.is_empty() && shop.ninjas.is_empty());
    }
}

#[test]
fn numbers_above_the_last_slot_use_its_title() {
    let world = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, usize::MAX);
    assert_eq!(world.title, "Мастерская 3");
}
