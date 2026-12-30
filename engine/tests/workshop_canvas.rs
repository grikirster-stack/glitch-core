//! Ровная площадка в сохранении. Образец из Creative.canvas_text("flat", "meadow").
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::{Inventory, Stack},
    legacy_save::Error,
    lore::Lore,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Pace, Player,
    },
    worldgen::{Cell, World},
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: true,
};

const MEADOW: &str = concat!(
    r#"{"author":"Мастерская","description":"Холст мастерской: ровная земля без холмов, пещер и руды.","#,
    r#""format":"glitch-world/1","id":"canvas_flat","title":"Ровная площадка","#,
    r#""world":{"biome":"meadow","caves":0.0,"height":44,"hills":0.0,"lakes":0.0,"lava":0.0,"#,
    r#""ores":{"coal":0.0,"copper":0.0,"crystal":0.0,"iron":0.0,"scrap":0.0,"sulfur":0.0},"#,
    r#""plants":{"density":0.0},"trees":0.0,"tunnels":0}}"#,
);

fn open(tree: &Variant) -> GameWorld {
    GameWorld::open(decode(&encode(tree)).unwrap(), PLAYER).unwrap()
}

// Клетки приходят из файла, а дома, руины и таблички генератор строит заново.
fn check_land(land: &World, flat: &World) {
    assert_eq!((land.seed, land.biome), (flat.seed, flat.biome));
    assert_eq!(land.rng_state, flat.rng_state);
    assert_eq!(land.surface, flat.surface);
    assert_eq!(land.ruins, flat.ruins);
    assert_eq!(land.terminals, flat.terminals);
    assert_eq!(land.signs, flat.signs);
    assert_eq!(land.vents, flat.vents);
    assert_eq!(land.sky_cache, flat.sky_cache);
    assert_eq!(land.protected, flat.protected);
    assert_eq!(land.lamps, flat.lamps);
    assert_eq!(land.lianas, flat.lianas);
    assert_eq!(land.way, flat.way);
    assert_eq!(land.cables, flat.cables);
    assert_eq!(land.city.is_some(), flat.city.is_some());
    assert_eq!(land.houses.len(), flat.houses.len());
    for (a, b) in land.houses.iter().zip(&flat.houses) {
        assert_eq!((a.cell, &a.house), (b.cell, &b.house));
    }
    let a = land.village.as_ref().unwrap();
    let b = flat.village.as_ref().unwrap();
    assert_eq!((a.place, a.homes, a.burrow), (b.place, b.homes, b.burrow));
    assert!(!land.has_yard && land.resort.is_none() && land.lakes.is_empty());
    assert!(land.murosaur.is_none() && land.volcano.is_none() && land.peaks.is_empty());
}

#[test]
fn flat_workshops_reopen_with_their_buildings_edits_and_stopped_clock() {
    for biome in Biome::ALL {
        let flat = World::flat(31337, biome);
        let mut world = GameWorld::new_flat_workshop(31337, biome, PLAYER, 2);
        assert_eq!(world.title, "Мастерская 2");
        assert_eq!(world.clock.pace, Pace::Workshop);
        assert!(world.cells.tiles() == &*flat.tiles);
        world.clock.set_clock(3);
        let cell = Cell { x: 320, y: 10 };
        world.set_tile(cell.x, cell.y + 1, Tile::STEEL.0);
        world.build(Machine::Chest, cell).unwrap();
        let i = world.building_at(cell).unwrap();
        let stack = Stack::new(Item::GLASS, 13);
        world.buildings[i].chest.as_mut().unwrap().slots[0] = stack;

        let saved = world.save();
        assert_eq!(
            saved.text("world_pack", ""),
            MEADOW.replace("meadow", biome.id())
        );
        let opened = open(&saved);
        assert_eq!(opened.clock, world.clock);
        assert!(opened.is_workshop() && opened.hero.safe);
        assert_eq!(opened.bag.open(), Inventory::SIZE);
        assert_eq!(opened.bag, world.bag);
        assert!(opened.cells.tiles() == world.cells.tiles(), "{biome:?}");
        let i = opened.building_at(cell).unwrap();
        assert_eq!(opened.buildings[i].chest.as_ref().unwrap().slots[0], stack);
        check_land(&opened.land, &flat);
        assert!(opened.save() == saved, "{biome:?}");
    }
}

#[test]
fn playing_a_localized_map_in_another_land_keeps_the_home_canvas() {
    // «Играть на этой карте» сняло флаг мастерской, затем котолёт улетел в Снег.
    let home = 4242;
    let seed = Biome::Snow.seed(home);
    let mut tree = GameWorld::new_flat_workshop(seed, Biome::Snow, PLAYER, 1).save();
    tree.get_mut("game").unwrap().set("creative", false);
    tree.get_mut("voyage").unwrap().set("home_seed", home);
    let profile = MEADOW
        .replace("Мастерская", "工房")
        .replace("Ровная площадка", r#"Flat \"canvas\""#)
        .replace(
            "Холст мастерской: ровная земля без холмов, пещер и руды.",
            "A flat world.",
        );
    tree.set("world_pack", profile.as_str());

    let world = open(&tree);
    assert_eq!(world.clock.pace, Pace::Game);
    assert!(!world.hero.safe && world.bag.open() < Inventory::SIZE);
    assert_eq!(world.land.biome, Biome::Snow);
    assert!(world.land.resort.is_none());
    assert_eq!(world.land.lore.crew, Lore::generate(home, seed).crew);
    assert_eq!(world.save().text("world_pack", ""), profile);
}

/// Площадка — это свой текст слово в слово, а одно имя `canvas_flat` ничего не даёт. Битый файл не открывается, а
/// исправный — обычный мир сервера.
#[test]
fn the_canvas_id_does_not_whitelist_other_world_packs() {
    let world = GameWorld::new_flat_workshop(4242, Biome::Meadow, PLAYER, 1);
    let save = decode(&encode(&world.save())).unwrap();
    let open = |pack: Variant| {
        let mut save = save.clone();
        save.data.set("world_pack", pack);
        GameWorld::open(save, PLAYER)
    };
    let changed = |(from, to)| {
        let other = MEADOW.replacen(from, to, 1);
        assert_ne!(other, MEADOW);
        Variant::from(other.as_str())
    };
    for broken in [
        ("glitch-world/1", "glitch-world/2"),
        ("}}", "}"),
        ("}}", "}}{}"),
    ] {
        let opened = open(changed(broken));
        assert_eq!(opened.err(), Some(Error::Pack), "{broken:?}");
    }
    assert_eq!(open(1.into()).err(), Some(Error::Pack));
    for other in [
        ("canvas_flat", "canvas_custom"),
        ("meadow", "unknown"),
        ("44", "45"),
        (r#""trees":0.0"#, r#""trees":0"#),
        ("crystal", "diamond"),
        (r#""world":"#, r#""structures":[],"world":"#),
        ("Мастерская", r#"Workshop","rules":{},"author":"Workshop"#),
    ] {
        let pack = changed(other);
        let world = open(pack.clone()).unwrap();
        assert_eq!(world.save().get("world_pack"), Some(&pack), "{other:?}");
    }
}
