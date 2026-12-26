//! «Играть на этой карте» из tools/scenarios/creative_maps.gd.
use mur_glitch_core::{
    catalog::{balance::START_TIME, Item, Machine, Tile},
    godot::Variant,
    hero::MAX_HP,
    inventory::{Inventory, Stack},
    legacy_save::Error,
    math::Vec2,
    night::Shadow,
    skills::{Skill, Skills},
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Pace, PlayMapError, Player,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn open(tree: &Variant, player: Player) -> GameWorld {
    GameWorld::open(decode(&encode(tree)).unwrap(), player).unwrap()
}

#[test]
fn play_keeps_the_map_and_starts_one_regular_game() {
    let mut player = PLAYER;
    player.skills.set(Skill::Health, 2);
    player.skills.set(Skill::Bag, 1);
    player.auto_step = true;
    for flat in [false, true] {
        let mut shop = if flat {
            GameWorld::new_flat_workshop(4242, Biome::Snow, PLAYER, 2)
        } else {
            GameWorld::new_workshop(4242, Biome::Snow, PLAYER, 2)
        };
        let kit = shop.bag.slots;
        let cell = Cell { x: 200, y: 10 };
        shop.set_tile(cell.x, cell.y + 1, Tile::STONE.0);
        shop.build(Machine::Chest, cell).unwrap();
        let i = shop.building_at(cell).unwrap();
        let glass = Stack::new(Item::GLASS, 13);
        shop.buildings[i].chest.as_mut().unwrap().slots[0] = glass;
        shop.tires = true;
        shop.clock.day = 7;
        shop.clock.seconds = 1234.5;
        shop.clock.set_clock(3);
        shop.hero.position = Vec2::new(3050., 182.);
        shop.hero.hp = 5.;
        assert!(shop.set_flying(true));
        shop.bag.slots[0] = Stack::new(Item::RAINBOW_CORE, 1);
        shop.bag.slots[Inventory::SIZE - 1] = Stack::new(Item::STONE, 50);
        shop.bag.selected = 4;
        shop.bag.seen.insert(Item::RAINBOW_CORE);
        let mut editor = Variant::Nil;
        editor.set("zoom", 1.5);
        let game = shop.rest.get_mut("game").unwrap();
        game.set("editor", editor);
        game.set("wave", 3);
        game.set("nights_survived", 6);
        game.set("stats_mined", 23);
        let original = shop.save();

        let mut play = shop.play_map(player).unwrap();
        assert!(play.title.is_empty() && play.fatigue_on());
        play.title = "Моя карта".into();
        let saved = play.save();
        let game = saved.get("game").unwrap();
        assert!(game.flag("handmade", false) && !game.flag("creative", true));
        assert!(game.get("editor").is_none());
        for key in ["clock_mode", "wave", "nights_survived"] {
            assert_eq!(game.int(key, -1), 0);
        }
        assert_eq!(game.int("stats_mined", 0), 23);
        assert_eq!(saved.get("world_pack"), original.get("world_pack"));
        let opened = open(&saved, player);
        for world in [&play, &opened] {
            assert_eq!(world.title, "Моя карта");
            assert_eq!(world.clock.pace, Pace::Game);
            assert_eq!((world.clock.day, world.clock.time), (1, START_TIME));
            assert_eq!(world.clock.seconds, shop.clock.seconds);
            assert_eq!(world.hero.position, shop.hero.position);
            assert!(!world.hero.flying && !world.hero.safe);
            assert_eq!(world.skills, player.skills);
            assert!(world.traits.auto_step && world.hero.hp > MAX_HP);
            assert_eq!(world.hero.hp, world.traits.max_hp);
            assert_eq!(world.bag.open(), player.skills.bag_slots());
            assert_eq!(world.bag.selected, 0);
            assert_eq!(world.bag.slots, kit);
            assert!(world.bag.seen.contains(Item::RAINBOW_CORE));
            assert!(world.cells.tiles() == shop.cells.tiles());
            assert_eq!(world.land.ruins, shop.land.ruins);
            let i = world.building_at(cell).unwrap();
            assert_eq!(world.buildings[i].chest.as_ref().unwrap().slots[0], glass);
        }
        assert!(opened.save() == saved);
        assert!(shop.hero.flying && shop.save() == original);
        assert_eq!(play.play_map(player).err(), Some(PlayMapError::NotWorkshop));
    }
}

#[test]
fn playing_a_map_keeps_the_workshops_blueprints_even_when_empty() {
    let mut tree = GameWorld::new_workshop(1, Biome::Meadow, PLAYER, 1).save();
    for names in [vec![], vec!["COLLECTOR".into(), "CUSTOM".into()]] {
        let plans = Variant::PackedStringArray(names);
        tree.get_mut("game")
            .unwrap()
            .set("blueprints", plans.clone());
        let shop = open(&tree, PLAYER);
        let play = shop.play_map(PLAYER).unwrap();
        assert_eq!(play.known().blueprints, shop.known().blueprints);
        let saved = play.save();
        assert_eq!(saved.get("game").unwrap().get("blueprints"), Some(&plans));
    }
}

#[test]
fn reset_forgets_the_raid_but_keeps_the_pack_number_and_random_state() {
    let mut tree = GameWorld::new_workshop(1, Biome::Meadow, PLAYER, 1).save();
    let threat = tree.get_mut("threat").unwrap();
    threat.set("pack_seq", 71);
    threat.set("rng_state", -5159);
    threat.set("active", true);
    threat.set("night_day", 4);
    threat.set("budget", 50.);
    threat.set("spawned_total", 8);
    threat.set("relay_seen", true);
    threat.set("wave_pause", 7.);
    threat.set("spawn_timer", 3.);
    threat.set("roster", vec![Variant::from(Shadow::Echo.id())]);
    threat.set("last_raid_day", 3);
    threat.set("raid_side", "left");
    let mut unit = Variant::Nil;
    unit.set("delay", 4.);
    threat.set("raid_unit", unit);
    let shop = open(&tree, PLAYER);
    assert!(shop.night.active && !shop.night.roster.is_empty());
    let play = shop.play_map(PLAYER).unwrap();
    let opened = open(&play.save(), PLAYER);
    for world in [&play, &opened] {
        assert!(!world.night.active && world.night.roster.is_empty());
        let saved = world.save();
        let night = saved.get("threat").unwrap();
        assert_eq!(night.int("pack_seq", 0), 71);
        assert_eq!(night.int("rng_state", 0), -5159);
        assert!(!night.flag("relay_seen", true));
        for key in ["night_day", "spawned_total", "last_raid_day"] {
            assert_eq!(night.int(key, 0), 0);
        }
        for key in ["budget", "spawn_timer", "wave_pause"] {
            assert_eq!(night.float(key, -1.), 0.);
        }
        assert_eq!(night.text("raid_side", "нет"), "");
        for key in ["raid_entrance", "raid_section"] {
            assert_eq!(night.get(key), Some(&Variant::Vector2i([-1, -1])));
        }
        assert_eq!(night.float("raid_section_t", -1.), 0.);
        assert_eq!(
            night.get("raid_unit"),
            Some(&Variant::Dictionary(Default::default()))
        );
    }
}

#[test]
fn an_unsupported_pack_does_not_replace_the_workshop() {
    let mut shop = GameWorld::new_workshop(7, Biome::Meadow, PLAYER, 1);
    shop.rest.set("world_pack", "{}");
    let original = shop.save();
    let error = shop.play_map(PLAYER).err();
    assert_eq!(error, Some(PlayMapError::Save(Error::Pack)));
    assert!(shop.save() == original);
}
