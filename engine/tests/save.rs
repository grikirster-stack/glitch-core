//! Мир записан и открыт снова: ничего не потерялось, а испорченный файл не открывается.
use mur_glitch_core::{
    beams::Device,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::{Error, LegacySave},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Player, Sower, Work,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn reopen(world: &GameWorld) -> GameWorld {
    let file = encode(&world.save());
    GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap()
}

/// Новый мир, где котик успел построить, выкопать и наследить.
fn lived_in(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    let (x, y) = (200, 10);
    let kinds = [
        Machine::Burner,
        Machine::Mirror,
        Machine::Latch,
        Machine::Delay,
        Machine::Counter,
        Machine::Chest,
        Machine::Accumulator,
        Machine::Pharos,
    ];
    for (right, kind) in (0..).zip(kinds) {
        let cell = Cell { x: x + right, y };
        world.build(kind, cell).unwrap();
        world.set_tile(cell.x, y + 1, Tile::STONE.0);
    }
    world.set_tile(x + 3, y - 3, Tile::DOOR.0);
    world.backs[(y as usize - 2) * 640 + x as usize] = 2;
    world.feed(
        world.building_at(Cell { x, y }).unwrap(),
        Stack::new(Item::COAL, 5),
    );
    let chest = world.building_at(Cell { x: x + 5, y }).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::with_dna(Item::SEED_APPLE, 3, 0x3421);
    slots[7] = Stack::new(Item::IRON_ORE, 40);
    world.bag.slots[2] = Stack::new(Item::GLASS, 12);
    world.bag.selected = 2;
    world.set_tile(x - 2, y + 1, Tile::STONE.0);
    world.hero.position = Vec2::new(f64::from(x * 16 - 24), f64::from(y * 16));
    world.pour(x + 40, 5, 20);
    world
        .drops
        .toss(Stack::new(Item::STONE, 2), Vec2::new(3300.0, 90.0));
    world.title = "Замок".into();
    // Одно растение срубили, другое посадили.
    world.fell(1).unwrap();
    world.set_tile(x + 20, y, Tile::GRASS.0);
    world.sower = Sower {
        dna: 0x2_032c_4321,
        coat: 1,
        nick: "Мурзик".into(),
    };
    world.bag.slots[2] = Stack::new(Item::SEED_BUSH, 2);
    world
        .sow_held(Cell {
            x: x + 20,
            y: y - 1,
        })
        .unwrap();
    for _ in 0..90 {
        world.play(Input::default());
    }
    world
}

#[test]
fn world_goes_through_the_file_unchanged() {
    for biome in [Biome::Meadow, Biome::Snow, Biome::City] {
        let mut world = lived_in(biome);
        let mut opened = reopen(&world);
        assert_eq!(opened.title, "Замок");
        assert_eq!(opened.bag, world.bag);
        assert!(opened.cells.tiles() == world.cells.tiles() && opened.backs == world.backs);
        assert_eq!(opened.beams.segments(), world.beams.segments());
        assert!(!opened.beams.segments().is_empty(), "луч горелки");
        let sapling = opened.plants.last().unwrap();
        assert!(!opened.plants[1].alive && sapling.by == "Мурзик" && sapling.dna != 0);
        // Второй раз пишется то же самое.
        assert!(opened.save() == world.save(), "{biome:?}");
        // Дальше оба мира живут одинаково. За две с небольшим секунды рыба подрастает в обоих.
        let walk = |world: &mut GameWorld| {
            for _ in 0..125 {
                world.play(Input::default());
            }
            world.save()
        };
        assert!(walk(&mut opened) == walk(&mut world), "{biome:?}");
    }
}

#[test]
fn worlds_of_the_godot_version_are_rewritten_whole() {
    for file in [
        include_bytes!("../../tools/fixtures/saves/v0.60.0.sav").as_slice(),
        include_bytes!("../../tools/fixtures/saves/v0.93.4.sav"),
    ] {
        let save = LegacySave::read(file).unwrap();
        // Разделы систем, которых в ядре ещё нет, доезжают нетронутыми.
        let kept = |tree: &Variant| {
            let game = tree.get("game").unwrap();
            let sections = ["tech", "threat", "voyage"].map(|key| tree.get(key).cloned());
            (
                sections,
                game.get("village").cloned(),
                game.get("farm").cloned(),
            )
        };
        let before = kept(&save.data);
        let world = GameWorld::open(save, PLAYER).unwrap();
        let opened = reopen(&world);
        assert!(kept(&opened.save()) == before);
        assert!(opened.save() == world.save());
    }
}

#[test]
fn workings_of_a_scheme_are_remembered() {
    let world = lived_in(Biome::Meadow);
    let opened = reopen(&world);
    let burner = |world: &GameWorld| {
        let i = world.building_at(Cell { x: 200, y: 10 }).unwrap();
        world.buildings[i].work.clone()
    };
    let (Work::Burner(now), Work::Burner(then)) = (burner(&opened), burner(&world)) else {
        panic!("это горелка");
    };
    assert_eq!((now.fuel, now.left), (then.fuel, then.left));
    let device = |world: &GameWorld, x| {
        let i = world.building_at(Cell { x, y: 10 }).unwrap();
        world.beams.placed()[i].device
    };
    assert!(matches!(device(&opened, 201), Device::Mirror { .. }));
    assert_eq!(device(&opened, 201), device(&world, 201));
}

#[test]
fn damaged_and_foreign_files_do_not_open() {
    let file = encode(&GameWorld::new(31337, Biome::Meadow, PLAYER).save());
    let error = |file: &[u8]| decode(file).err();
    assert_eq!(error(&file), None);
    assert_eq!(error(b"GCSV"), Some(Error::Foreign));
    assert_eq!(error(&file[..12]), Some(Error::Damaged));
    assert_eq!(error(&file[..file.len() - 1]), Some(Error::Damaged));
    // Один испорченный байт в любой части файла: контрольная сумма, заголовок ZSTD, клетки.
    for place in [16, 19, 22, 40, file.len() / 2, file.len() - 2] {
        let mut broken = file.clone();
        broken[place] ^= 0x20;
        assert_eq!(error(&broken), Some(Error::Damaged), "байт {place}");
    }
    for number in [4, 8] {
        let mut newer = file.clone();
        newer[number] += 1;
        assert_eq!(error(&newer), Some(Error::Newer));
    }
}

/// Котик в воздухе, с занятыми лапами: сохраниться можно на любом шаге.
#[test]
fn saving_in_the_middle_of_work_keeps_the_hero() {
    let mut world = lived_in(Biome::Meadow);
    let at = Vec2::new(f64::from(199 * 16), f64::from(11 * 16 + 8));
    let hands = Hands {
        at,
        dig: true,
        place: false,
    };
    for _ in 0..7 {
        world.play(Input {
            hands,
            ..Input::default()
        });
    }
    let opened = reopen(&world);
    let (now, then) = (&opened.hero, &world.hero);
    assert_eq!((now.position, now.velocity), (then.position, then.velocity));
    assert_eq!(
        (now.hp, now.on_ground, now.facing),
        (then.hp, then.on_ground, then.facing)
    );
}
