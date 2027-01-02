//! Сосед один (engine/src/world/keeper/alone.rs): пока в мире никого, мир стоит, а сосед строит одно новое и ждёт с ним гостей.
use mur_glitch_core::{
    body::center,
    catalog::{balance::DUSK_START, Item},
    chat::Mode,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Lands,
    world::{
        save::{decode, encode},
        Bulletin, Card, GameWorld, Greets, Guest, Input, KeeperLine, KeeperPart, KeeperSolo,
        Letter, Load, Player, Purse, Sower, WorldFile, WorldId,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const PACKS: [&str; 4] = [
    include_str!("../../worlds/murgrad.json"),
    include_str!("../../worlds/kosmosklon.json"),
    include_str!("../../worlds/rubber_forest.json"),
    include_str!("../../worlds/clockwork_yard.json"),
];
const NOON: f64 = 0.3;
/// С какого часа мир спит.
const SINCE: i64 = 1_798_700_000;
const MURA: i64 = 77;
const TIM: i64 = 78;
/// Дольше часа он один не трудится.
const HOUR: usize = 3600 * 60;

fn open(pack: &str) -> GameWorld {
    let mut world = WorldFile::read(pack).unwrap().found(31337, PLAYER);
    world.open_to_guests(Mode::Text);
    world.clock.time = NOON;
    world
}

/// Сосед трудится один, пока не кончит. Чем кончил.
fn labour(world: &mut GameWorld, since: i64) -> KeeperSolo {
    for _ in 0..HOUR {
        match world.work_alone(since) {
            Some(KeeperSolo::Works) => {}
            Some(done) => return done,
            None => panic!("он и не начинал"),
        }
    }
    panic!("он трудится дольше часа");
}

fn built(world: &mut GameWorld, since: i64) -> String {
    match labour(world, since) {
        KeeperSolo::Built(thing) => thing,
        other => panic!("не построил: {other:?}"),
    }
}

fn post(world: &GameWorld) -> Cell {
    let mut cells = world.buildings.iter().map(|building| building.cell);
    cells.find(|&cell| world.is_keeper_post(cell)).unwrap()
}

/// Сундук соседа — справа от его таблички.
fn his_chest(world: &GameWorld) -> usize {
    let Cell { x, y } = post(world);
    world.building_at(Cell { x: x + 1, y }).unwrap()
}

/// Котик пришёл и встал у таблички соседа.
fn come(world: &mut GameWorld, uid: i64, nick: &str) {
    world.join(Guest {
        uid,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Greets::default(),
    });
    let Cell { x, y } = post(world);
    world.pass_turn(world.seat_of(uid).unwrap());
    world.hero.teleport(center((x - 2, y)));
    world.share_turn();
}

/// Что сосед рассказывает за столько секунд.
fn hear(world: &mut GameWorld, seconds: usize) -> Vec<String> {
    let charter = world.charter().unwrap().clone();
    let mut heard: Vec<String> = Vec::new();
    for _ in 0..seconds * 60 {
        world.play(Input::default());
        let voice = world.keeper().unwrap().voice();
        if voice.left > 0. && matches!(voice.line, KeeperLine::Recalls(_)) {
            let words = voice.words(&charter);
            if heard.last() != Some(&words) {
                heard.push(words);
            }
        }
    }
    heard
}

/// Что этому котику делать сейчас.
fn card(world: &mut GameWorld, uid: i64) -> Option<Card> {
    world.pass_turn(world.seat_of(uid).unwrap());
    let card = world.now(false);
    world.share_turn();
    card
}

fn shows(line: &str) -> bool {
    line.starts_with("Пока никого не было, я построил")
}

#[test]
fn a_lonely_neighbor_builds_one_new_thing_and_the_world_stands() {
    for pack in PACKS {
        let mut world = open(pack);
        let (clock, drops) = (world.clock, world.drops.list.len());
        let hero: Vec2 = world.hero.position;
        assert_eq!(world.bulletin(), Bulletin::default(), "ещё ничего нового");
        let first = built(&mut world, SINCE);
        assert!(
            !first.is_empty(),
            "первая постройка — из файла, и имя у неё есть"
        );
        // Время, ночь и тени стоят, и котик-сторож тоже.
        assert_eq!(world.clock, clock);
        assert!(world.phantoms.is_empty() && world.hero.position == hero);
        assert!(
            world.drops.list.len() <= drops + 4,
            "сор он за собой не копит"
        );
        assert!(
            world.ear.cues.is_empty() && world.omens.len() < 4,
            "слушать некому"
        );
        let news = Bulletin {
            thing: first.clone(),
            lacks: None,
        };
        assert_eq!(world.bulletin(), news);
        // Одна на каждый сон: дальше он ждёт гостей.
        assert!((0..600).all(|_| world.work_alone(SINCE).is_none()));
        // А поспал мир ещё раз — будет и ещё одна.
        let second = built(&mut world, SINCE + 90_000);
        assert_ne!(second, first);
        assert_eq!(world.bulletin().thing, second);
    }
}

/// Библиотека кончилась — дальше он собирает своё по заготовкам, службы не дожидаясь. Их названия придумали мы, и читать их можно
/// всем.
#[test]
fn after_the_shelf_he_invents_without_the_service() {
    let mut world = open(PACKS[0]);
    world.help_keeper();
    let mut names = Vec::new();
    for night in 0..8 {
        names.push(built(&mut world, SINCE + night * 90_000));
    }
    let (shelf, own) = names.split_at(5);
    assert!(shelf.contains(&"Фонарная аллея".to_owned()), "{names:?}");
    assert!(own
        .iter()
        .all(|name| !name.is_empty() && !shelf.contains(name)));
    assert_eq!(world.keeper().unwrap().asked(), None, "просить ему некого");
    assert_eq!(world.bulletin().thing, names[7]);
    // А названия от модели в новости не идут: их сочинили не мы.
    let day = world.clock.day;
    world.chronicle.note(day, ["own", "Звездолёт", ""], 1);
    world.chronicle.note(day, ["own", "", ""], 1);
    assert_eq!(world.bulletin().thing, names[7]);
}

/// Первый, кто вернулся, узнаёт от него самого, что и где тот построил. Второй раз он об этом не говорит.
#[test]
fn the_first_guest_is_shown_the_new_building() {
    let mut world = open(PACKS[1]);
    let thing = built(&mut world, SINCE);
    // Сервер перезапустили: мир прочли из файла, а показать он ещё не успел.
    let bytes = encode(&world.save());
    let mut world = GameWorld::open(decode(&bytes).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    assert!(
        (0..60).all(|_| world.work_alone(SINCE).is_none()),
        "и второй раз не строит"
    );
    come(&mut world, MURA, "Мура");
    let heard = hear(&mut world, 90);
    let shown: Vec<&String> = heard.iter().filter(|line| shows(line)).collect();
    assert_eq!(shown.len(), 1, "{heard:?}");
    assert!(shown[0].contains(&format!("«{thing}»")), "{shown:?}");
    let charter = world.charter().unwrap();
    let sides = [KeeperPart::ShowsLeft, KeeperPart::ShowsRight];
    let sides = sides.map(|side| side.words(charter).replace("{thing}", &thing));
    assert!(sides.contains(shown[0]), "{shown:?}");
    // Дальше ведёт карточка: стрелка — к самой постройке. Дошёл — дело сделано.
    world.clock.time = NOON;
    let card = card(&mut world, MURA).expect("карточка");
    assert_eq!(
        (&*card.text, card.icon),
        ("Посмотри новую постройку", Item::PLANKS)
    );
    assert!(card.detail.contains(&thing), "{card:?}");
    let look = |world: &mut GameWorld, uid: i64| {
        world.pass_turn(world.seat_of(uid).unwrap());
        world.hero.teleport(card.at.unwrap().offset(0., -24.));
        world.said.clear();
        world.share_turn();
        world.play(Input::default());
        world.pass_turn(world.seat_of(uid).unwrap());
        let said = std::mem::take(&mut world.said);
        world.share_turn();
        said
    };
    let here = format!("Вот она, новая постройка: «{thing}»!");
    assert!(look(&mut world, MURA).contains(&here));
    assert!(
        !look(&mut world, MURA).contains(&here),
        "второй раз — молча"
    );
    assert_ne!(self::card(&mut world, MURA).unwrap().text, card.text);
    world.part(MURA);

    // Кто что видел, помнит и файл мира. Тим ещё не смотрел: рассказ ему не повторят, а карточка доведёт.
    let bytes = encode(&world.save());
    let mut world = GameWorld::open(decode(&bytes).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    come(&mut world, TIM, "Тим");
    let heard = hear(&mut world, 60);
    assert!(!heard.iter().any(|line| shows(line)), "{heard:?}");
    // Вечером важнее постучать, а днём — посмотреть.
    world.clock.time = DUSK_START + 0.01;
    assert_eq!(self::card(&mut world, TIM).unwrap().text, "Постучи лапой");
    world.clock.time = NOON;
    assert_eq!(self::card(&mut world, TIM).unwrap().text, card.text);
    come(&mut world, MURA, "Мура");
    assert_ne!(self::card(&mut world, MURA).unwrap().text, card.text);
}

/// Пока он не показал, карточка зовёт к нему самому.
#[test]
fn the_card_leads_to_the_neighbor_first() {
    let mut world = open(PACKS[2]);
    // Мура тут уже своя: рассказ соседа она слышала.
    come(&mut world, MURA, "Мура");
    hear(&mut world, 60);
    world.part(MURA);
    built(&mut world, SINCE);
    come(&mut world, MURA, "Мура");
    let Cell { x, y } = post(&world);
    world.pass_turn(world.seat_of(MURA).unwrap());
    world.hero.teleport(center((x - 30, y - 6)));
    world.share_turn();
    let card = card(&mut world, MURA).unwrap();
    assert_eq!(card.text, "Загляни к соседу");
    assert_eq!(card.at, Some(center((x, y))));
}

/// Нужное прислали почтой, пока в мире никого: он достраивает сразу, не дожидаясь гостей.
#[test]
fn a_parcel_sets_him_to_work_again() {
    let mut world = open(PACKS[3]);
    let chest = his_chest(&world);
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    let mut goods: Vec<Stack> = slots.iter_mut().map(std::mem::take).collect();
    // Всё на месте, кроме нажимных плиток: их и ждать почтой.
    for (slot, stack) in slots.iter_mut().zip(&mut goods) {
        if stack.item != Item::PLATE {
            *slot = std::mem::take(stack);
        }
    }
    let stuck = labour(&mut world, SINCE);
    assert!(
        matches!(stuck, KeeperSolo::Stuck(Item::PLATE, _)),
        "{stuck:?}"
    );
    assert!(world.work_alone(SINCE).is_none());
    world.open_letter(&Letter {
        from: WorldId::named("murgrad").unwrap(),
        title: "Мурград".into(),
        load: Load::Parcel {
            nick: "Мура".into(),
            goods: (Item::PLATE, 30),
            back: None,
        },
    });
    assert!(!built(&mut world, SINCE).is_empty());
}

/// Нужного ему самому не добыть — он встаёт и говорит, чего ждёт. Принесли — достроит.
#[test]
fn he_tells_what_he_lacks_and_finishes_when_it_comes() {
    let mut world = open(PACKS[3]);
    let chest = his_chest(&world);
    // Сундук пуст, и взять блоки негде.
    let goods: Vec<_> = world.buildings[chest]
        .chest
        .as_mut()
        .unwrap()
        .slots
        .iter_mut()
        .map(std::mem::take)
        .collect();
    let KeeperSolo::Stuck(item, count) = labour(&mut world, SINCE) else {
        panic!("построил из ничего");
    };
    let news = world.bulletin();
    assert_eq!(news.lacks, Some((item, count)));
    assert!(!news.thing.is_empty());
    assert!(world.work_alone(SINCE).is_none(), "ждёт блоков");
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots
        .iter_mut()
        .zip(goods)
        .for_each(|(slot, stack)| *slot = stack);
    assert_eq!(built(&mut world, SINCE + 90_000), news.thing);
    assert_eq!(
        world.bulletin(),
        Bulletin {
            lacks: None,
            ..news
        }
    );
}
