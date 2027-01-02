//! В гости из дома: котолёт двора летает и в «Наши миры», а дом ждёт (engine/src/world/voyage/visit.rs).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    chat::Mode,
    daily::Date,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Hitch, Input, Player, Port, Shut, Sister, Trade, VoyageEvent, WorldId, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец доски.
const FLOOR: i32 = 40;
const HOME: i32 = 100;
const BOARD: Cell = Cell {
    x: HOME,
    y: FLOOR - 1,
};
/// Что просит рейс в Снег.
const SNOW: [(Item, u32); 7] = [
    (Item::LOG, 30),
    (Item::STONE, 80),
    (Item::COAL, 20),
    (Item::COPPER_ORE, 15),
    (Item::IRON_ORE, 8),
    (Item::APPLE, 8),
    (Item::FLOWER, 5),
];

fn id(name: &str) -> WorldId {
    WorldId::named(name).unwrap()
}

/// «Наши миры», какими их знает игра: где они и кто там живёт.
fn worlds() -> Vec<Sister> {
    let world = |(name, title, keeper, biome): (&str, &str, &str, Biome)| Sister {
        id: id(name),
        name: title.into(),
        biome,
        hosts: vec![format!("{name}.example.org:51164")],
        port: 0,
        players: 0,
        seats: 40,
        rests: None,
        trade: Trade {
            keeper: keeper.into(),
            ..Trade::default()
        },
        news: Default::default(),
    };
    let worlds = [
        ("murgrad", "Мурград", "Пончик", Biome::Meadow),
        ("kosmosklon", "Космосклон", "Иней", Biome::Snow),
    ];
    worlds.map(world).into()
}

/// Ровный двор под открытым небом: доска, сундук рядом с ней и котик.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..FLOOR + 4 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    let chest = Cell {
        x: HOME + 1,
        ..BOARD
    };
    world.build(Machine::Storage, BOARD).unwrap();
    world.build(Machine::Chest, chest).unwrap();
    world.hero.position = Vec2::new(center((HOME - 1, 0)).x(), f64::from(FLOOR * 16 - 11));
    world.bag.slots.fill(Stack::EMPTY);
    world.sisters = worlds();
    live(&mut world, 0.5);
    world
}

/// Прожить столько секунд и собрать, что случилось с котолётом.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<VoyageEvent> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
        told.append(&mut world.voyage.events);
    }
    told
}

/// Положить в сундук у доски всё, что она просит, и отдать.
fn load(world: &mut GameWorld) {
    world.count_cargo();
    let chest = world.store_chests()[0];
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    let stacks = world.voyage.cargo.iter().flat_map(|line| {
        let whole = line.need / 64;
        let parts = std::iter::repeat_n(64, whole as usize).chain([line.need % 64]);
        parts.map(|count| Stack::new(line.item, count))
    });
    for (slot, stack) in slots.iter_mut().zip(stacks.collect::<Vec<_>>()) {
        *slot = stack;
    }
    assert_eq!(world.build_rocket(), None);
}

fn touch(world: &mut GameWorld) {
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    world.play(Input::default());
}

/// Сесть в кабину и нажать красную кнопку.
fn launch(world: &mut GameWorld) {
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    world.hero.position = center((pad.x, pad.y)).offset(0., -8.);
    touch(world);
    let corner = world.room().expect("котик в кабине").corner;
    world.hero.position = corner.offset(168., -11.);
    touch(world);
    assert!(
        world.voyage.countdown.is_some(),
        "{:?}",
        world.launch_hitch()
    );
}

/// Тринадцать секунд: отсчёт и полпути.
fn fly(world: &mut GameWorld) {
    live(world, 13.1);
    assert!(world.flown.is_some() && world.is_in_flight());
}

#[test]
fn a_treat_is_enough_to_visit_a_neighbour() {
    let mut world = yard();
    let to = Port::from(id("murgrad"));
    // Первым зовёт край, а «Наши миры» — за стрелками.
    assert_eq!(world.course(), Some(Biome::Snow.into()));
    assert_eq!(world.turn_course(1), Some(to));
    assert_eq!(world.turn_course(-1), Some(id("kosmosklon").into()));
    assert!(!world.can_fly(Port::Home), "дома домой не летают");
    let answer = world.set_course(to);
    assert_eq!(
        answer.words(&world),
        "Летим в мир «Мурград»! Гостинец: яблоко 0/3."
    );
    let about =
        "Летим в гости! Там живёт Пончик. Захвати гостинец: дом подождёт, а рюкзак там свой.";
    assert_eq!(world.course_words(), ["«Мурград»", about]);
    // Новость соседа манит сильнее его имени, а игра вместе — сильнее новости.
    world.sisters[0].news.thing = "Ёлка с огнями".into();
    let news = "Летим в гости! Там новая постройка: «Ёлка с огнями». Захвати гостинец: дом подождёт, а рюкзак там свой.";
    assert_eq!(world.course_words()[1], news);
    world.sisters[0].news.lacks = Some((Item::SCREEN, 7));
    let lacks = "Летим в гости! Там строят «Ёлка с огнями», а не хватает: Экран ×7. ";
    assert!(
        world.course_words()[1].starts_with(lacks),
        "{:?}",
        world.course_words()
    );
    world.sisters[0].players = 2;
    assert!(world.course_words()[1].starts_with("Летим в гости! Там сейчас играют: 2."));

    // Котолёт встаёт тут же, и ни ядра, ни последней ночи ему не надо.
    load(&mut world);
    assert!(world.voyage.events.contains(&VoyageEvent::Built));
    live(&mut world, 4.5);
    assert_eq!(
        VoyageEvent::Built.words(&world),
        "Котолёт собран, гостинец в кабине! Садись — и красная кнопка."
    );
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.fuel, rocket.hold), (0., None));
    assert_eq!(world.board_button().0, "ГОСТИНЕЦ В КАБИНЕ");
    assert_eq!(world.launch_hitch(), None);
    launch(&mut world);
    fly(&mut world);
    assert!(!world.clock.is_night() && world.phantoms.is_empty());
    assert_eq!(world.flown.as_ref().map(|flown| flown.to), Some(to));
    assert_eq!(world.flight_words(), "Летим в мир «Мурград»…");

    // Котик уже там, а дом ложится в файл: котолёт на площадке, котик у дверцы.
    world.leave_for(id("murgrad"));
    assert!(world.flown.is_none() && world.voyage.flight.is_none());
    assert!(!world.hero.indoors && !world.is_loaded());
    let file = encode(&world.save());
    let mut home = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert!(home.voyage.rocket.is_some());

    // Вернулся — в кабине ответный гостинец. Один раз: летали-то туда один раз.
    let told = home.come_from(Biome::Meadow, "Пончик", "Мурград");
    let words = "В кабине гостинец! Пончик из мира «Мурград» передал: Гирлянда ×3!";
    assert_eq!(told.as_deref(), Some(words));
    assert_eq!(home.bag.count_of(Item::GARLAND), 3);
    assert_eq!(home.come_from(Biome::Meadow, "Пончик", "Мурград"), None);
}

/// Груз для Снега собирали три дня. Слетал в гости — он там же, где был, и бак тоже.
#[test]
fn a_visit_keeps_the_cargo_in_the_hold() {
    let mut world = yard();
    let list = world.voyage.cargo.iter().map(|line| (line.item, line.need));
    assert_eq!(list.collect::<Vec<_>>(), SNOW);
    load(&mut world);
    live(&mut world, 4.5);
    world.voyage.rocket.as_mut().unwrap().fuel = 0.4;
    let snow = Port::from(Biome::Snow);
    assert!(world.is_loaded() && world.launch_hitch() == Some(Hitch::Dry(0, 6)));

    let to = Port::from(id("kosmosklon"));
    world.set_course(to);
    assert!(!world.is_loaded());
    let hitch = world.launch_hitch().unwrap();
    assert_eq!(hitch, Hitch::Treatless(to));
    assert_eq!(
        hitch.words(&world),
        "В мир «Космосклон» летят с гостинцем: собери его у доски склада и загрузи котолёт."
    );
    load(&mut world);
    launch(&mut world);
    fly(&mut world);
    world.leave_for(id("kosmosklon"));
    assert_eq!(world.course(), Some(snow), "доска снова зовёт в край");
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.fuel, rocket.hold), (0.4, Some(snow)));
    assert!(world.is_loaded());
}

#[test]
fn a_silent_world_sends_the_rocket_back_with_the_treat() {
    let mut world = yard();
    let to = Port::from(id("murgrad"));
    world.set_course(to);
    load(&mut world);
    live(&mut world, 4.5);
    launch(&mut world);
    fly(&mut world);
    world.fly_back(id("murgrad"), Shut::Silent);
    let events = std::mem::take(&mut world.voyage.events);
    assert_eq!(events, [VoyageEvent::Turned(to, Shut::Silent)]);
    assert_eq!(
        events[0].words(&world),
        "Мир «Мурград» сейчас не отвечает — котолёт вернулся домой. Гостинец цел."
    );
    assert!(world.is_loaded() && world.launch_hitch().is_none());

    // А знала бы игра об этом раньше — и кнопка бы не нажалась.
    world.sisters[0].rests = Some(Shut::Silent);
    let hitch = world.launch_hitch().unwrap();
    assert_eq!(
        hitch.words(&world),
        "Мир «Мурград» сейчас не отвечает — рейса пока нет."
    );

    // Игра за котиком не полетела: котолёт сам садится обратно.
    world.sisters[0].rests = None;
    launch(&mut world);
    fly(&mut world);
    live(&mut world, 3.5);
    assert!(world.flown.is_none() && world.voyage.flight.is_none());
    assert!(world.is_loaded() && world.voyage.rocket.is_some());
}

#[test]
fn only_an_ordinary_home_of_one_cat_flies_to_visit() {
    assert!(yard().visits_worlds());
    let mut alone = yard();
    alone.sisters.clear();
    assert!(!alone.visits_worlds(), "игра не знает, куда лететь");
    let mut brave = yard();
    brave.set_one_life();
    assert!(!brave.visits_worlds(), "жизнь одна");
    let mut shared = yard();
    shared.open_to_friends(Mode::Text);
    assert!(!shared.visits_worlds(), "дома друзья");
    let mut today = GameWorld::of_day(Date::of_world(20270102).unwrap(), PLAYER);
    today.sisters = worlds();
    assert!(!today.visits_worlds(), "Мир дня");
    let mut story = GameWorld::begin_chapter(
        mur_glitch_core::campaign::Chapter::Postcard,
        PLAYER,
        Default::default(),
        false,
    );
    story.sisters = worlds();
    assert!(!story.visits_worlds(), "глава");
}
