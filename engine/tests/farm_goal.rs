//! Хозяйство на карточке «Сейчас» глазами игрока: чего ждёт двор, что в нём построить дальше, кого нанять
//! и на что потратить рыбок. Слово в слово её сверяет examples/verify_farm_goal.rs.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{work::Deal, Card, Desk, GameWorld, Input, KnockStage, Player, Purse, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 40;
const HOME: i32 = 100;
/// Столько секунд дело стоит, прежде чем карточка сменит его.
const STUCK: f64 = 301.0;

/// Ровный двор вдали от лагеря: доска склада, сундук рядом с ней и котик с пустым рюкзаком и кошельком.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.give_kit();
    for x in HOME - 70..=HOME + 90 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..FLOOR + 5 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    build(&mut world, Machine::Storage, HOME);
    build(&mut world, Machine::Chest, HOME + 1);
    world.bag.slots.fill(Stack::EMPTY);
    world.take_purse(Purse::default(), 7);
    world.purse.fish = Some(0);
    (world.clock.day, world.clock.time) = (2, 0.3);
    stand(&mut world, HOME - 20);
    live(&mut world, 0.5);
    world
}

/// Построить на полу двора. Возвращает номер постройки.
fn build(world: &mut GameWorld, kind: Machine, x: i32) -> usize {
    let cell = Cell { x, y: FLOOR - 1 };
    world.build(kind, cell).unwrap();
    world.building_at(cell).unwrap()
}

fn floor(x: i32) -> mur_glitch_core::math::Vec2 {
    center((x, FLOOR - 1))
}

fn stand(world: &mut GameWorld, x: i32) {
    world.hero.position = floor(x).offset(0., -3.);
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let left = world.bag.add(&world.catalog, Stack::new(item, count));
    assert!(left.is_empty());
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
    }
}

/// Прошло столько секунд, а котик ничего не делал.
fn idle(world: &mut GameWorld, seconds: f64) {
    world.clock.seconds += seconds;
}

fn card(world: &mut GameWorld) -> Card {
    world.now(false).unwrap()
}

/// Ради чего дело, оно само и счёт.
fn told(world: &mut GameWorld) -> String {
    let card = card(world);
    format!("{}: {} {}/{}", card.title, card.text, card.have, card.need)
}

const CARGO: &str = "Котолёт → «Снег»: Собери груз · Бревно 0/30";

#[test]
fn a_hired_cat_gets_its_chest_before_the_cargo() {
    let mut world = yard();
    assert_eq!(told(&mut world), CARGO);
    build(&mut world, Machine::Basket, HOME + 20);
    assert_eq!(told(&mut world), CARGO, "место пока ничьё не ждёт");
    world.hire(floor(HOME + 20)).0.unwrap();
    let title = "Корзина ждёт сундук";
    let ore = card(&mut world);
    assert_eq!(told(&mut world), format!("{title}: Добудь медную руду 0/6"));
    assert_eq!((ore.aim, ore.make), (Some(Item::CHEST), None));

    give(&mut world, Item::COPPER_ORE, 2);
    let ingot = card(&mut world);
    assert_eq!(ingot.text, "Сделай медный слиток");
    assert_eq!(ingot.make, Some(Item::COPPER_INGOT));
    give(&mut world, Item::COPPER_INGOT, 3);
    assert_eq!(card(&mut world).make, Some(Item::CHEST));
    give(&mut world, Item::CHEST, 1);
    let put = card(&mut world);
    assert_eq!(put.text, "Поставь сундук у корзины");
    assert_eq!(put.at, Some(floor(HOME + 21)), "рядом, а не на ней");
    build(&mut world, Machine::Chest, HOME + 22);

    // Дальше — копилка: платить работнику нечем. Не заинтересовало — карточка о другом, а груз всё это
    // время тоже стоял.
    world.bag.slots.fill(Stack::EMPTY);
    let pail = "Работники ждут копилку: Добудь медную руду 0/4";
    assert_eq!(told(&mut world), pail);
    idle(&mut world, STUCK);
    assert_eq!(card(&mut world).title, "Хозяйство");
    give(&mut world, Item::COPPER_ORE, 1);
    assert_eq!(
        card(&mut world).title,
        "Работники ждут копилку",
        "дело пошло"
    );
}

#[test]
fn a_still_cargo_gives_way_to_the_next_building() {
    let mut world = yard();
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, STUCK);
    // С удочки у озера хозяйство и начинается.
    let rod = card(&mut world);
    assert_eq!(told(&mut world), "Хозяйство: Собери брёвна 0/3");
    assert_eq!(rod.aim, Some(Item::WORK_ROD));
    give(&mut world, Item::WORK_ROD, 1);
    let lake = card(&mut world);
    assert_eq!(lake.text, "Поставь удочку у озера");
    // Рамка — на берегу, и до воды с него удочка достаёт.
    let (x, y) = cell_of(lake.at.unwrap());
    world.build(Machine::Rod, Cell { x, y }).unwrap();
    let rod = world.building_at(Cell { x, y }).unwrap();
    live(&mut world, 1.);
    assert_ne!(world.rod(rod).unwrap().water, (0, 0));
    world.pick_up(rod).unwrap();

    // И на неё пять минут, потом снова груз, а за ним — следующее в очереди: терминал лагеря.
    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, STUCK);
    let terminal = card(&mut world);
    assert_eq!(terminal.text, "Прочитай терминал");
    assert!(
        terminal.detail.starts_with("Чертёж «"),
        "{}",
        terminal.detail
    );
    // Груз сдвинулся, пока карточка вела к терминалу: она всё равно договорит.
    give(&mut world, Item::LOG, 1);
    assert_eq!(card(&mut world).text, "Прочитай терминал");
    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), CARGO.replace("0/30", "1/30"));

    // Прилавок откроет первое поручение жителя.
    idle(&mut world, STUCK);
    let meet = card(&mut world);
    assert_eq!(meet.title, "Жители ждут помощи");
    assert!(
        meet.detail.ends_with("Откроет рецепт прилавка"),
        "{}",
        meet.detail
    );
}

/// Ведёт ли карточка двор, а не рейс.
fn is_home(world: &mut GameWorld) -> bool {
    !card(world).title.starts_with("Котолёт")
}

/// Положить в сундук у доски весь груз рейса.
fn pack(world: &mut GameWorld) {
    let chest = world.store_chests()[0];
    let chest = world.buildings[chest].chest.as_mut().unwrap();
    for (slot, line) in chest.slots.iter_mut().zip(&world.voyage.cargo) {
        *slot = Stack::new(line.item, line.need);
    }
    live(world, 0.5);
}

/// Про котолёт котик уже знает, а сам занят домом: пять минут карточка зовёт к рейсу, потом ведёт двор и
/// возвращается. Сделал шаг рейса посреди рассказа о дворе — она сразу ведёт дальше.
#[test]
fn every_step_to_the_rocket_takes_turns_with_the_yard() {
    let mut world = yard();
    pack(&mut world);
    let voyage = |text: &str| format!("Котолёт → «Снег»: {text}");
    let build = voyage("Построй котолёт у доски 1/1");
    assert_eq!(told(&mut world), build);
    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), "Хозяйство: Собери брёвна 0/3");
    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), build);
    idle(&mut world, STUCK);
    assert!(is_home(&mut world));

    // Котолёт встал, и груз сразу в трюме: дальше ядро.
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.5);
    let core = voyage("Возьми ядро из сундука 0/1");
    assert_eq!(told(&mut world), core);
    idle(&mut world, STUCK);
    assert!(is_home(&mut world));
    // Под землёй копают и для дуг: оттуда карточка не отзывает.
    let grass = i32::from(world.land.surface[HOME as usize]);
    world.hero.position = center((HOME, grass + 7));
    assert_eq!(told(&mut world), core);
    stand(&mut world, HOME - 20);
    assert!(is_home(&mut world));
    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), core);
    // Ядро в рюкзаке — шаг вперёд, и пять минут идут заново.
    idle(&mut world, STUCK - 2.0);
    give(&mut world, Item::RAINBOW_CORE, 1);
    let place = voyage("Поставь ядро у котолёта 0/1");
    assert_eq!(told(&mut world), place);
    idle(&mut world, STUCK - 2.0);
    assert_eq!(told(&mut world), place);

    // Котолёт прилетел из прошлого рейса пустым, а новый груз уже собран.
    world.voyage.rocket.as_mut().unwrap().hold = None;
    live(&mut world, 0.5);
    pack(&mut world);
    let load = voyage("Загрузи котолёт у доски 1/1");
    assert_eq!(told(&mut world), load);
    idle(&mut world, STUCK);
    assert!(is_home(&mut world));
}

/// Котолёт заправлен. Первые пять минут от него не отзовут ни работник без сундука, ни помятый пресс. А не сел котик —
/// значит, остаётся дома: двор и все его зовы снова тут, и котолёт ждёт своей очереди.
#[test]
fn a_fueled_rocket_lets_the_cat_stay_at_home() {
    let mut world = yard();
    pack(&mut world);
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.5);
    world.voyage.rocket.as_mut().unwrap().fuel = 1.0;
    build(&mut world, Machine::Basket, HOME + 20);
    world.hire(floor(HOME + 20)).0.unwrap();
    let press = build(&mut world, Machine::Press, HOME - 6);
    world.halt(press);
    give(&mut world, Item::SCRAP, 1);

    let ready = "Котолёт → «Снег»: Садись в котолёт 0/1";
    for _ in 0..4 {
        assert_eq!(told(&mut world), ready);
        idle(&mut world, 61.0);
    }
    assert_eq!(told(&mut world), ready);
    idle(&mut world, 61.0);
    assert_eq!(card(&mut world).title, "Корзина ждёт сундук");
    card(&mut world); // Зовы двора снова ждут своей минуты.
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), "Налёт теней: Почини после налёта 0/1");
    idle(&mut world, 61.0);
    assert_eq!(card(&mut world).title, "Корзина ждёт сундук");
    // Обо всём сказано по пять минут — и снова котолёт.
    let mut turns = Vec::new();
    while is_home(&mut world) {
        turns.push(card(&mut world).title);
        assert!(turns.len() < 9, "{turns:?}");
        idle(&mut world, STUCK);
    }
    assert_eq!(told(&mut world), ready);
}

#[test]
fn spare_fish_call_for_a_lesson_once_a_day() {
    let mut world = yard();
    build(&mut world, Machine::Basket, HOME + 20);
    build(&mut world, Machine::Chest, HOME + 22);
    let pail = build(&mut world, Machine::Pail, HOME + 18);
    world.hire(floor(HOME + 20)).0.unwrap();
    let fill = |world: &mut GameWorld, fish| {
        let Work::Pail(pail) = &mut world.buildings[pail].work else {
            panic!("это копилка")
        };
        pail.fish = fish;
    };
    fill(&mut world, 8);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), CARGO, "на рассвет рыбки не останется");
    fill(&mut world, 9);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    let lesson = card(&mut world);
    assert_eq!(
        told(&mut world),
        "Рыбок хватает на учёбу: Научи работника 0/1"
    );
    assert!(lesson.desk == Some(Desk::Lesson) && lesson.at.is_none());
    assert!(lesson
        .detail
        .ends_with(" станет быстрее: 8 рыбок из копилок"));

    // Минута прошла — до завтра карточка о другом. Под землёй и ночью она не зовёт.
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), CARGO);
    world.clock.day += 1;
    give(&mut world, Item::LOG, 1); // Груз идёт: иначе учёбу предложат вместо него.
    assert_eq!(card(&mut world).desk, None);
    idle(&mut world, 61.0);
    let grass = i32::from(world.land.surface[HOME as usize]);
    world.hero.position = center((HOME, grass + 7));
    assert_eq!(card(&mut world).desk, None);
    stand(&mut world, HOME - 20);
    assert_eq!(card(&mut world).desk, Some(Desk::Lesson));
    let board = world.farm_board();
    let rows = board.sections.iter().flat_map(|section| &section.rows);
    let deal = rows.filter_map(|row| row.deal).next().unwrap();
    assert!(matches!(deal, Deal::Lesson { stars: 1, .. }));
    world.make_deal(deal).unwrap().unwrap();
    assert_eq!(
        card(&mut world).have,
        1,
        "первый уже учён, и карточка снова о брёвнах"
    );
}

/// Помятое тенями карточка зовёт починить минуту в день: сперва то, что ближе к метке базы.
#[test]
fn ruins_call_to_be_mended_once_a_day() {
    let mut world = yard();
    let far = build(&mut world, Machine::Burner, HOME + 14);
    let near = build(&mut world, Machine::Press, HOME - 6);
    world.open_bag(Some(Cell {
        x: HOME + 1,
        y: FLOOR - 1,
    }));
    world.mark_base().unwrap();
    world.close_bag();
    world.halt(far);
    world.halt(near);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    // Чинить нечем — сперва камень.
    let stone = card(&mut world);
    assert_eq!(told(&mut world), "Налёт теней: Накопай камня 0/1");
    assert!(stone.detail.ends_with("Пресс · Чинят камнем или хламом"));
    give(&mut world, Item::SCRAP, 2);
    let mend = card(&mut world);
    assert_eq!(
        told(&mut world),
        "Налёт теней: Почини после налёта 0/1",
        "собирал груз, а о помятом никто не сказал"
    );
    assert_eq!(mend.detail, "Пресс · Возьми в лапу камень или хлам");
    assert_eq!((mend.icon, mend.at), (Item::PRESS, Some(floor(HOME - 6))));
    assert_eq!(
        mend.paw,
        Some(Item::SCRAP),
        "нажатие на карточку достаёт хлам"
    );

    // Починил — карточка ведёт к следующему, и минута идёт заново.
    idle(&mut world, 50.0);
    assert!(world.repair_held(near));
    assert_eq!(card(&mut world).at, Some(floor(HOME + 14)));
    idle(&mut world, 50.0);
    assert_eq!(card(&mut world).title, "Налёт теней");
    idle(&mut world, 11.0);
    assert_eq!(told(&mut world), CARGO);

    // Не до того — три дня напомнит и отстанет, пока не помнут что-то ещё.
    let calls = |world: &mut GameWorld| {
        world.clock.day += 1;
        give(world, Item::LOG, 1); // Груз идёт: иначе карточка сменила бы его сама.
        card(world);
        idle(world, 61.0);
        let calls = card(world).title == "Налёт теней";
        idle(world, 61.0);
        assert_ne!(card(world).title, "Налёт теней");
        calls
    };
    let days: Vec<_> = (0..3).map(|_| calls(&mut world)).collect();
    assert_eq!(days, [true, true, false]);
    world.buildings[far].broken = false;
    card(&mut world);
    world.halt(near);
    assert!(calls(&mut world));
}

/// Дорога бывает длиннее минуты. Котик идёт, куда позвали, — карточка ведёт его дальше, а стоит или повернул
/// назад — гаснет в свой срок.
#[test]
fn a_call_lasts_while_the_cat_is_on_its_way() {
    let mut world = yard();
    let ruin = build(&mut world, Machine::Burner, HOME + 80);
    world.halt(ruin);
    give(&mut world, Item::SCRAP, 1);
    card(&mut world);
    idle(&mut world, 61.0);
    assert_eq!(card(&mut world).title, "Налёт теней");
    for x in [HOME, HOME + 20, HOME + 40, HOME + 60, HOME + 30] {
        idle(&mut world, 50.0);
        stand(&mut world, x);
        assert_eq!(card(&mut world).title, "Налёт теней", "котик на {x}");
    }
    idle(&mut world, 11.0);
    assert_ne!(card(&mut world).title, "Налёт теней");
}

/// Ростков часто два: один подарили снизу, другой — Садовник. Из равных карточка ведёт к ближнему, а не к тому,
/// что посажен раньше. И лепестки зовёт сорвать с ближнего.
#[test]
fn of_two_buds_the_card_leads_to_the_near_one() {
    let mut world = yard();
    world.knock.stage = KnockStage::Done;
    let buds = [HOME - 60, HOME + 60].map(|x| build(&mut world, Machine::LightBud, x));
    give(&mut world, Item::BURNER, 1);
    card(&mut world);
    idle(&mut world, 61.0);
    let leads = |world: &mut GameWorld, text: &str, aside: i32| {
        for (from, to) in [(HOME + 20, HOME + 60), (HOME - 20, HOME - 60)] {
            stand(world, from);
            let card = card(world);
            let at = Some(floor(to + aside));
            assert_eq!((card.text.as_str(), card.at), (text, at));
        }
    };
    // Горелку зовут ставить через клетку слева от ростка.
    leads(&mut world, "Поставь горелку у ростка", -2);

    for bud in buds {
        let Work::Bud(flower) = &mut world.buildings[bud].work else {
            panic!("это росток")
        };
        flower.bloom = 1;
    }
    world.echo.song.awake = true;
    live(&mut world, 0.1); // Лапа поднимается у берега.
    card(&mut world);
    idle(&mut world, 61.0); // К ростку карточка вела сама, а к лепесткам зовёт через минуту.
    leads(&mut world, "Сорви лепестки", 0);
}

#[test]
fn a_stall_moves_to_its_crops() {
    let mut world = yard();
    let stall = build(&mut world, Machine::Stall, HOME + 20);
    build(&mut world, Machine::Basket, HOME + 40);
    build(&mut world, Machine::Pail, HOME + 38);
    let store = build(&mut world, Machine::Chest, HOME + 43);
    world.hire(floor(HOME + 40)).0.unwrap();
    let chest = world.buildings[store].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(Item::CHERRY, 80);
    // Прилавок осматривается раз в две секунды.
    live(&mut world, 2.5);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    let take = card(&mut world);
    assert_eq!(
        told(&mut world),
        "Прилавок не видит урожай: Сними прилавок 0/1"
    );
    assert_eq!(take.at, Some(floor(HOME + 20)));
    let words = "До урожая 23 клетки, а прилавок достаёт на 6. Перенеси его к ящику";
    assert_eq!(take.detail, words);

    world.pick_up(stall).unwrap();
    let put = card(&mut world);
    assert_eq!(put.text, "Поставь прилавок у урожая");
    assert_eq!(put.at, Some(floor(HOME + 44)));
    build(&mut world, Machine::Stall, HOME + 45);
    assert_eq!(told(&mut world), CARGO);
}

/// Корзина с работником и сундук, где лежит столько вишни, а прилавок котик носит в рюкзаке. Возвращает номер
/// сундука.
fn harvest(world: &mut GameWorld, cherries: u32) -> usize {
    build(world, Machine::Basket, HOME + 40);
    build(world, Machine::Pail, HOME + 38);
    let store = build(world, Machine::Chest, HOME + 43);
    world.hire(floor(HOME + 40)).0.unwrap();
    give(world, Item::STALL, 1);
    bear(world, store, cherries);
    store
}

fn bear(world: &mut GameWorld, store: usize, cherries: u32) {
    let chest = world.buildings[store].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(Item::CHERRY, cherries);
}

/// Урожай копится, а прилавок лежит в рюкзаке: карточка раз в день зовёт поставить его у ящика.
#[test]
fn a_carried_stall_is_called_to_the_crops() {
    let mut world = yard();
    let store = harvest(&mut world, 50);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), CARGO, "урожая пока мало");

    bear(&mut world, store, 80);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, 61.0);
    let call = "Прилавок лежит в рюкзаке: Поставь прилавок у урожая 0/1";
    assert_eq!(told(&mut world), call);
    let put = card(&mut world);
    assert_eq!(put.at, Some(floor(HOME + 44)));
    let words = "Не дальше 6 клеток от ящика — и покупатели спросят плоды";
    assert_eq!(put.detail, words);

    // Минута прошла — до завтра карточка о другом.
    for _ in 0..2 {
        idle(&mut world, 61.0);
        assert_eq!(told(&mut world), CARGO);
    }
    world.clock.day += 1;
    give(&mut world, Item::LOG, 1); // Груз идёт: иначе карточка сменила бы его сама.
    card(&mut world);
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), call);
    build(&mut world, Machine::Stall, HOME + 45);
    assert_eq!(told(&mut world), CARGO.replace("0/30", "1/30"));
}

/// И в очереди построек прилавку место у ящика с урожаем, а не у метки базы.
#[test]
fn a_carried_stall_waits_its_turn_by_the_crops() {
    let offer = |cherries| {
        let mut world = yard();
        world.land.terminals.clear();
        build(&mut world, Machine::Rod, HOME + 10);
        harvest(&mut world, cherries);
        // Раз в день о нём уже позвали: дальше прилавок ждёт своей очереди.
        for wait in [61.0, 61.0, STUCK] {
            card(&mut world);
            idle(&mut world, wait);
        }
        let Cell { x, y } = world.base_mark();
        let base = center((x, y));
        let put = card(&mut world);
        (format!("{}: {}", put.title, put.text), put.at, base)
    };
    let (text, at, base) = offer(50);
    assert_eq!(text, "Хозяйство: Поставь прилавок у базы");
    assert_eq!(at, Some(base.offset(16., 0.)), "рядом с меткой базы");
    let (text, at, _) = offer(80);
    assert_eq!(text, "Хозяйство: Поставь прилавок у урожая");
    assert_eq!(at, Some(floor(HOME + 44)));
}

#[test]
fn the_first_worker_is_met_at_a_free_place() {
    let mut world = yard();
    build(&mut world, Machine::Basket, HOME + 20);
    world.clock.time = 0.62;
    let wait = card(&mut world);
    assert_eq!(
        told(&mut world),
        "Место ждёт работника: Жди ниндзя у рабочего места 0/1"
    );
    assert_eq!(wait.at, Some(floor(HOME + 20)));

    world.clock.time = 0.7;
    live(&mut world, 0.1);
    assert!(!world.ninjas.is_empty(), "место свободно, и отряд пришёл");
    let ninja = card(&mut world);
    assert_eq!(ninja.text, "Расколдуй котика-ниндзя");
    assert!(world
        .ninjas
        .iter()
        .any(|cat| ninja.at == Some(cat.position)));
    // До места дальше восьмидесяти клеток: расколдованный так далеко не остался бы.
    let far = world.building_at(Cell {
        x: HOME + 20,
        y: FLOOR - 1,
    });
    world.pick_up(far.unwrap()).unwrap();
    build(&mut world, Machine::Basket, HOME + 85);
    let (lead, free) = ("Веди ниндзя к рабочему месту", "Расколдуй котика-ниндзя");
    assert_eq!(card(&mut world).text, lead);
    // Ниндзя прыгает на самом краю, а карточка слов не меняет.
    for (away, asks) in [(78, lead), (70, free), (78, free), (82, lead)] {
        for ninja in &mut world.ninjas {
            ninja.position = floor(HOME + 85 - away);
        }
        assert_eq!(card(&mut world).text, asks, "{away} клеток");
    }

    world.hire(floor(HOME + 85)).0.unwrap();
    assert_ne!(card(&mut world).title, "Место ждёт работника");
}

#[test]
fn an_empty_pond_gets_its_two_fish() {
    let mut world = yard();
    for x in HOME + 30..HOME + 36 {
        for y in FLOOR..FLOOR + 3 {
            world.set_tile(x, y, Tile::WATER.0);
        }
    }
    build(&mut world, Machine::Rod, HOME + 29);
    live(&mut world, 2.5);
    assert_eq!(told(&mut world), CARGO);
    idle(&mut world, STUCK);
    assert_eq!(
        told(&mut world),
        "Пруд ждёт мальков: Добудь медную руду 0/4"
    );
    give(&mut world, Item::BUCKET, 1);
    assert_eq!(card(&mut world).text, "Зачерпни ведро воды");
    world.bag.remove(Item::BUCKET, 1);
    give(&mut world, Item::BUCKET_WATER, 1);
    assert_eq!(told(&mut world), "Пруд ждёт мальков: Собери брёвна 0/3");
    give(&mut world, Item::WORK_ROD, 1);
    assert_eq!(card(&mut world).text, "Поставь удочку у озера");
    world.bag.remove(Item::BUCKET_WATER, 1);
    give(&mut world, Item::BUCKET_FISH, 1);
    let release = card(&mut world);
    assert_eq!(
        told(&mut world),
        "Пруд ждёт мальков: Выпусти рыбку в пруд 0/2"
    );
    assert_eq!(release.at, Some(center((HOME + 30, FLOOR))));

    // Две рыбки в кошельке — ведро ни к чему.
    world.bag.remove(Item::BUCKET_FISH, 1);
    world.purse.fish = Some(2);
    assert_eq!(card(&mut world).text, "Выпусти двух рыбок у удочки");
}
