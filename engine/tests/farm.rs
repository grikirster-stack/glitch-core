//! Хозяйство глазами игрока. Полная сверка с Godot — examples/verify_play.rs, verify_load.rs
//! и verify_registry.rs.
use mur_glitch_core::{
    beams::{Device, BLUE, GREEN, RED, WHITE},
    body::center,
    catalog::{balance::LIGHT_BUD_SEEN_CELLS, Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        herbarium, petal, Bud, Deed, FarmEvent, GameWorld, Input, PickedFlower, Player, PressState,
        Reply, Work, RAINBOW, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Пустое место в небе.
const YARD: Cell = Cell { x: 200, y: 16 };

fn at(right: i32, down: i32) -> Cell {
    Cell {
        x: YARD.x + right,
        y: YARD.y + down,
    }
}

fn world(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    world.hero.position = Vec2::new(5000.0, 300.0);
    world
}

/// Поставить постройку и повернуть, куда надо.
fn build(world: &mut GameWorld, kind: Machine, cell: Cell, dir: u8) -> usize {
    world.build(kind, cell).expect("место свободно");
    let i = world.building_at(cell).unwrap();
    for _ in 0..dir {
        world.turn(i).unwrap();
    }
    i
}

/// Горелка в этой клетке светит вправо минуту.
fn shine(world: &mut GameWorld, cell: Cell, color: u8) -> usize {
    let burner = build(world, Machine::Burner, cell, 0);
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("это горелка")
    };
    (flame.color, flame.left) = (color, 60.0);
    burner
}

fn stock(world: &mut GameWorld, chest: usize, stacks: &[(Item, u32)]) {
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, &(item, count)) in slots.iter_mut().zip(stacks) {
        *slot = Stack::new(item, count);
    }
}

fn stored(world: &GameWorld, chest: usize, item: Item) -> u32 {
    let slots = &world.buildings[chest].chest.as_ref().unwrap().slots;
    let same = slots.iter().filter(|slot| slot.item == item);
    same.map(|slot| slot.count).sum()
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        world.step();
    }
}

/// Встать рядом с вещью в лапе и нажать E.
fn press_e(world: &mut GameWorld, cell: Cell, item: Item, count: u32) -> Option<Reply> {
    world.hero.position = center((cell.x, cell.y - 1));
    world.bag.selected = 0;
    world.bag.slots[0] = Stack::new(item, count);
    world.touch(cell, false);
    world.touch(cell, true)
}

/// Белый луч растит волокно, грядка отдаёт его прессу, пресс — панели в сундук.
#[test]
fn a_farm_line_turns_white_light_into_panels() {
    let mut world = world(Biome::Meadow);
    shine(&mut world, at(0, 0), WHITE);
    let bed = build(&mut world, Machine::SporeBed, at(3, 0), 1);
    let press = build(&mut world, Machine::Press, at(3, 1), 3);
    let chest = build(&mut world, Machine::Chest, at(3, 2), 0);
    live(&mut world, 23.0);
    let Work::SporeBed(grown) = &world.buildings[bed].work else {
        panic!("это грядка")
    };
    assert_eq!(
        (grown.tray, grown.lit),
        (1, true),
        "по волокну за 12 секунд"
    );
    live(&mut world, 10.0);
    assert_eq!(stored(&world, chest, Item::PANEL), 4);
    let Work::Press(rest) = &world.buildings[press].work else {
        panic!("это пресс")
    };
    assert_eq!((rest.panels, rest.state()), (0, PressState::Idle));
}

/// Без сундука панели копятся в прессе, и он сам говорит, что встал.
#[test]
fn a_full_press_stops_and_says_so() {
    let mut world = world(Biome::Meadow);
    let chest = build(&mut world, Machine::Chest, at(0, 0), 0);
    stock(&mut world, chest, &[(Item::SPORE_FIBER, 9)]);
    build(&mut world, Machine::Press, at(1, 0), 2);
    let mut told = Vec::new();
    for _ in 0..(30.0 / STEP) as usize {
        world.step();
        told.extend(world.events.iter().copied());
    }
    assert_eq!(told, [FarmEvent::Press(at(1, 0), PressState::Full)]);
    assert_eq!(stored(&world, chest, Item::SPORE_FIBER), 3, "три порции");
    let reply = press_e(&mut world, at(1, 0), Item::NONE, 0);
    assert_eq!(reply, Some(Reply::Collected(Stack::new(Item::PANEL, 8))));
    assert_eq!(world.bag.count_of(Item::PANEL), 8);
}

/// Последние панели не лезут в сундук, и пресс жалуется, пока там не найдётся место.
#[test]
fn a_press_complains_while_the_chest_is_full() {
    let mut world = world(Biome::Meadow);
    let press = build(&mut world, Machine::Press, at(1, 0), 2);
    let chest = build(&mut world, Machine::Chest, at(2, 0), 0);
    stock(&mut world, chest, &[(Item::STONE, 1); 24]);
    let state = |world: &mut GameWorld| {
        world.step();
        match &mut world.buildings[press].work {
            Work::Press(press) => (press.panels, press.state()),
            _ => panic!("это пресс"),
        }
    };
    if let Work::Press(press) = &mut world.buildings[press].work {
        press.panels = 3;
    }
    assert_eq!(state(&mut world), (3, PressState::Full));
    let most = world.catalog.item(Item::PANEL).stack.into();
    stock(&mut world, chest, &[(Item::PANEL, most)]);
    assert_eq!(state(&mut world), (3, PressState::Full), "стопка полная");
    stock(&mut world, chest, &[(Item::PANEL, 1)]);
    assert_eq!(state(&mut world), (2, PressState::Idle));
}

/// Волокно в пресс и уголь в огонёк кладут чуть дальше, чем достаёт лапа.
#[test]
fn a_paw_loads_from_a_little_farther() {
    let mut world = world(Biome::Meadow);
    let press = build(&mut world, Machine::Press, at(0, 0), 0);
    build(&mut world, Machine::Ember, at(10, 0), 0);
    if let Work::Press(press) = &mut world.buildings[press].work {
        press.panels = 4;
    }
    let mut deeds = |cell: Cell, item: Item| {
        world.bag.slots[world.bag.selected] = Stack::new(item, 2);
        [30.0, 42.0, 50.0].map(|away| {
            world.hero.position = center((cell.x, cell.y)).offset(-away, 0.0);
            world.target(cell).map(|target| target.deed)
        })
    };
    let press = deeds(at(0, 0), Item::SPORE_FIBER);
    assert_eq!(press, [Some(Deed::Collect), Some(Deed::Load), None]);
    let ember = deeds(at(10, 0), Item::COAL);
    assert_eq!(ember, [Some(Deed::Use), Some(Deed::Load), None]);
}

/// Ящик заказа берёт только заказанное и не больше числа.
#[test]
fn a_press_fills_the_order_and_stops() {
    let mut world = world(Biome::Meadow);
    let press = build(&mut world, Machine::Press, at(1, 0), 2);
    let chest = build(&mut world, Machine::Chest, at(2, 0), 0);
    if let Work::Press(press) = &mut world.buildings[press].work {
        press.panels = 3;
    }
    // Ящик заказа в ядре пока не ставят, поэтому сундук становится им в файле.
    let mut tree = world.save();
    let Some(Variant::Array(buildings)) = tree.get_mut("machines") else {
        panic!("в файле есть постройки")
    };
    let order = Variant::from_iter([0, u32::from(Item::PANEL.0), 2]);
    buildings[chest].set("kind", "OrderBox");
    buildings[chest].set("orders", Variant::Array(vec![order]));
    let save = LegacySave { data: tree };
    let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
    live(&mut world, 0.2);
    assert_eq!(stored(&world, chest, Item::PANEL), 2);
    let state = match &world.buildings[press].work {
        Work::Press(press) => (press.panels, press.state()),
        _ => panic!("это пресс"),
    };
    assert_eq!(state, (1, PressState::Full));
}

#[test]
fn a_barrel_gathers_rain_under_the_open_sky() {
    let mut snow = world(Biome::Snow);
    let barrel = build(&mut snow, Machine::Barrel, YARD, 0);
    let water = |world: &GameWorld| match &world.buildings[barrel].work {
        Work::Barrel(barrel) => barrel.buckets(),
        _ => panic!("это бочка"),
    };
    let dry = press_e(&mut snow, YARD, Item::BUCKET, 1);
    assert_eq!(dry, Some(Reply::Status(YARD)));
    live(&mut snow, 181.0);
    assert_eq!(water(&snow), 1, "в снегу два ведра за сутки");
    let full = press_e(&mut snow, YARD, Item::BUCKET, 1);
    assert_eq!(full, Some(Reply::Switched(YARD)));
    assert_eq!(
        (water(&snow), snow.bag.count_of(Item::BUCKET_WATER)),
        (0, 1)
    );
    // Крыша в шести клетках над бочкой.
    snow.set_tile(YARD.x, YARD.y - 6, Tile::STONE.0);
    live(&mut snow, 200.0);
    assert_eq!(water(&snow), 0);
}

/// Датчик рядом с бочкой пускает луч, когда она полна или когда воды на донышке.
#[test]
fn a_sensor_watches_the_barrel() {
    let mut world = world(Biome::Meadow);
    let barrel = build(&mut world, Machine::Barrel, YARD, 0);
    let [full, low] = [(-1, 3), (1, 5)].map(|(right, mode)| {
        let cell = Cell {
            x: YARD.x + right,
            ..YARD
        };
        build(&mut world, Machine::Sensor, cell, mode)
    });
    let mut open = |water: f64| {
        if let Work::Barrel(barrel) = &mut world.buildings[barrel].work {
            barrel.water = water;
        }
        live(&mut world, 0.3);
        let gate = |i: usize| match world.beams.placed()[i].device {
            Device::Gate { open, .. } => open,
            _ => panic!("это датчик"),
        };
        [full, low].map(gate)
    };
    assert_eq!(open(4.0), [true, false]);
    assert_eq!(open(2.0), [false, false]);
    assert_eq!(open(0.5), [false, true]);
}

/// Каким лучом росток светили дольше, таким и раскроется. Три разных цвета дают радужный.
#[test]
fn a_bud_opens_in_the_colour_of_its_light() {
    let grow = |colors: &[u8]| {
        let mut world = world(Biome::Meadow);
        // Не первый цветок мира, у него своя скорость.
        world.blooms = 1;
        world.set_tile(at(3, 1).x, at(3, 1).y, Tile::GRASS.0);
        let bud = build(&mut world, Machine::LightBud, at(3, 0), 0);
        let lamp = shine(&mut world, at(0, 0), RED);
        while bloom(&world, bud) == 0 {
            let done = world.buildings[bud].progress;
            let color = colors[(done * colors.len() as f64) as usize % colors.len()];
            let Work::Burner(flame) = &mut world.buildings[lamp].work else {
                panic!("это горелка")
            };
            (flame.color, flame.left) = (color, 60.0);
            world.step();
        }
        (world, bud)
    };
    let (mut world, bud) = grow(&[BLUE]);
    assert_eq!((bloom(&world, bud), world.blooms), (BLUE, 2));
    let reply = press_e(&mut world, at(3, 0), Item::NONE, 0);
    assert_eq!(
        reply,
        Some(Reply::Plucked(PickedFlower {
            item: petal(BLUE),
            found: Some(1),
            have: 3,
            first_rocket: false
        }))
    );
    assert_eq!(world.bag.count_of(Item::PETAL_B), 3);
    assert_eq!((bloom(&world, bud), herbarium(&world.bag)), (0, 1));
    let (rainbow, bud) = grow(&[RED, GREEN, BLUE]);
    assert_eq!(bloom(&rainbow, bud), RAINBOW);
}

/// Раскрытый цветок раз в полсекунды смотрит, не подошёл ли хозяин.
#[test]
fn an_open_flower_waits_for_its_owner() {
    let mut world = world(Biome::Meadow);
    world.set_tile(at(3, 1).x, at(3, 1).y, Tile::GRASS.0);
    let bud = build(&mut world, Machine::LightBud, at(3, 0), 0);
    if let Work::Bud(bud) = &mut world.buildings[bud].work {
        (bud.grow, bud.bloom) = (1.0, RED);
    }
    let seen = |world: &mut GameWorld, away: i32, seconds: f64| {
        let spot = at(3 + away, 0);
        world.hero.position = center((spot.x, spot.y));
        live(world, seconds);
        world.save().list("machines")[bud].flag("seen", false)
    };
    assert!(!seen(&mut world, LIGHT_BUD_SEEN_CELLS + 1, 0.6), "далеко");
    assert!(
        !seen(&mut world, LIGHT_BUD_SEEN_CELLS, 0.2),
        "ещё не смотрел"
    );
    assert!(seen(&mut world, LIGHT_BUD_SEEN_CELLS, 0.4));
}

fn bloom(world: &GameWorld, bud: usize) -> u8 {
    match &world.buildings[bud].work {
        Work::Bud(Bud { bloom, .. }) => *bloom,
        _ => panic!("это росток"),
    }
}

/// Перед носиком лежит одна вещь каждого вида, следующую раздатчик бросает, когда её заберут.
#[test]
fn a_dispenser_waits_until_the_thing_is_taken() {
    let mut world = world(Biome::Meadow);
    shine(&mut world, at(0, 0), RED);
    let lever = build(&mut world, Machine::Lever, at(1, 0), 0);
    build(&mut world, Machine::Dispenser, at(3, 0), 0);
    let chest = build(&mut world, Machine::Chest, at(3, -1), 0);
    stock(&mut world, chest, &[(Item::APPLE, 5), (Item::CHERRY, 5)]);
    for x in 4..8 {
        world.set_tile(at(x, 2).x, at(x, 2).y, Tile::STONE.0);
    }
    // Вещи падают, только когда рядом живёт герой.
    let wait = |world: &mut GameWorld, seconds: f64| {
        for _ in 0..(seconds / STEP) as usize {
            world.play(Input::default());
        }
    };
    let pulse = |world: &mut GameWorld| {
        for _ in 0..2 {
            world.flip(lever);
            wait(world, 0.5);
        }
    };
    let left = |world: &GameWorld| [Item::APPLE, Item::CHERRY].map(|i| stored(world, chest, i));
    pulse(&mut world);
    assert_eq!(left(&world), [4, 5]);
    pulse(&mut world);
    assert_eq!(left(&world), [4, 4], "яблоко ещё лежит, черёд вишни");
    pulse(&mut world);
    assert_eq!(left(&world), [4, 4], "ждёт, пока заберут");
    let i = world.building_at(at(3, 0)).unwrap();
    let waits = match &world.buildings[i].work {
        Work::Dispenser(dispenser) => dispenser.waits,
        _ => panic!("это раздатчик"),
    };
    assert_eq!(waits, Some(Item::CHERRY), "называет последнюю вещь");
    world.drops.list.clear();
    pulse(&mut world);
    assert_eq!(left(&world), [3, 4]);
}

/// Луч горел, когда мир записали: после загрузки раздатчик не принимает его за вспышку.
#[test]
fn a_lit_dispenser_is_quiet_after_the_save() {
    let mut world = world(Biome::Meadow);
    shine(&mut world, at(0, 0), RED);
    build(&mut world, Machine::Dispenser, at(3, 0), 0);
    let chest = build(&mut world, Machine::Chest, at(3, -1), 0);
    stock(&mut world, chest, &[(Item::APPLE, 5)]);
    live(&mut world, 1.0);
    assert_eq!(stored(&world, chest, Item::APPLE), 4, "вспышка была одна");
    world.drops.list.clear();
    let save = LegacySave { data: world.save() };
    let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
    live(&mut world, 0.5);
    // Клетка вдалеке сменилась, и лучи считаются заново.
    world.set_tile(at(0, 9).x, at(0, 9).y, Tile::STONE.0);
    live(&mut world, 1.0);
    assert_eq!(stored(&world, chest, Item::APPLE), 4);
}

/// Цветок с раздатчика и лепесток из фонарика возвращаются, когда постройку снимают.
#[test]
fn a_dispenser_and_a_lamp_give_their_flowers_back() {
    let mut world = world(Biome::Meadow);
    build(&mut world, Machine::Dispenser, at(0, 0), 0);
    build(&mut world, Machine::FlowerLamp, at(4, 0), 0);
    let reply = press_e(&mut world, at(0, 0), Item::FLOWER, 1);
    assert_eq!(reply, Some(Reply::Tied(true)));
    let i = world.building_at(at(0, 0)).unwrap();
    let flash = match &world.buildings[i].work {
        Work::Dispenser(dispenser) => dispenser.flash,
        _ => panic!("это раздатчик"),
    };
    assert_eq!(flash, 1.0, "вспышка у носика");
    let reply = press_e(&mut world, at(4, 0), petal(RED), 1);
    assert_eq!(reply, Some(Reply::Switched(at(4, 0))));
    let reply = press_e(&mut world, at(4, 0), petal(WHITE), 1);
    assert_eq!(reply, Some(Reply::Switched(at(4, 0))));
    assert_eq!(world.bag.count_of(petal(RED)), 1, "прежний снова в рюкзаке");
    for cell in [at(0, 0), at(4, 0)] {
        let i = world.building_at(cell).unwrap();
        world.pick_up(i).unwrap();
    }
    let fallen: Vec<_> = world
        .drops
        .list
        .iter()
        .map(|drop| drop.stack.item)
        .collect();
    assert_eq!(fallen, [Item::FLOWER, petal(WHITE)]);
}

#[test]
fn a_siren_spends_a_full_charge() {
    let mut world = world(Biome::Meadow);
    shine(&mut world, at(0, 0), GREEN);
    build(&mut world, Machine::Siren, at(3, 0), 0);
    live(&mut world, 10.0);
    let press = |world: &mut GameWorld| press_e(world, at(3, 0), Item::NONE, 0);
    assert_eq!(press(&mut world), Some(Reply::Status(at(3, 0))));
    live(&mut world, 10.1);
    assert_eq!(press(&mut world), Some(Reply::Switched(at(3, 0))));
    assert_eq!(press(&mut world), Some(Reply::Status(at(3, 0))));
}

/// Грядка, пресс и бочка продолжают после загрузки с того же места.
#[test]
fn a_farm_goes_on_after_the_save() {
    let mut world = world(Biome::Meadow);
    shine(&mut world, at(0, 0), WHITE);
    build(&mut world, Machine::SporeBed, at(3, 0), 1);
    build(&mut world, Machine::Press, at(3, 1), 3);
    build(&mut world, Machine::Barrel, at(5, 0), 0);
    live(&mut world, 30.0);
    let save = LegacySave { data: world.save() };
    let mut loaded = GameWorld::open(save, PLAYER).expect("мир открывается");
    let farm = |world: &mut GameWorld| {
        live(world, 20.0);
        let state = |cell| {
            let i = world.building_at(cell).unwrap();
            let building = &world.buildings[i];
            match &building.work {
                Work::SporeBed(bed) => (bed.tray, building.progress),
                Work::Press(press) => (press.panels, building.progress),
                Work::Barrel(barrel) => (0, barrel.water),
                _ => panic!("это хозяйство"),
            }
        };
        [at(3, 0), at(3, 1), at(5, 0)].map(state)
    };
    assert_eq!(farm(&mut world), farm(&mut loaded));
}
