//! Мир из файла игры. Полная сверка с Godot — examples/verify_load.rs.
use mur_glitch_core::{
    beams::{Device, RED},
    catalog::{Item, Machine, Tile},
    godot::{Dictionary, Variant},
    legacy_save::{Error, LegacySave},
    math::Vec2,
    terrain::{Biome, HEIGHT, WIDTH},
    world::{GameWorld, STEP, WILD},
    worldgen::{Cell, Place, World},
};

const HOTBAR: usize = 10;

fn text(value: &str) -> Variant {
    Variant::String(value.into())
}

fn table<const N: usize>(fields: [(&str, Variant); N]) -> Variant {
    let fields = fields.map(|(key, value)| (text(key), value));
    Variant::Dictionary(Dictionary(fields.into()))
}

fn ints(numbers: &[i64]) -> Variant {
    Variant::Array(numbers.iter().map(|&n| Variant::Int(n)).collect())
}

/// Файл только что созданного мира: 4242, Мурград на лугу.
fn fresh() -> LegacySave {
    let world = World::generate_at(4242, 4242, Biome::Meadow, Place::Surface);
    let water = world
        .tiles
        .iter()
        .map(|&tile| 8 * u8::from(tile == Tile::WATER.0));
    let layers = table([
        ("w", Variant::Int(WIDTH as i64)),
        ("h", Variant::Int(HEIGHT as i64)),
        ("village_mode", Variant::Int(0)),
        ("village_way", Variant::Int(1)),
        ("ski_arches", Variant::Int(1)),
        ("fluid", Variant::PackedByteArray(water.collect())),
        (
            "explored",
            Variant::PackedByteArray(vec![0; WIDTH * HEIGHT]),
        ),
        ("tiles", Variant::PackedByteArray(world.tiles.into())),
    ]);
    LegacySave {
        data: table([
            ("version", Variant::Int(3)),
            ("seed", Variant::Int(4242)),
            ("biome", text("meadow")),
            ("world_pack", text("")),
            ("world", layers),
            ("machines", Variant::Array(Vec::new())),
            ("items", Variant::Array(Vec::new())),
            (
                "player",
                table([("pos", Variant::Vector2([5000.0, 300.0]))]),
            ),
            ("game", table([("day_number", Variant::Int(5))])),
        ]),
    }
}

fn at(x: usize, y: usize) -> usize {
    y * WIDTH + x
}

fn layer<'a>(save: &'a mut LegacySave, key: &str) -> &'a mut Vec<u8> {
    match save.data.get_mut("world").unwrap().get_mut(key) {
        Some(Variant::PackedByteArray(layer)) => layer,
        other => panic!("{key} — не слой, а {other:?}"),
    }
}

fn set(save: &mut LegacySave, section: &str, key: &str, value: Variant) {
    let section = save.data.get_mut(section).unwrap();
    if let Some(place) = section.get_mut(key) {
        *place = value;
    } else if let Variant::Dictionary(fields) = section {
        fields.0.push((text(key), value));
    }
}

fn build(save: &mut LegacySave, machines: Vec<Variant>) {
    *save.data.get_mut("machines").unwrap() = Variant::Array(machines);
}

fn machine<const N: usize>(kind: &str, cell: [i32; 2], own: [(&str, Variant); N]) -> Variant {
    let Variant::Dictionary(mut fields) = table(own) else {
        unreachable!()
    };
    fields.0.push((text("kind"), text(kind)));
    fields.0.push((text("cell"), Variant::Vector2i(cell)));
    Variant::Dictionary(fields)
}

#[test]
fn beam_works_from_the_first_moment() {
    let mut save = fresh();
    let door = Tile::LIGHT_DOOR.0;
    layer(&mut save, "tiles")[at(110, 5)] = door;
    // Эту дверь открывал луч, которого больше нет.
    layer(&mut save, "tiles")[at(200, 5)] = Tile::LIGHT_DOOR_OPEN.0;
    let ember = [("color", Variant::Int(1)), ("coal", Variant::Int(3))];
    build(&mut save, vec![machine("Ember", [100, 5], ember)]);
    let world = GameWorld::open(save, HOTBAR).unwrap();
    assert_eq!(world.beams.light()[&at(105, 5)].any, RED);
    assert_eq!(world.cells.tile(110, 5), Tile::LIGHT_DOOR_OPEN.0);
    assert_eq!(world.cells.tile(200, 5), door);
}

fn number(world: &GameWorld, kind: Machine) -> usize {
    let found = world.buildings.iter().position(|b| b.kind == kind);
    found.expect("постройка на месте")
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        world.step();
    }
}

#[test]
fn burner_feeds_from_the_chest_beside_it_and_goes_out() {
    let mut save = fresh();
    let coal = i64::from(Item::COAL.0);
    let slots = Variant::Array(vec![ints(&[coal, 1])]);
    let machines = vec![
        machine("Chest", [99, 5], [("slots", slots)]),
        machine("Burner", [100, 5], []),
        machine("SignalLamp", [106, 5], []),
    ];
    build(&mut save, machines);
    let mut world = GameWorld::open(save, HOTBAR).unwrap();
    let dark = world.lights.at(106, 5);
    live(&mut world, 1.0);
    assert_eq!(world.beams.light()[&at(103, 5)].strong, RED);
    assert!(world.buildings[0].chest.as_ref().unwrap().slots[0].is_empty());
    assert!(world.lights.at(106, 5) > dark, "лампа горит");
    // Одна единица угля горит 22 секунды, другой взять негде.
    live(&mut world, 22.0);
    assert!(world.beams.light().is_empty());
    assert_eq!(world.lights.at(106, 5), dark);
}

#[test]
fn door_waits_for_the_hero_to_leave() {
    let mut save = fresh();
    layer(&mut save, "tiles")[at(110, 5)] = Tile::LIGHT_DOOR.0;
    let ember = [("color", Variant::Int(1)), ("coal", Variant::Int(3))];
    let machines = vec![
        machine("Ember", [100, 5], ember),
        machine("Lever", [105, 5], [("on", Variant::Bool(true))]),
    ];
    build(&mut save, machines);
    let mut world = GameWorld::open(save, HOTBAR).unwrap();
    let open = |world: &GameWorld| world.cells.tile(110, 5) == Tile::LIGHT_DOOR_OPEN.0;
    assert!(open(&world));
    world.hero.position = Vec2::new(110.5 * 16.0, 5.5 * 16.0);
    let lever = number(&world, Machine::Lever);
    world.flip(lever);
    live(&mut world, 1.0);
    assert!(open(&world), "дверь не прихлопнула героя");
    world.hero.position = Vec2::new(5000.0, 300.0);
    live(&mut world, 0.3);
    assert!(!open(&world));
}

#[test]
fn a_day_is_long_and_the_sun_lights_embers() {
    let mut save = fresh();
    let ember = [("color", Variant::Int(2)), ("coal", Variant::Int(0))];
    build(&mut save, vec![machine("Ember", [100, 5], ember)]);
    set(&mut save, "game", "time_of_day", Variant::Float(0.04));
    let mut world = GameWorld::open(save, HOTBAR).unwrap();
    // День и сумерки — четыре с половиной минуты, ночь — ещё полторы.
    live(&mut world, 269.0);
    assert!(!world.clock.is_night() && !world.beams.light().is_empty());
    live(&mut world, 2.0);
    assert!(world.clock.is_night() && world.beams.light().is_empty());
    assert_eq!(world.clock.day, 5);
    live(&mut world, 90.0);
    assert!(!world.clock.is_night() && !world.beams.light().is_empty());
    assert_eq!(world.clock.day, 6);
}

#[test]
fn chest_keeps_its_things_and_unknown_machines_are_skipped() {
    let mut save = fresh();
    let apple = i64::from(Item::APPLE.0);
    let slots = Variant::Array(vec![ints(&[apple, 7]), ints(&[0, 0]), ints(&[9999, 3])]);
    let things = [("slots", slots), ("owner_uid", Variant::Int(77))];
    let machines = vec![
        machine("Belt", [120, 6], []),
        machine("Chest", [100, 6], things),
        machine("Lever", [100, 6], []),
        machine("Mirror", [101, 6], [("dir", Variant::Int(-1))]),
        machine("Chest", [-3, 6], []),
    ];
    build(&mut save, machines);
    let world = GameWorld::open(save, HOTBAR).unwrap();
    let kinds: Vec<_> = world.buildings.iter().map(|b| b.kind).collect();
    assert_eq!(kinds, [Machine::Chest, Machine::Mirror]);
    let chest = world.buildings[0].chest.as_ref().unwrap();
    assert_eq!(
        (chest.slots[0].item, chest.slots[0].count),
        (Item::APPLE, 7)
    );
    assert!(chest.slots[1..].iter().all(|slot| slot.is_empty()));
    assert_eq!(chest.owner, Some(77));
    let mirror = world.beams.placed()[1];
    assert_eq!(
        (mirror.dir, mirror.device),
        (7, Device::Mirror { split: false })
    );
}

#[test]
fn planted_tree_joins_the_wild_ones() {
    let mut save = fresh();
    let wild = World::generate_at(4242, 4242, Biome::Meadow, Place::Surface).plants;
    let planted = Variant::Array(vec![
        text("sakura"),
        Variant::Int(50),
        Variant::Int(40),
        Variant::Float(100.0),
        Variant::Bool(true),
        Variant::Int(0x1111),
        text("Мурзик"),
    ]);
    set(&mut save, "game", "plants", Variant::Array(vec![planted]));
    let world = GameWorld::open(save, HOTBAR).unwrap();
    assert_eq!(world.plants.len(), wild.len() + 1);
    assert!(world.plants[..wild.len()]
        .iter()
        .all(|p| p.alive && p.born == WILD));
    let tree = world.plants.last().unwrap();
    assert_eq!((tree.ground, tree.born), (Cell { x: 50, y: 40 }, 100.0));
    assert_eq!((tree.by.as_str(), tree.dna), ("Мурзик", 0x1111));
}

#[test]
fn files_this_version_cannot_continue_are_refused() {
    let refuse = |change: &dyn Fn(&mut LegacySave)| {
        let mut save = fresh();
        change(&mut save);
        GameWorld::open(save, HOTBAR).err()
    };
    assert_eq!(refuse(&|_| ()), None);
    let field = |section: &'static str, key: &'static str, value: Variant| {
        refuse(&|save| set(save, section, key, value.clone()))
    };
    let hidden = Variant::Int(-1);
    assert_eq!(field("world", "village_mode", hidden), Some(Error::Old));
    assert_eq!(field("world", "w", Variant::Int(320)), Some(Error::Grid));
    let rename = |key, value| refuse(&|save| *save.data.get_mut(key).unwrap() = text(value));
    assert_eq!(rename("biome", "moon"), Some(Error::Newer));
    assert_eq!(rename("world_pack", "[world]"), Some(Error::Pack));

    let first = include_bytes!("../../tools/fixtures/saves/v0.20.0.sav");
    let save = LegacySave::read(first).unwrap();
    assert_eq!(GameWorld::open(save, HOTBAR).err(), Some(Error::Old));
}

/// Миры прошлых релизов открываются, как в игре: чего тогда не было, встаёт на своё место.
#[test]
fn worlds_of_past_releases_open() {
    let open = |file: &[u8]| GameWorld::open(LegacySave::read(file).unwrap(), HOTBAR).unwrap();
    let older = open(include_bytes!("../../tools/fixtures/saves/v0.60.0.sav"));
    let newer = open(include_bytes!("../../tools/fixtures/saves/v0.93.4.sav"));
    // Двор у Большого дерева появился между ними: без него не растёт и его яблоня.
    assert!(!older.yard_stands() && newer.yard_stands());
    let apple = |world: &GameWorld| {
        let cell = Cell { x: 306, y: 44 };
        world
            .plants
            .iter()
            .find(|plant| plant.ground == cell)
            .unwrap()
            .alive
    };
    assert!(!apple(&older) && apple(&newer));
    // Ядро из клетки стало постройкой.
    for world in [older, newer] {
        assert!(!world.cells.tiles().contains(&Tile::RELAY_CORE.0));
        let core = Cell { x: 42, y: 3 };
        let core = world
            .buildings
            .iter()
            .find(|building| building.cell == core);
        assert!(core.is_some_and(|core| (core.kind, core.hp) == (Machine::RainbowCore, 300.0)));
    }
}

/// Чужой файл может нести что угодно: на чепуху меняем разделы, потом их поля.
#[test]
fn nonsense_in_a_file_does_not_crash() {
    let full = || {
        let mut save = fresh();
        let slots = Variant::Array(vec![ints(&[61, 5, 0x1111])]);
        let machines = vec![
            machine("Chest", [100, 6], [("slots", slots), ("output", table([]))]),
            machine("Counter", [101, 6], [("value", Variant::Int(3))]),
            machine("Accumulator", [102, 6], [("stored", Variant::Float(5.0))]),
        ];
        build(&mut save, machines);
        save
    };
    let mut save = full();
    for (section, junk) in [
        ("game", Variant::Nil),
        ("machines", Variant::Int(3)),
        ("items", ints(&[1])),
        ("player", text("🐟")),
    ] {
        *save.data.get_mut(section).unwrap() = junk;
    }
    assert!(GameWorld::open(save, HOTBAR).is_ok());

    for junk in [
        Variant::Nil,
        Variant::Int(i64::MIN),
        Variant::Float(f64::NAN),
        text("🐟"),
        ints(&[1]),
        table([("x", Variant::Nil)]),
        Variant::PackedByteArray(vec![255; 13]),
        Variant::PackedInt32Array(vec![-1, 1 << 30, 3, 90, 7]),
    ] {
        let mut save = full();
        for key in [
            "fluid_queue",
            "sky_cut",
            "sheath",
            "surface",
            "terminals",
            "vents",
        ] {
            set(&mut save, "world", key, junk.clone());
        }
        for key in ["time_of_day", "game_time", "plants", "flora"] {
            set(&mut save, "game", key, junk.clone());
        }
        if let Some(Variant::Array(machines)) = save.data.get_mut("machines") {
            for machine in machines {
                for key in ["slots", "output", "value", "stored"] {
                    if let Some(field) = machine.get_mut(key) {
                        *field = junk.clone();
                    }
                }
            }
        }
        assert!(GameWorld::open(save, HOTBAR).is_ok());
    }
}
