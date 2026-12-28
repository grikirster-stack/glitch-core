//! Рыбалка глазами игрока: удочка, свой пруд, рыбак и живность озёр. Полная сверка с Godot —
//! examples/verify_fish.rs и verify_work.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::ROD_BITE_WINDOW, Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Cast, Duty, Why},
        GameWorld, Input, Player, Purse, Reply, Water, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол двора в небе, столбец, где стоит удочка, и край пруда справа от неё.
const FLOOR: i32 = 14;
const HOME: i32 = 100;
const SHORE: i32 = HOME + 1;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Утро в мире, который ещё не начали: в кошельке три рыбки.
fn morning() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.2);
    let purse = Purse {
        fish: Some(3),
        ..Purse::default()
    };
    world.take_purse(purse, 7);
    world
}

/// Двор с прудом такой ширины и глубины. Над прудом удочка, и он у неё уже на примете.
fn shore(wide: i32, deep: i32) -> (GameWorld, usize) {
    let mut world = morning();
    for x in HOME - 30..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..=FLOOR + deep {
            let is_wet = (SHORE..SHORE + wide).contains(&x) && y < FLOOR + deep;
            let tile = if is_wet { Tile::WATER } else { Tile::STEEL };
            world.set_tile(x, y, tile.0);
        }
    }
    let rod = build(&mut world, Machine::Rod, 0);
    world.hero.position = center((HOME - 1, FLOOR - 1)).offset(0., -3.);
    live(&mut world, STEP * 1.5);
    (world, rod)
}

fn build(world: &mut GameWorld, kind: Machine, right: i32) -> usize {
    world.build(kind, at(right)).expect("место свободно");
    world.building_at(at(right)).unwrap()
}

/// Прожить столько секунд. Ответ — всё, что за это время сказал мир.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP) as usize {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    said
}

/// Рыба в своём пруду.
fn pond(world: &mut GameWorld) -> &mut Water {
    let mut waters = world.waters.list.iter_mut();
    waters.find(|water| water.lake.is_none()).expect("пруд")
}

/// Нажать E, показывая на эту клетку. Ответ — что сказал мир.
fn press_e(world: &mut GameWorld, cell: Cell) -> Vec<String> {
    let hands = Hands {
        at: center((cell.x, cell.y)),
        ..Hands::default()
    };
    let input = Input {
        hands,
        ..Input::default()
    };
    world.play(input);
    world.play(Input {
        touch: true,
        ..input
    });
    std::mem::take(&mut world.said)
}

fn hold(world: &mut GameWorld, item: Item, count: u32) {
    world.bag.slots[world.bag.selected] = Stack::new(item, count);
}

fn cast(world: &GameWorld, rod: usize) -> Cast {
    world.rod(rod).unwrap().cast
}

/// Забросить и дождаться поклёвки.
fn hook(world: &mut GameWorld, rod: usize) {
    press_e(world, at(0));
    let mut waited = 0.;
    while !matches!(cast(world, rod), Cast::Bites(_)) {
        assert!(cast(world, rod) != Cast::Idle && waited < 60., "не клюёт");
        live(world, 0.05);
        waited += 0.05;
    }
}

/// Рано — леска смотана, поздно — сорвалась, вовремя — рыбка в кошельке.
#[test]
fn a_hero_casts_waits_and_pulls() {
    let (mut world, rod) = shore(6, 3);
    assert_eq!(world.place_hint(rod).as_deref(), Some("Рыбы нет"));
    pond(&mut world).fish = 8.5;
    live(&mut world, 2.1);
    assert_eq!(world.place_hint(rod).as_deref(), Some("Рыбы 8 из 9"));
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Удочка заброшена! Жди"), "{said:?}");
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Рано! Леска смотана"), "{said:?}");
    assert_eq!(cast(&world, rod), Cast::Idle);

    hook(&mut world, rod);
    let hint = world.place_hint(rod);
    assert_eq!(hint.as_deref(), Some("Клюёт!"), "учат только раз");
    let said = press_e(&mut world, at(0));
    assert_eq!(said, ["Рыбка поймана! В воде осталось: рыбы 7 из 9."]);
    assert_eq!(world.purse.fish, Some(4));

    hook(&mut world, rod);
    let said = live(&mut world, ROD_BITE_WINDOW + 0.1);
    assert!(said[0].starts_with("Сорвалась!"), "{said:?}");

    press_e(&mut world, at(0));
    world.hero.position.x -= 16. * 20.;
    live(&mut world, 0.1);
    assert_eq!(cast(&world, rod), Cast::Idle, "ушёл — леска смотана");
}

/// В обзоре удочкой пользуются пустой лапой, даже когда в поясе выбрано ведро.
#[test]
fn the_workshop_hand_lands_a_fish_without_touching_the_selected_bucket() {
    let (mut world, rod) = shore(6, 3);
    assert!(!world.editor_visit_place(rod));
    world.clock.pace = mur_glitch_core::world::Pace::Workshop;
    world.take_purse(Purse::default(), 7);
    pond(&mut world).fish = 4.;
    live(&mut world, 2.1);
    hold(&mut world, Item::BUCKET_WATER, 1);
    assert!(world.editor_visit_place(rod));
    for _ in 0..1200 {
        if matches!(cast(&world, rod), Cast::Bites(_)) {
            break;
        }
        live(&mut world, 0.05);
    }
    assert!(matches!(cast(&world, rod), Cast::Bites(_)));
    world.begin_editing();
    assert!(world.editor_visit_place(rod));
    assert_eq!(cast(&world, rod), Cast::Idle);
    assert_eq!(world.rod(rod).unwrap().fish, 3);
    assert_eq!(
        world.bag.selected_stack(),
        Stack::new(Item::BUCKET_WATER, 1)
    );
    assert_eq!(world.bag.count_of(Item::BUCKET_FISH), 0);
    assert_eq!(world.purse.fish, None);
}

/// Рыбку вытащили в ведро с водой и выпустили в свой пруд. Последнюю не поймать, а пустой пруд
/// заводят рыбками из кошелька.
#[test]
fn a_pond_comes_to_life_with_two_fish() {
    let (mut world, rod) = shore(6, 3);
    pond(&mut world).fish = 4.;
    live(&mut world, 2.1);
    hook(&mut world, rod);
    hold(&mut world, Item::BUCKET_WATER, 1);
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Рыбка — в ведре с водой!"), "{said:?}");
    let pail = world.bag.selected_stack();
    assert_eq!((pail.item, world.purse.fish), (Item::BUCKET_FISH, Some(3)));

    pond(&mut world).fish = 0.;
    live(&mut world, 2.1);
    let hands = Hands {
        at: center((SHORE + 1, FLOOR)),
        place: true,
        dig: false,
    };
    world.play(Input {
        hands,
        ..Input::default()
    });
    let said = &world.said;
    assert!(
        said[0].starts_with("Рыбка выпущена: рыбы 1 из 9."),
        "{said:?}"
    );
    assert_eq!(world.bag.selected_stack().item, Item::BUCKET);
    hold(&mut world, Item::NONE, 0);
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Не клюёт: рыбы 1 из 9."), "{said:?}");

    pond(&mut world).fish = 0.;
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Две твои рыбки — в воде!"), "{said:?}");
    assert_eq!(world.purse.fish, Some(1));
    pond(&mut world).fish = 0.;
    let said = press_e(&mut world, at(0));
    assert!(said[0].starts_with("Рыбы в воде нет."), "{said:?}");
}

/// Рыбак носит улов в копилку и кормит рыбу плодами из сундука, а последний плод не трогает.
#[test]
fn a_fisher_fills_the_pail_and_feeds_the_fish() {
    let (mut world, rod) = shore(12, 4);
    pond(&mut world).fish = 20.;
    let chest = build(&mut world, Machine::Chest, -1);
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::CHERRY, 2);
    let (place, words) = world.hire(world.hero.position);
    assert_eq!(place, Some(rod), "{words}");
    live(&mut world, 1.5);
    let place = world.workplace(rod).unwrap();
    assert_eq!((place.duty, place.why), (Duty::Idle, Some(Why::NoChest)));
    assert_eq!(world.note_over(rod), Some("нет копилки"));

    let pail = build(&mut world, Machine::Pail, -2);
    let said = live(&mut world, 60.);
    let fed = said
        .iter()
        .any(|words| words.starts_with("Рыбак кормит рыбу"));
    assert!(fed && world.rod(rod).unwrap().is_fed, "{said:?}");
    assert_eq!(world.buildings[chest].count_of(Item::CHERRY), 1);
    let Work::Pail(bank) = &world.buildings[pail].work else {
        panic!("это копилка")
    };
    let moved = world.workplace(rod).unwrap().moved;
    assert!(bank.fish > 0 && i64::from(bank.fish) == moved);

    // Рыбка в лапках не пропадёт и в файле.
    while !world.rod(rod).unwrap().carries {
        live(&mut world, STEP * 1.5);
    }
    let file = LegacySave { data: world.save() };
    let again = GameWorld::open(file, PLAYER).unwrap();
    assert!(again.rod(rod).unwrap().carries);
    assert_eq!(again.waters.list, world.waters.list);
}

/// У озера E сначала ловит рыбку, а сундук откроет потом. Копилка под курсором важнее рыбки.
#[test]
fn paws_catch_a_fish_before_the_chest_opens() {
    let mut world = morning();
    let lake = &world.land.lakes[0];
    let (left, level) = (lake.x, lake.y);
    for x in left - 6..left {
        for y in level - 4..level {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, level, Tile::STONE.0);
    }
    let on_shore = |away: i32| Cell {
        x: left - away,
        y: level - 1,
    };
    world.build(Machine::Chest, on_shore(1)).unwrap();
    world.build(Machine::Pail, on_shore(3)).unwrap();
    world.hero.position = center((left - 2, level - 1)).offset(0., -3.);
    live(&mut world, 0.1);
    let has_fish = |world: &GameWorld| {
        let list = &world.critters.list;
        list.iter().position(|critter| critter.lake == Some(0))
    };
    let fish = has_fish(&world).unwrap();
    world.critters.list[fish].at = world.hero.position;
    assert_eq!(world.prey(on_shore(3)), None);
    assert_eq!(world.prey(on_shore(1)), Some(fish));
    let said = press_e(&mut world, on_shore(1));
    assert_eq!(said, ["Рыбка поймана! В озере осталось: рыбы 7 из 12."]);
    assert_eq!((world.purse.fish, world.reply), (Some(4), None));
    assert!(world.critters.list[fish].gone > 80., "вернётся не скоро");

    assert_eq!(world.prey(on_shore(1)), None);
    press_e(&mut world, on_shore(1));
    assert_eq!(world.reply, Some(Reply::Foreign(on_shore(1))));
}
