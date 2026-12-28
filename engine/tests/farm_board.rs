//! Доска хозяйства глазами игрока. Полная сверка с Godot — examples/verify_farm_board.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Board, Deal, Mark, Row, Tone},
        GameWorld, Input, Player, Purse, Work, STEP,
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

/// Помятое тенями стоит на доске первым и зовёт, пока его не починят, даже если хозяйства ещё нет.
#[test]
fn what_the_shades_broke_comes_first() {
    const RUINS: &str = "ПОСЛЕ НАЛЁТА";
    let mut world = yard();
    let chest = build(&mut world, Machine::Chest, 6);
    assert!(rows(&world.farm_board(), RUINS).is_empty());
    world.halt(chest);
    let board = world.farm_board();
    assert!(board.is_empty && board.sections[0].title == RUINS);
    let words = ["Сундук: помяли тени: почини камнем"];
    assert_eq!(calls(&board), words);
    let row = &rows(&board, RUINS)[0];
    assert_eq!(row.call_key(), "106,13|Сундук|помят");
    assert_eq!(world.call_way(row).as_deref(), Some("→ 6 шагов"));

    // Росток света говорит о себе в своём разделе.
    world.set_tile(HOME + 9, FLOOR, Tile::DIRT.0);
    let bud = build(&mut world, Machine::LightBud, 9);
    build(&mut world, Machine::Basket, -6);
    world.halt(bud);
    let board = world.farm_board();
    assert!(!board.is_empty && board.sections[0].title == RUINS);
    assert_eq!(rows(&board, RUINS).len(), 1);

    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::SCRAP, 1);
    assert!(world.repair_held(chest));
    assert!(rows(&world.farm_board(), RUINS).is_empty());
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
        rockets += world.fireworks.len();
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

// ------------------------------------------------------------------ ЗОВЫ

/// Прошло столько секунд на часах журнала. Сколько раз за них прозвенел колокольчик.
fn listen(world: &mut GameWorld, seconds: f64) -> usize {
    let looks = 0..(seconds / 0.25) as usize;
    looks.filter(|_| world.note_calls(0.25, false)).count()
}

/// Тележка вдали от котика, сундук у неё за спиной и ещё один впереди, набитый камнем: везти некуда.
fn stuck() -> (GameWorld, usize) {
    let mut world = yard();
    bank(&mut world, -16, 20);
    let from = build(&mut world, Machine::Chest, -21);
    build(&mut world, Machine::Cart, -20);
    let to = build(&mut world, Machine::Chest, -18);
    fill(&mut world, from, Stack::new(Item::COAL, 9));
    fill(&mut world, to, Stack::new(Item::STONE, 99));
    let (place, words) = world.hire(world.hero.position);
    place.expect(&words);
    live(&mut world, 1.5);
    (world, to)
}

fn fill(world: &mut GameWorld, chest: usize, stack: Stack) {
    let chest = world.buildings[chest].chest.as_mut().unwrap();
    chest.slots.fill(stack);
}

fn told(world: &mut GameWorld) -> String {
    world.now(false).unwrap().text
}

/// Колокольчик звенит на новый зов издали и двадцать секунд ведёт к нему. С чем мир загрузился, то он
/// только считает, а о зове рядом с котиком молчит.
#[test]
fn the_bell_rings_once_for_a_new_call_out_of_sight() {
    let mut world = yard();
    build(&mut world, Machine::Cart, -20);
    let (place, words) = world.hire(world.hero.position);
    place.expect(&words);
    live(&mut world, 1.5);
    assert_eq!(listen(&mut world, 10.0), 0);
    assert_eq!(world.calls.count(), 2, "нет ни сундука, ни копилки");

    let pail = bank(&mut world, -19, 0);
    assert_eq!(listen(&mut world, 3.0), 1);
    assert_eq!(told(&mut world), "Зовёт: Копилка");
    assert_eq!(listen(&mut world, 60.0), 0, "зов тот же");
    assert!(!told(&mut world).starts_with("Зовёт"), "зов — не задание");

    // Зов, который мигает, — один и тот же, а вернулся через полминуты — уже новый.
    let put = |world: &mut GameWorld, fish| {
        let Work::Pail(pail) = &mut world.buildings[pail].work else {
            panic!("это копилка")
        };
        pail.fish = fish;
    };
    put(&mut world, 9);
    assert_eq!(listen(&mut world, 20.0), 0);
    put(&mut world, 0);
    assert_eq!(listen(&mut world, 10.0), 0);
    put(&mut world, 9);
    assert_eq!(listen(&mut world, 40.0), 0);
    put(&mut world, 0);
    assert_eq!(listen(&mut world, 10.0), 1);

    // Подошёл ближе четырнадцати клеток — всё и так видно.
    put(&mut world, 9);
    listen(&mut world, 40.0);
    put(&mut world, 0);
    world.hero.position = center((HOME - 10, FLOOR - 1)).offset(0., -3.);
    assert_eq!(listen(&mut world, 10.0), 0);
    assert_eq!(world.calls.count(), 2);
}

/// Некуда класть — такой зов мигает с каждым урожаем. Звенит он раз в день.
#[test]
fn a_full_chest_rings_once_a_day() {
    let (mut world, chest) = stuck();
    let words = world.farm_board().calls().next().unwrap().text.clone();
    assert_eq!(words, "ждёт: сундук полон");
    let blink = |world: &mut GameWorld| {
        fill(world, chest, Stack::EMPTY);
        live(world, 1.5);
        let before = listen(world, 40.0);
        fill(world, chest, Stack::new(Item::STONE, 99));
        live(world, 12.0);
        before + listen(world, 10.0)
    };
    assert_eq!(listen(&mut world, 10.0), 0);
    assert_eq!(blink(&mut world), 1);
    assert_eq!(blink(&mut world), 0);
    world.clock.day += 1;
    assert_eq!(blink(&mut world), 1);
}

/// Прилавка во дворе нет: доска говорит, откуда он берётся и куда его ставят. Лежит в рюкзаке, пока копится
/// урожай, — зовёт к ящику.
#[test]
fn a_carried_stall_is_called_to_the_crops() {
    const STALL: &str = "ПРИЛАВОК";
    let mut world = yard();
    let tip = |world: &GameWorld| rows(&world.farm_board(), STALL)[0].text.clone();
    assert!(tip(&world).starts_with("Выполни задание жителя Мурграда"));
    world.team.helped_village = true;
    let near = "не дальше 6 клеток от сундука с товаром — и горожане придут за покупками.";
    let words = format!("Рецепт прилавка уже открыт: сделай прилавок и поставь {near}");
    assert_eq!(tip(&world), words);
    let left = world.bag.add(&world.catalog, Stack::new(Item::STALL, 1));
    assert!(left.is_empty());
    let words = format!("Прилавок у тебя в рюкзаке: поставь его {near}");
    assert_eq!(tip(&world), words, "двор ещё пустой");

    build(&mut world, Machine::Basket, -20);
    bank(&mut world, -18, 20);
    let chest = build(&mut world, Machine::Chest, -23);
    world.hire(world.hero.position).0.unwrap();
    live(&mut world, 1.5);
    assert_eq!(listen(&mut world, 10.0), 0);
    assert_eq!(tip(&world), words, "продавать пока нечего");

    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::CHERRY, 80);
    assert_eq!(listen(&mut world, 3.0), 1);
    assert_eq!(told(&mut world), "Зовёт: Прилавок");
    let board = world.farm_board();
    let call = "Прилавок: лежит в рюкзаке, а урожай копится — поставь его у этого ящика";
    assert_eq!(calls(&board), [call]);
    assert_eq!(rows(&board, STALL)[0].cell, Some(at(-23)));
    let mut summary = board.summary.iter();
    assert!(summary.any(|line| line.1 == "Нужна твоя лапа: 1"));

    build(&mut world, Machine::Stall, -25);
    let board = world.farm_board();
    assert_eq!(rows(&board, STALL)[0].name, "Покупатели");
    assert!(!calls(&board).contains(&call.into()));
}

/// Строка доски ведёт к своей постройке, что бы с ней ни случилось, пока её не снимут.
#[test]
fn a_board_row_leads_to_its_building() {
    let mut world = yard();
    let basket = build(&mut world, Machine::Basket, -20);
    listen(&mut world, 3.0);
    let row = rows(&world.calls.board, "РАБОТНИКИ")[0].clone();
    assert!(world.show_way(&row));
    let card = world.now(false).unwrap();
    assert_eq!(
        (card.text.as_str(), card.at),
        ("Дорога: Корзина", Some(center((HOME - 20, FLOOR - 1))))
    );

    // Пришёл работник, и строка теперь зовётся иначе.
    world.hire(world.hero.position).0.unwrap();
    listen(&mut world, 3.0);
    let name = world.workplace(basket).unwrap().worker.unwrap().nick();
    assert_eq!(told(&mut world), format!("Дорога: {name}"));
    world.damage(basket, 1e6, 1.0);
    listen(&mut world, 3.0);
    assert!(!told(&mut world).starts_with("Дорога"));

    // Подсказка ни к чему не ведёт.
    let tip = world.calls.board.sections[0].rows[0].clone();
    assert!(!world.show_way(&tip));
}
