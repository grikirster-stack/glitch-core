//! Мир из файла игры. Полная сверка с Godot — examples/verify_load.rs.
use mur_glitch_core::{
    beams::{Device, RED},
    catalog::{Item, Machine, Tile},
    godot::{Dictionary, Variant},
    inventory::{Inventory, Stack},
    legacy_save::{Error, LegacySave},
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, HEIGHT, WIDTH},
    world::{GameWorld, Input, Player, Reply, Tap, STEP, WILD},
    worldgen::{Cell, Place, World},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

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
    let world = World::generate_at(4242, Biome::Meadow, Place::Surface);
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
            ("tech", table([])),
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
    let world = GameWorld::open(save, PLAYER).unwrap();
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
    let mut world = GameWorld::open(save, PLAYER).unwrap();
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
fn door_waits_until_everyone_leaves() {
    let mut save = fresh();
    layer(&mut save, "tiles")[at(110, 5)] = Tile::LIGHT_DOOR.0;
    let ember = [("color", Variant::Int(1)), ("coal", Variant::Int(3))];
    let machines = vec![
        machine("Ember", [100, 5], ember),
        machine("Lever", [105, 5], [("on", Variant::Bool(true))]),
    ];
    build(&mut save, machines);
    let mut world = GameWorld::open(save, PLAYER).unwrap();
    let open = |world: &GameWorld| world.cells.tile(110, 5) == Tile::LIGHT_DOOR_OPEN.0;
    assert!(open(&world));
    // В проёме вышла тень, а теперь там ещё и котик.
    world.beckon(Cell { x: 110, y: 5 }, Shadow::Doppel);
    live(&mut world, 2.1);
    assert_eq!(world.phantoms.len(), 1);
    world.hero.position = Vec2::new(110.5 * 16.0, 5.5 * 16.0);
    let lever = number(&world, Machine::Lever);
    world.flip(lever);
    live(&mut world, 1.0);
    assert!(open(&world), "дверь не прихлопнула героя");
    let shades = std::mem::take(&mut world.phantoms);
    live(&mut world, 1.0);
    assert!(open(&world), "и одного его");
    world.hero.position = Vec2::new(5000.0, 300.0);
    world.phantoms = shades;
    live(&mut world, 1.0);
    assert!(open(&world), "и тень");
    world.phantoms.clear();
    live(&mut world, 0.3);
    assert!(!open(&world));
}

#[test]
fn a_day_is_long_and_the_sun_lights_embers() {
    let mut save = fresh();
    let ember = [("color", Variant::Int(2)), ("coal", Variant::Int(0))];
    build(&mut save, vec![machine("Ember", [100, 5], ember)]);
    set(&mut save, "game", "time_of_day", Variant::Float(0.04));
    let mut world = GameWorld::open(save, PLAYER).unwrap();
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
    let world = GameWorld::open(save, PLAYER).unwrap();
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
    let wild = World::generate_at(4242, Biome::Meadow, Place::Surface).plants;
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
    let world = GameWorld::open(save, PLAYER).unwrap();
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
        GameWorld::open(save, PLAYER).err()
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
    assert_eq!(GameWorld::open(save, PLAYER).err(), Some(Error::Old));
}

/// Миры прошлых релизов открываются, как в игре: чего тогда не было, встаёт на своё место.
#[test]
fn worlds_of_past_releases_open() {
    let open = |file: &[u8]| GameWorld::open(LegacySave::read(file).unwrap(), PLAYER).unwrap();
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
            machine("Chest", [100, 6], [("slots", slots)]),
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
    assert!(GameWorld::open(save, PLAYER).is_ok());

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
            "terminal_chapters",
            "vents",
            "sky",
        ] {
            set(&mut save, "world", key, junk.clone());
        }
        for key in ["read_chapters", "fragments"] {
            set(&mut save, "tech", key, junk.clone());
        }
        for key in ["time_of_day", "game_time", "plants", "flora"] {
            set(&mut save, "game", key, junk.clone());
        }
        if let Some(Variant::Array(machines)) = save.data.get_mut("machines") {
            for machine in machines {
                for key in ["slots", "value", "stored"] {
                    if let Some(field) = machine.get_mut(key) {
                        *field = junk.clone();
                    }
                }
            }
        }
        assert!(GameWorld::open(save, PLAYER).is_ok());
    }
}

/// Середина клетки в пикселях мира.
fn middle(x: i32, y: i32) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8))
}

fn dig(x: i32, y: i32) -> Input {
    let hands = Hands {
        at: middle(x, y),
        dig: true,
        place: false,
    };
    Input {
        hands,
        ..Input::default()
    }
}

/// Котик стоит на острове посреди неба, над землёй на лугу.
fn island(world: &mut GameWorld, x: i32, y: i32) {
    for x in x - 3..=x + 3 {
        world.set_tile(x, y + 1, Tile::STONE.0);
    }
    world.hero.position = Vec2::new(middle(x, y).x(), f64::from(y * 16 + 5));
}

#[test]
fn dug_block_falls_and_ends_up_in_the_bag() {
    let mut world = GameWorld::open(fresh(), PLAYER).unwrap();
    island(&mut world, 100, 10);
    world.set_tile(102, 10, Tile::COAL_ORE.0);
    for _ in 0..600 {
        world.play(dig(102, 10));
    }
    assert_eq!(world.cells.tile(102, 10), Tile::AIR.0);
    assert_eq!(world.bag.count_of(Item::COAL), 1);
    assert!(world.drops.list.is_empty());
}

#[test]
fn lucky_paws_find_a_second_ore_now_and_then() {
    let skills = Skills(3 << 8); // «Котячья удача» выучена до конца.
    let mut world = GameWorld::open(fresh(), Player { skills, ..PLAYER }).unwrap();
    world.bag.slots[20] = Stack::new(Item::CLAW_PICK_CRYSTAL, 1);
    island(&mut world, 100, 10);
    let mut dug = 0;
    while dug < 400 {
        world.set_tile(102, 10, Tile::COAL_ORE.0);
        while world.cells.tile(102, 10) != Tile::AIR.0 {
            world.play(dig(102, 10));
        }
        dug += 1;
    }
    for _ in 0..600 {
        world.play(Input::default());
    }
    let lying = world.drops.list.iter().map(|drop| drop.stack.count);
    let found = world.bag.count_of(Item::COAL) + lying.sum::<u32>();
    assert!((480..560).contains(&found), "из 400 клеток {found}");
}

#[test]
fn village_foundation_is_not_dug() {
    let mut world = GameWorld::open(fresh(), PLAYER).unwrap();
    let village = world.land.village.as_ref().unwrap().cell;
    let (x, y) = (village.x, village.y);
    assert!(world.land.is_protected(x, y));
    let floor = world.cells.tile(x, y);
    world.hero.position = middle(x, y - 2);
    for _ in 0..300 {
        world.play(dig(x, y));
    }
    assert_eq!(world.cells.tile(x, y), floor);
}

#[test]
fn door_opens_beside_the_hero_and_does_not_close_on_him() {
    let mut world = GameWorld::open(fresh(), PLAYER).unwrap();
    island(&mut world, 100, 10);
    let (door, nowhere) = (Cell { x: 101, y: 10 }, Cell { x: 300, y: 5 });
    let press = |world: &mut GameWorld, aim| {
        world.touch(aim, false);
        world.touch(aim, true)
    };
    assert_eq!(press(&mut world, nowhere), None);
    world.set_tile(101, 10, Tile::DOOR.0);
    assert_eq!(world.tap(middle(300, 5), true), None);
    assert_eq!(world.tap(middle(101, 10), true), Some(Tap::Use));
    assert_eq!(press(&mut world, nowhere), Some(Reply::Switched(door)));
    assert_eq!(world.touch(door, true), None, "клавишу ещё не отпустили");
    assert_eq!(world.cells.tile(101, 10), Tile::DOOR_OPEN.0);
    assert_eq!(press(&mut world, door), Some(Reply::Switched(door)));
    assert_eq!(world.cells.tile(101, 10), Tile::DOOR.0);
    press(&mut world, door);
    world.hero.position = middle(101, 10);
    assert_eq!(press(&mut world, door), Some(Reply::Blocked(door)));
    assert_eq!(world.cells.tile(101, 10), Tile::DOOR_OPEN.0);
}

#[test]
fn profile_and_gifts_change_the_hero() {
    let mut save = fresh();
    set(&mut save, "player", "perks", Variant::Int(0b1000)); // «Рыбий хвост».
    let skills = Skills(2 << 12 | 1 << 4); // Рюкзак и здоровье.
    let world = GameWorld::open(save, Player { skills, ..PLAYER }).unwrap();
    assert_eq!((world.traits.max_hp, world.hero.hp), (115.0, 115.0));
    assert_eq!((world.traits.air, world.hero.air), (2.0, 20.0));
    assert_eq!(world.bag.open(), 30);

    let mut workshop = fresh();
    set(&mut workshop, "game", "creative", Variant::Bool(true));
    let world = GameWorld::open(workshop, PLAYER).unwrap();
    assert_eq!(world.bag.open(), Inventory::SIZE);
}
