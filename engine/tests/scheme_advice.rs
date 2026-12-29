//! Советы двору в тетради схем (scripts/world/scheme_advice.gd; сценарий tools/scenarios/scheme_advice.gd): что не так
//! во дворе и какая страница поможет, тихие советы и советы под закрытым чертежом, призрак у постройки из совета.
use mur_glitch_core::{
    beams::RED,
    body::center,
    catalog::{balance::PAIL_CAP, Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    scheme::{Draft, PAGES},
    skills::Skills,
    terrain::Biome,
    world::{Advice, Command, GameWorld, Player, Purse, Work},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 24;
const HOME: i32 = 450;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Ровный двор в небе, утро второго дня. Котик стоит левее середины.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.is_idle = true;
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    (world.clock.day, world.clock.time) = (2, 0.3);
    world.hero.teleport(center((HOME - 10, FLOOR - 1)));
    let purse = Purse {
        fish: Some(3),
        ..Purse::default()
    };
    world.take_purse(purse, 7);
    world.step();
    world
}

fn build(world: &mut GameWorld, kind: Machine, right: i32) -> usize {
    world.build(kind, at(right)).expect("место свободно");
    world.building_at(at(right)).unwrap()
}

/// Датчик в этом режиме.
fn sensor(world: &mut GameWorld, right: i32, mode: u8) -> usize {
    let i = build(world, Machine::Sensor, right);
    while world.beams.placed()[i].dir != mode {
        world.turn(i).unwrap();
    }
    i
}

fn titles(world: &GameWorld) -> Vec<&'static str> {
    world.scheme_advice().iter().map(Advice::title).collect()
}

fn page(title: &str) -> usize {
    PAGES.iter().position(|page| page.title == title).unwrap()
}

fn fill(world: &mut GameWorld, pail: usize, fish: i32) {
    let Work::Pail(pail) = &mut world.buildings[pail].work else {
        panic!("копилка")
    };
    pail.fish = fish;
}

#[test]
fn a_quiet_yard_and_the_workshop_get_no_advice() {
    let mut world = yard();
    let pail = build(&mut world, Machine::Pail, 4);
    fill(&mut world, pail, 5);
    assert!(world.scheme_advice().is_empty());
}

#[test]
fn a_full_pail_asks_for_a_sensor_that_tells_it() {
    let mut world = yard();
    let pail = build(&mut world, Machine::Pail, 6);
    fill(&mut world, pail, PAIL_CAP);
    let advice = world.scheme_advice();
    assert_eq!(titles(&world), ["Копилка полна"]);
    assert_eq!(advice[0].why, "Копилка полна: новый улов класть некуда.");
    assert_eq!((advice[0].cell, advice[0].is_loud), (Some(at(6)), true));
    assert_eq!(
        world.advice_of(page("Копилка полна")),
        Some(advice[0].clone())
    );
    // Датчик «ЯЩИК» вплотную — схема уже стоит.
    sensor(&mut world, 7, 3);
    assert!(world.scheme_advice().is_empty());
}

#[test]
fn a_robbed_pail_asks_for_a_lock_and_the_ghost_joins_it() {
    let mut world = yard();
    let near = build(&mut world, Machine::Pail, -2);
    let robbed = build(&mut world, Machine::Pail, 14);
    fill(&mut world, near, 4);
    fill(&mut world, robbed, 6);
    // Ночью тени унесли из дальней копилки две рыбки.
    let mut file = world.save();
    let Some(Variant::Array(machines)) = file.get_mut("machines") else {
        panic!("постройки")
    };
    machines[robbed].set(
        "robbed",
        [2, world.clock.day].into_iter().collect::<Variant>(),
    );
    let mut world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    let advice = world.scheme_advice();
    assert_eq!(titles(&world), ["Копилка под замком"]);
    assert_eq!(
        advice[0].why,
        "Из копилки унесли рыбок: 2. Замок отдаст меньше."
    );
    assert_eq!(advice[0].cell, Some(at(14)));
    // Копилка — постройка, к которой встанет схема: её уже не надо ни делать, ни заказывать.
    let lock = PAGES[page("Копилка под замком")].scheme();
    assert_eq!(world.standing(&advice[0]), Some(Item::FISH_PAIL));
    assert_eq!(world.kit_cost(&lock), 5 + 3 + 4);

    // Призрак встаёт к той копилке, о которой совет, хоть ближняя и рядом.
    world.fulfil(Command::StartGhost(Draft::Page(page("Копилка под замком"))));
    let ghost = world.ghost_of(0).unwrap();
    let pail = ghost
        .cells
        .iter()
        .find(|spot| spot.item == Item::FISH_PAIL)
        .unwrap();
    assert_eq!(pail.cell, at(14));

    // Датчик «ВРАГ» рядом с копилкой — она под присмотром.
    world.fulfil(Command::DropGhost);
    sensor(&mut world, 10, 2);
    assert!(world.scheme_advice().is_empty());
}

#[test]
fn a_burner_shining_by_day_asks_for_an_ember() {
    let mut world = yard();
    let burner = build(&mut world, Machine::Burner, 8);
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("горелка")
    };
    (flame.color, flame.left, flame.enabled) = (RED, 60.0, true);
    let advice = world.scheme_advice();
    assert_eq!(titles(&world), ["Горелка на ночь"]);
    assert_eq!(
        advice[0].why,
        "Горелка жжёт топливо и днём. Луч огонька включит её на ночь."
    );
    let night = PAGES[page("Горелка на ночь")].scheme();
    assert_eq!(world.kit_cost(&night), 5 + 3, "горелка уже стоит");
    // Луч упирается в постройку — он нужен.
    build(&mut world, Machine::Chest, 12);
    assert!(world.scheme_advice().is_empty());
}

#[test]
fn deep_underground_the_miner_is_advised() {
    let mut world = yard();
    let x = HOME - 30;
    let ground = i32::from(world.land.surface[x as usize]);
    world.hero.teleport(center((x, ground + 30)));
    let advice = world.scheme_advice();
    assert_eq!(titles(&world), ["Заводной шахтёр"]);
    assert_eq!(
        advice[0].why,
        "Ты глубоко: тут много руды, и котик накопает её сам."
    );
    assert_eq!(advice[0].cell, None);
    world.hero.teleport(center((x, ground + 10)));
    assert!(world.scheme_advice().is_empty(), "неглубоко");
}

/// Шахтёр считает только тот камень, которого груз ещё ждёт: не на складе, не в рюкзаке и не в своём сундуке
/// (`Voyage.cargo_to_dig`).
#[test]
fn the_miner_counts_only_the_stone_the_cargo_still_lacks() {
    let mut world = yard();
    build(&mut world, Machine::Storage, -36);
    world.count_cargo();
    let mut lines = world.voyage.cargo.iter();
    let line = lines.find(|line| line.item == Item::STONE);
    let need = line.expect("груз ждёт камня").need;
    let x = HOME - 30;
    let ground = i32::from(world.land.surface[x as usize]);
    world.hero.teleport(center((x, ground + 30)));
    let why = |world: &GameWorld| world.scheme_advice()[0].why.clone();
    let lacks = |stone: u32| format!("На груз не хватает камня: {stone}. Котик накопает его сам.");
    assert_eq!(why(&world), lacks(need));

    // Двенадцать камней уже в рюкзаке: копать на столько меньше.
    let left = world.bag.add(&world.catalog, Stack::new(Item::STONE, 12));
    assert!(left.is_empty());
    assert_eq!(why(&world), lacks(need - 12));

    // Остальное лежит в своём сундуке. Копать для груза нечего, а руда глубоко всё равно есть.
    let chest = build(&mut world, Machine::Chest, 30);
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::STONE, need - 12);
    assert_eq!(
        why(&world),
        "Ты глубоко: тут много руды, и котик накопает её сам."
    );
}

#[test]
fn the_night_shift_waits_for_its_blueprints_and_stays_quiet() {
    let mut world = yard();
    let bench = build(&mut world, Machine::Bench, 2);
    let (place, words) = world.hire(center((at(2).x, at(2).y)));
    assert_eq!(place, Some(bench), "{words}");
    assert!(
        world.scheme_advice().is_empty(),
        "без чертежей накопителя схему рано советовать"
    );
    for item in [Item::COLLECTOR, Item::ACCUMULATOR] {
        world.team.blueprints.insert(item);
    }
    let advice = world.scheme_advice();
    assert_eq!(titles(&world), ["Ночная смена"]);
    assert_eq!((advice[0].cell, advice[0].is_loud), (Some(at(2)), false));
}

#[test]
fn the_book_shows_three_at_most() {
    let mut world = yard();
    let pail = build(&mut world, Machine::Pail, 6);
    fill(&mut world, pail, PAIL_CAP);
    let burner = build(&mut world, Machine::Burner, -20);
    if let Work::Burner(flame) = &mut world.buildings[burner].work {
        (flame.color, flame.left, flame.enabled) = (RED, 60.0, true);
    }
    while world.beams.placed()[burner].dir != 2 {
        world.turn(burner).unwrap();
    }
    let x = HOME + 30;
    let ground = i32::from(world.land.surface[x as usize]);
    world.hero.teleport(center((x, ground + 30)));
    let bench = build(&mut world, Machine::Bench, 2);
    world.hero.teleport(center((at(2).x, at(2).y)));
    assert_eq!(world.hire(center((at(2).x, at(2).y))).0, Some(bench));
    for item in [Item::COLLECTOR, Item::ACCUMULATOR] {
        world.team.blueprints.insert(item);
    }
    world.hero.teleport(center((x, ground + 30)));
    assert_eq!(
        titles(&world),
        ["Копилка полна", "Горелка на ночь", "Заводной шахтёр"]
    );
}
