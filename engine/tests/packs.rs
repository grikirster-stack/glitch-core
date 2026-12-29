//! Миры сервера со своим файлом (docs/world-packs.md): Мурград открывается, а миры со своими правилами ждут.
use mur_glitch_core::{
    body::center,
    catalog::Machine,
    godot::Variant,
    hero::Keys,
    legacy_save::{Error, LegacySave},
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, KnockStage, Player,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURGRAD: &str = include_str!("../../worlds/murgrad.json");

/// Сохранение луга с этим файлом мира. Правее лагеря, как у Мурграда, табличка соседа и его сундук.
fn save(pack: &str) -> LegacySave {
    let mut tree = GameWorld::new(31337, Biome::Meadow, PLAYER).save();
    tree.set("world_pack", pack);
    let at = post(&tree);
    let mut machines = tree.list("machines").to_vec();
    machines.extend(
        ["KeeperPost", "Chest"]
            .into_iter()
            .zip(0..)
            .map(|(kind, dx)| {
                let mut machine = Variant::Nil;
                machine.set("kind", kind);
                machine.set("cell", Cell { x: at.x + dx, ..at });
                machine.set("permanent", true);
                machine
            }),
    );
    tree.set("machines", Variant::Array(machines));
    decode(&encode(&tree)).unwrap()
}

/// Свободная клетка над травой.
fn post(tree: &Variant) -> Cell {
    let world = tree.get("world").unwrap();
    let Some(Variant::PackedInt32Array(surface)) = world.get("surface") else {
        panic!("нет высот земли");
    };
    let x = 346;
    Cell {
        x,
        y: surface[x as usize] - 1,
    }
}

#[test]
fn murgrad_opens_as_an_ordinary_meadow_and_its_neighbor_is_away() {
    let saved = save(MURGRAD);
    let at = post(&saved.data);
    let mut world = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(world.keeper().as_deref(), Some("Пончик"));
    // Ни двора у лагеря, ни того, кто стучит снизу, в наших мирах нет.
    assert!(!world.land.has_yard && world.next_letter().is_none());
    assert!(GameWorld::new(31337, Biome::Meadow, PLAYER).land.has_yard);

    // Запас соседа заперт: положить можно, взять — нет.
    let chest = world.building_at(Cell { x: at.x + 1, ..at }).unwrap();
    assert!(world.is_foreign_chest(chest));
    assert!(!world.has_signs(chest));
    let is_foreign = |i: &usize| world.is_foreign_chest(*i);
    let chests = (0..world.buildings.len()).filter(|&i| world.buildings[i].chest.is_some());
    assert_eq!(
        chests.filter(is_foreign).count(),
        1,
        "остальные сундуки открыты"
    );

    world.hero.position = center((at.x, at.y));
    let press = Input {
        touch: true,
        hands: Hands {
            at: center((at.x, at.y)),
            ..Hands::default()
        },
        ..Input::default()
    };
    world.play(press);
    let words = "Тут живёт сосед Пончик. Сейчас он в отъезде — загляни позже";
    assert_eq!(world.said, [words]);
    // Держать E не значит слушать его каждый шаг, и табличку этим не снять.
    for _ in 0..180 {
        world.play(press);
        assert!(!world.said.iter().any(|said| said == words));
    }
    assert_eq!(
        world.building_at(at).map(|i| world.buildings[i].kind),
        Some(Machine::KeeperPost)
    );

    // Прожил и записался — файл мира на месте.
    for _ in 0..600 {
        world.play(Input {
            keys: Keys {
                right: true,
                ..Keys::default()
            },
            ..Input::default()
        });
    }
    assert_eq!(world.knock.stage, KnockStage::default());
    let back = decode(&encode(&world.save())).unwrap();
    assert_eq!(back.data.text("world_pack", ""), MURGRAD);
    assert_eq!(GameWorld::open(back, PLAYER).unwrap().save(), world.save());
}

#[test]
fn worlds_with_their_own_rules_or_blocks_are_not_opened_yet() {
    for pack in [
        include_str!("../../worlds/kosmosklon.json"),
        include_str!("../../worlds/rubber_forest.json"),
        include_str!("../../worlds/clockwork_yard.json"),
        "{}",
        "[]",
        "не файл мира",
        r#"{"format": "glitch-world/2"}"#,
        r#"{"format": "glitch-world/1", "rules": {"gravity": 0.5}}"#,
        r#"{"format": "glitch-world/1", "recipes": [1]}"#,
        r#"{"format": "glitch-world/1", "npcs": "Мура"}"#,
    ] {
        let opened = GameWorld::open(save(pack), PLAYER);
        assert_eq!(opened.err(), Some(Error::Pack), "{pack:.60}");
    }
    let plain = r#"{"format": "glitch-world/1", "rules": {}, "blocks": [], "keeper": {}}"#;
    let world = GameWorld::open(save(plain), PLAYER).unwrap();
    assert_eq!(world.keeper(), None);
}
