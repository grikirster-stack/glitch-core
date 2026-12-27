//! Мир без игрока глазами игрока: закрыл игру, вернулся — деревья подросли, котики поработали, цветок
//! раскрылся, а время стоит, где стояло. Число в число отдых сверяет examples/verify_away.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{save, Bud, Building, GameWorld, Homecoming, Input, Player, Work, GROWN, STEP},
    worldgen::{Cell, PlantKind},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 40;
const HOME: i32 = 100;
/// Смена и самый долгий отдых, секунд.
const SHIFT: f64 = 240.0;
const LONGEST: f64 = 12.0 * SHIFT;

/// Ровный двор вдали от лагеря, на траве.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::GRASS.0);
        for y in FLOOR + 1..FLOOR + 5 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    // Диких растений во дворе нет: корзина трясла бы и их.
    for plant in &mut world.plants {
        plant.alive &= (plant.ground.x - HOME).abs() > 60;
    }
    (world.clock.day, world.clock.time, world.clock.seconds) = (3, 0.3, 300.0);
    world.hero.position = center((HOME - 30, FLOOR - 1));
    world
}

/// Построить на полу двора. Возвращает номер постройки.
fn build(world: &mut GameWorld, kind: Machine, x: i32) -> usize {
    let cell = Cell { x, y: FLOOR - 1 };
    world.build(kind, cell).unwrap();
    world.building_at(cell).unwrap()
}

fn sow(world: &mut GameWorld, item: Item, x: i32) -> usize {
    world.bag.slots[world.bag.selected] = Stack::new(item, 1);
    world.sow_held(Cell { x, y: FLOOR - 1 }).unwrap();
    world.plants.len() - 1
}

fn put(world: &mut GameWorld, chest: usize, item: Item, count: u32) {
    let chest = world.buildings[chest].chest.as_mut().unwrap();
    let free = chest.slots.iter_mut().find(|slot| slot.is_empty());
    *free.unwrap() = Stack::new(item, count);
}

fn fill(world: &mut GameWorld, pail: usize, fish: i32) {
    let Work::Pail(pail) = &mut world.buildings[pail].work else {
        panic!("это копилка")
    };
    pail.fish = fish;
}

fn count(building: &Building, item: Item) -> u32 {
    building.count_of(item)
}

/// Что сказано, по строке.
fn words(home: &Homecoming) -> Vec<&str> {
    let lines = home.news.iter();
    lines.map(|line| line.words.as_str()).collect()
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
    }
}

#[test]
fn a_short_walk_changes_nothing() {
    let mut world = yard();
    let file = world.save();
    assert_eq!(world.come_back(599.0, false), None);
    assert_eq!(
        world.come_back(SHIFT - 1.0, true),
        None,
        "рейс короче смены"
    );
    assert!(world.save() == file);
    assert_eq!(world.come_back(600.0, false).unwrap().dawns, 2);
    assert_eq!(world.come_back(SHIFT, true).unwrap().dawns, 1);

    // Год или час — всё равно: дольше двенадцати смен ждать нечего.
    let year = world.come_back(3.0e7, false).unwrap();
    assert_eq!((year.seconds, year.dawns), (LONGEST, 12));

    let mut workshop = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 1);
    assert_eq!(workshop.come_back(LONGEST, false), None);
}

#[test]
fn the_land_grows_and_the_clock_stands() {
    let mut world = yard();
    world.explored.fill(1);
    let young = sow(&mut world, Item::SEED_APPLE, HOME);
    let old = sow(&mut world, Item::SEED_SAKURA, HOME + 10);
    world.plants[old].born = GROWN;
    build(&mut world, Machine::Barrel, HOME + 20);
    let clock = world.clock;

    let home = world.come_back(660.0, false).unwrap();
    assert_eq!(world.clock, clock, "время суток и счёт смен прежние");
    assert_eq!(home.grown, 1);
    assert!(world.plants[young].is_grown(clock.seconds));
    // Саженец рос двести секунд, а остальное время на нём зрели яблоки: по одному в минуту.
    assert_eq!(world.plants[young].fruit, 4);
    assert_eq!(world.plants[old].fruit, 5, "вишен больше и не поместится");
    let Work::Barrel(barrel) = &world.buildings.last().unwrap().work else {
        panic!("это бочка")
    };
    assert!(
        (barrel.water - 660.0 / SHIFT).abs() < 1e-9,
        "ведро за смену"
    );
    assert_eq!(home.water, 2);
    let words = words(&home);
    assert_eq!(
        words[0],
        "С возвращением! Пока тебя не было, мир отдохнул. Дней прошло: 3."
    );
    assert_eq!(words[1], "Выросло растений: 1.");
    assert!(words[2].starts_with("Созрело: "), "{words:?}");
    assert!(words.contains(&"Дождь налил в бочки вёдер: 2."));

    // Дерево посадили в первые минуты игры, и время посадки уходит за её начало. Такое дерево — взрослое, а
    // не дикое: из файла оно вернётся.
    assert_eq!(world.plants[young].born, GROWN);
    let file = save::encode(&world.save());
    let world = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    assert!(world.plants[young].alive);
    assert_eq!(world.plants[young].kind, PlantKind::Apple);
}

#[test]
fn cats_work_while_there_is_fish_to_pay_them() {
    let mut world = yard();
    for x in [HOME, HOME + 4] {
        let tree = sow(&mut world, Item::SEED_APPLE, x);
        (world.plants[tree].born, world.plants[tree].fruit) = (GROWN, 4);
    }
    build(&mut world, Machine::Basket, HOME + 2);
    let chest = build(&mut world, Machine::Chest, HOME + 1);
    let pail = build(&mut world, Machine::Pail, HOME + 6);
    world.hire(center((HOME + 2, FLOOR - 1))).0.unwrap();
    let ask = "Копилка пуста: положи рыбок — и котики будут работать без тебя.";
    assert!(world.away_promise().ends_with(ask));

    fill(&mut world, pail, 5);
    let promise = world.away_promise();
    let works = "Пока тебя нет, мир не замрёт: котики поработают (рыбок хватит на 5 из 12 смен)";
    assert!(promise.starts_with(works), "{promise}");
    let before = world.workplace(
        world
            .building_at(Cell {
                x: HOME + 2,
                y: FLOOR - 1,
            })
            .unwrap(),
    );
    let moved = before.unwrap().moved;
    world.ear.cues.clear();
    world.said.clear();

    let home = world.come_back(LONGEST, false).unwrap();
    let farm = home.farm.as_ref().unwrap();
    assert_eq!((farm.crew, farm.shifts, farm.idle, farm.pay), (1, 5, 7, 5));
    // Два дерева дают плод в минуту каждое, и пять смен корзина собирала всё.
    let apples = count(&world.buildings[chest], Item::APPLE);
    assert!((40..=50).contains(&apples), "{apples}");
    assert_eq!(farm.goods, [(Item::APPLE, apples.into())]);
    assert_eq!(world.pail(pail).unwrap().fish, 0);
    let words = words(&home);
    assert_eq!(
        words[1],
        format!("В сундуках прибавилось: яблоко × {apples}.")
    );
    assert_eq!(words[2], "Котики (1) отработали смен: 5 из 12.");
    assert_eq!(words[3], "На зарплату из копилки ушло рыбок: 5.");
    assert_eq!(
        words[4],
        "В копилке кончились рыбки — положи ещё, и котики продолжат."
    );
    assert!(home.card().len() <= 8);

    // Смены на бумаге — не смены игры: ни звука, ни счёта у корзины, ни записи в книге.
    let basket = world
        .building_at(Cell {
            x: HOME + 2,
            y: FLOOR - 1,
        })
        .unwrap();
    assert_eq!(world.workplace(basket).unwrap().moved, moved);
    assert!(world.ear.cues.is_empty() && world.said.is_empty());
}

#[test]
fn a_full_chest_and_a_missing_part_call_the_owner() {
    let mut world = yard();
    let tree = sow(&mut world, Item::SEED_APPLE, HOME);
    world.plants[tree].born = GROWN;
    build(&mut world, Machine::Lumber, HOME + 2);
    let chest = build(&mut world, Machine::Chest, HOME + 1);
    let pail = build(&mut world, Machine::Pail, HOME + 6);
    fill(&mut world, pail, 40);
    world.buildings[chest]
        .chest
        .as_mut()
        .unwrap()
        .slots
        .fill(Stack::new(Item::STONE, 99));
    let bench = build(&mut world, Machine::Bench, HOME + 20);
    let parts = build(&mut world, Machine::Chest, HOME + 21);
    put(&mut world, parts, Item::SAND, 7);
    let second = build(&mut world, Machine::Pail, HOME + 24);
    fill(&mut world, second, 9);
    // Кто держал в лапах песок, тот умеет делать стекло.
    let sand = Stack::new(Item::SAND, 1);
    world.bag.add(&world.catalog, sand);
    world.choose_sample(bench, Item::GLASS);
    for x in [HOME + 2, HOME + 20] {
        world.hire(center((x, FLOOR - 1))).0.unwrap();
    }

    let home = world.come_back(LONGEST, false).unwrap();
    let farm = home.farm.as_ref().unwrap();
    assert!(
        farm.is_full && !farm.is_pail_full && !farm.is_done,
        "{farm:?}"
    );
    assert_eq!(world.bench(bench).unwrap().queue, [Item::GLASS]);
    assert_ne!(farm.short, Item::NONE);
    assert!(count(&world.buildings[parts], Item::GLASS) > 0);
    let words = words(&home);
    assert!(words.contains(&"Сундуки полны — поставь ещё сундук."));
    assert!(words
        .iter()
        .any(|line| line.starts_with("Мастеру не хватило: ")));
    // За смену, которую он простоял, лесорубу не платят.
    let fish = [pail, second].map(|i| world.pail(i).unwrap().fish);
    assert_eq!(fish.iter().sum::<i32>(), 49 - farm.pay);
    assert!(farm.shifts <= 12, "{farm:?}");
}

/// Росток света, а напротив горелка, которая на него светит.
fn greenhouse(world: &mut GameWorld, coal: u32) -> (usize, usize) {
    let bud = build(world, Machine::LightBud, HOME);
    let lamp = build(world, Machine::Burner, HOME + 4);
    while world.beams.placed()[lamp].dir != 2 {
        world.turn(lamp).unwrap(); // Луч пойдёт влево.
    }
    assert_eq!(world.feed(lamp, Stack::new(Item::COAL, coal)), coal);
    live(world, 0.1);
    (bud, lamp)
}

fn bud(world: &GameWorld, i: usize) -> &Bud {
    match &world.buildings[i].work {
        Work::Bud(bud) => bud,
        other => panic!("не росток: {other:?}"),
    }
}

#[test]
fn a_light_bud_grows_while_the_burner_burns() {
    let mut world = yard();
    let (sprout, lamp) = greenhouse(&mut world, 4);
    assert!(world.away_promise().contains("подрастут ростки света"));
    // Уголь горит двадцать две секунды, а первый цветок мира растёт вдвое быстрее: за восемьдесят восемь
    // секунд набежит меньше половины.
    let home = world.come_back(LONGEST, false).unwrap();
    let blooms = home.light.unwrap();
    assert_eq!((blooms.opened, blooms.starved, blooms.growing), (0, 1, 0));
    let grown = bud(&world, sprout).grow;
    assert!((grown - 2.0 * 4.0 * 22.0 / 480.0).abs() < 1e-3, "{grown}");
    assert!(words(&home).contains(&"Росток света ждёт луч: в горелке кончилось топливо."));
    live(&mut world, 0.1);
    assert_eq!(bud(&world, sprout).lit, 0, "луч погас вместе с горелкой");
    let dark = "Росток света в темноте: посвети на него горелкой — и он будет расти без тебя.";
    assert!(world.away_promise().ends_with(dark));

    // Топлива вдоволь — цветок раскроется, а остальное горелка сбережёт.
    assert_eq!(world.feed(lamp, Stack::new(Item::COAL, 12)), 12);
    live(&mut world, 0.1);
    let home = world.come_back(LONGEST, false).unwrap();
    assert_eq!(home.light.unwrap().opened, 1);
    assert_eq!(bud(&world, sprout).bloom, 1, "цветок красный, как луч");
    let Work::Burner(burner) = &world.buildings[lamp].work else {
        panic!("это горелка")
    };
    let left: u32 = burner.fuel.iter().map(|stack| stack.count).sum();
    assert!((3..=6).contains(&left), "осталось {left}");
}

#[test]
fn ore_comes_back_after_the_cat() {
    let mut world = yard();
    let ores = [Tile::COAL_ORE, Tile::COPPER_ORE];
    let count = |world: &GameWorld| {
        let tiles = world.cells.tiles().iter();
        tiles.filter(|&&tile| ores.contains(&Tile(tile))).count()
    };
    let before = count(&world);
    for i in 0..world.cells.tiles().len() {
        if ores.contains(&Tile(world.cells.tiles()[i])) {
            let (x, y) = (i % WIDTH, i / WIDTH);
            world.set_tile(x as i32, y as i32, Tile::STONE.0);
        }
    }
    let bare = count(&world);
    assert!(before > 300 && bare == 0);
    assert!(world.away_promise().contains("вернётся руда в шахтах"));
    let home = world.come_back(LONGEST, false).unwrap();
    assert!(home.ore);
    assert_eq!(count(&world), 0, "руда растёт уже в игре, ряд за рядом");
    let mut told = Vec::new();
    for _ in 0..180 {
        world.play(Input::default());
        told.append(&mut world.said);
    }
    let grown = count(&world);
    assert!(grown > 0);
    let start = "Пока тебя не было, в шахтах подросло: уголь + ";
    assert_eq!(
        told.iter().filter(|line| line.starts_with(start)).count(),
        1,
        "{told:?}"
    );
}

#[test]
fn a_game_file_is_only_as_old_as_it_is() {
    // Файл мира часов не хранит: сколько он пролежал, говорит тот, кто его открыл.
    let world = yard();
    let file = save::encode(&world.save());
    let open = || {
        let save: LegacySave = save::decode(&file).unwrap();
        GameWorld::open(save, PLAYER).unwrap()
    };
    let (mut first, mut second) = (open(), open());
    let [one, two] = [&mut first, &mut second].map(|world| world.come_back(1000.0, false));
    assert_eq!(one, two);
    assert!(first.save() == second.save(), "случай у отдыха один");
}
