//! Доска хозяйства глазами игрока. Полная сверка с Godot — examples/verify_farm_board.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Board, Deal, Mark, Row, Tone},
        FarmEvent, GameWorld, Input, Player, Purse, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Двор, на котором ничего нет. Утро второго дня.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = center((HOME, FLOOR - 1)).offset(0., -3.);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.take_purse(Purse::default(), 7);
    world.step();
    world
}

fn build(world: &mut GameWorld, kind: Machine, right: i32) -> usize {
    world.build(kind, at(right)).expect("место свободно");
    world.building_at(at(right)).unwrap()
}

fn bank(world: &mut GameWorld, right: i32, fish: i32) -> usize {
    let i = build(world, Machine::Pail, right);
    let Work::Pail(pail) = &mut world.buildings[i].work else {
        panic!("это копилка")
    };
    pail.fish = fish;
    i
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        world.play(Input::default());
    }
}

/// Строки раздела.
fn rows<'a>(board: &'a Board, title: &str) -> &'a [Row] {
    let section = board.sections.iter().find(|section| section.title == title);
    section.map_or(&[], |section| &section.rows)
}

fn calls(board: &Board) -> Vec<String> {
    let call = |row: &Row| format!("{}: {}", row.name, row.text);
    board.calls().map(call).collect()
}

/// Пока нет ни одной постройки, доска рассказывает, с чего начать.
#[test]
fn an_empty_board_tells_how_to_start() {
    let mut world = yard();
    let board = world.farm_board();
    assert!(board.is_empty && board.summary[0].1.starts_with("Хозяйства пока нет."));
    assert_eq!(rows(&board, "РАБОТНИКИ").len(), 1);
    assert_eq!(board.calls().count(), 0);

    build(&mut world, Machine::Basket, 6);
    let board = world.farm_board();
    let basket = &rows(&board, "РАБОТНИКИ")[0];
    let words = "ждёт котика-ниндзя; а пока — поставь сундук рядом";
    assert_eq!(
        (basket.name.as_str(), basket.text.as_str()),
        ("Корзина", words)
    );
    assert_eq!(basket.mark, Mark::Waits, "без работника ничего не стоит");
}

/// Где затор, доска говорит сама: чего не хватает, в какой стороне и сколько до него шагов.
#[test]
fn the_board_calls_the_cat_where_work_stands() {
    let mut world = yard();
    build(&mut world, Machine::Cart, -9);
    let (place, words) = world.hire(world.hero.position);
    let cart = place.expect(&words);
    live(&mut world, 1.5);
    let board = world.farm_board();
    let name = world.workplace(cart).unwrap().worker.unwrap().nick();
    let lacks = format!("{name} · тележка: ждёт: нет сундука за спиной");
    let pails = "Копилки нет: работникам нечем платить: поставь копилку и положи рыбки".into();
    assert_eq!(calls(&board), [lacks, pails]);
    let row = board.calls().next().unwrap();
    assert_eq!(world.call_way(row).as_deref(), Some("← 9 шагов"));
    assert_eq!(row.title(), name);
    let summary = |tone| {
        let lines = board.summary.iter().filter(move |line| line.0 == tone);
        lines.map(|line| line.1.as_str()).collect::<Vec<_>>()
    };
    let asks = summary(Tone::Asks);
    assert_eq!((asks[0], asks.len()), ("Нужна твоя лапа: 2", 3));
    assert_eq!(summary(Tone::Plain), ["Сегодня: рыбок не пришло"]);

    // Копилка есть, но пуста: зов тот же, пока в неё не положат рыбок.
    let pail = bank(&mut world, -8, 0);
    let key = world.farm_board().calls().last().unwrap().call_key();
    assert_eq!(key, "92,13|Копилка|мало рыбок");
    let Work::Pail(money) = &mut world.buildings[pail].work else {
        panic!("это копилка")
    };
    money.fish = 6;
    let board = world.farm_board();
    let pail = &rows(&board, "КОПИЛКИ")[0];
    assert_eq!(
        (pail.text.as_str(), pail.count.as_str()),
        ("6 рыбок, на 6 смен", "6 из 30")
    );
}

/// Рыбки сверх зарплаты учат работника, а потом устраивают праздник: над местами взлетают ракеты.
#[test]
fn spare_fish_buy_a_lesson_and_a_feast() {
    let mut world = yard();
    build(&mut world, Machine::Basket, 3);
    let (place, _) = world.hire(world.hero.position);
    let basket = place.unwrap();
    let pail = bank(&mut world, 5, 8);
    let deal = |world: &GameWorld| {
        let board = world.farm_board();
        let row = rows(&board, "РАБОТНИКИ").iter().last().cloned().unwrap();
        (row.name, row.deal)
    };
    let worker = world.workplace(basket).unwrap().worker.unwrap();
    assert_eq!(
        deal(&world),
        (format!("Учёба: {} → ★", worker.nick()), None)
    );

    let put = |world: &mut GameWorld, fish| {
        let Work::Pail(pail) = &mut world.buildings[pail].work else {
            panic!("это копилка")
        };
        pail.fish = fish;
    };
    put(&mut world, 30);
    let lesson = Deal::Lesson {
        name: worker.name,
        stars: 1,
    };
    let (title, offer) = deal(&world);
    assert_eq!(
        (title, offer),
        (format!("Научить: {} → ★", worker.nick()), Some(lesson))
    );
    let words = world.make_deal(lesson).unwrap().unwrap();
    assert_eq!(
        words,
        format!("{} выучился ★: ходка быстрее на 15 %.", worker.nick())
    );
    assert_eq!(world.pail(pail).unwrap().fish, 30 - 8);
    assert_eq!(
        world.make_deal(lesson),
        None,
        "второй такой же тап ничего не купит"
    );

    let (title, offer) = deal(&world);
    assert_eq!(
        (title.as_str(), offer),
        ("Устроить праздник двора", Some(Deal::Feast))
    );
    let words = world.make_deal(Deal::Feast).unwrap().unwrap();
    assert!(words.ends_with("Праздников уже: 1."), "{words}");
    let mut rockets = 0;
    for _ in 0..240 {
        world.play(Input::default());
        let fired = |event: &&FarmEvent| matches!(event, FarmEvent::Firework { .. });
        rockets += world.events.iter().filter(fired).count();
    }
    assert_eq!(rockets, 5);
    assert!(world.make_deal(Deal::Feast).unwrap().is_err(), "раз в день");
    let (title, offer) = deal(&world);
    assert_eq!((title.as_str(), offer), ("Праздник двора", None));
}

/// Склад складывает все сундуки, а заказ говорит, на чём встал.
#[test]
fn the_board_counts_stores_and_orders() {
    let mut world = yard();
    for (right, count) in [(2, 7), (4, 12)] {
        let chest = build(&mut world, Machine::Chest, right);
        let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
        slots[0] = Stack::new(Item::COAL, count);
    }
    let boxed = build(&mut world, Machine::OrderBox, 6);
    world.bag.seen.insert(Item::COAL);
    world.choose_order(boxed, 0, Item::COAL);
    let board = world.farm_board();
    let coal = &rows(&board, "СКЛАД")[0];
    assert_eq!(
        (coal.count.as_str(), coal.text.as_str()),
        ("19", "в 2 сундуках")
    );
    assert_eq!(coal.cell, Some(at(4)), "дорога ведёт туда, где его больше");
    let order = &rows(&board, "ЗАКАЗЫ")[0];
    let words = "не хватает 10 — ящику нужен работник";
    assert_eq!(
        (order.count.as_str(), order.text.as_str()),
        ("0 из 10", words)
    );
}
