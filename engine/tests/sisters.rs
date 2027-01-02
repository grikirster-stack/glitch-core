//! Созвездие: котолёт сервера возит котиков в миры соседних серверов (docs/adr/0041-rust-net.md). Список соседей и весть
//! о прилёте приносит сервер, остальное решает сам мир, поэтому у всех гостей выходит одно и то же.
use mur_glitch_core::{
    body::center,
    catalog::Item,
    chat::Mode,
    inventory::Stack,
    room::Fixture,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Arrival, Crossing, Departure, GameWorld, Hitch, Input, Letter, Load, Player, Port, Purse,
        Shut, Sister, Trade, Turn, VoyageEvent, WorldFile, WorldId, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURGRAD: &str = include_str!("../../worlds/murgrad.json");
const MURA: i64 = 11;
const PUSHOK: i64 = 12;

fn id(name: &str) -> WorldId {
    WorldId::named(name).unwrap()
}

fn sister(name: &str, title: &str, biome: Biome) -> Sister {
    Sister {
        id: id(name),
        name: title.into(),
        biome,
        hosts: vec![format!("{name}.example.org:51164")],
        port: 24652,
        players: 0,
        seats: 8,
        rests: None,
        trade: Trade::default(),
        news: Default::default(),
    }
}

fn sisters() -> Vec<Sister> {
    vec![
        sister("kosmosklon", "Космосклон", Biome::Snow),
        sister("rubber_forest", "Резиновый лес", Biome::Mushroom),
    ]
}

fn join(world: &GameWorld, uid: i64, nick: &str) -> Crossing {
    let mut guest = world.guest();
    (guest.uid, guest.sower.nick) = (uid, nick.into());
    guest.purse = Purse {
        fish: Some(10),
        ..Purse::default()
    };
    Crossing::Join(guest.into())
}

/// Сыграть ход, как его присылает сервер. В ответе — что мир сказал и что случилось с котолётом.
fn turn(world: &mut GameWorld, crossings: Vec<Crossing>, touches: &[usize]) -> Vec<String> {
    let input = |who| Input {
        touch: touches.contains(&who),
        ..Input::default()
    };
    world.take_turn(&Turn {
        unix: 1_800_000_000,
        crossings,
        inputs: (0..4).map(input).collect(),
        deeds: Vec::new(),
    });
    let events = std::mem::take(&mut world.voyage.events).into_iter();
    let mut said: Vec<String> = events.map(|event| event.words(world)).collect();
    for who in 0..world.players() {
        world.pass_turn(who);
        said.extend(world.said.iter().cloned());
    }
    world.share_turn();
    said
}

fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let turns = (seconds / STEP).round() as usize;
    (0..turns)
        .flat_map(|_| turn(world, Vec::new(), &[]))
        .collect()
}

/// Мурград на сервере, и в нём двое.
fn murgrad() -> GameWorld {
    found(MURGRAD)
}

fn found(file: &str) -> GameWorld {
    let mut world = WorldFile::read(file).unwrap().found(31337, PLAYER);
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Mode::Text);
    let guests = vec![join(&world, MURA, "Мура"), join(&world, PUSHOK, "Пушок")];
    turn(&mut world, guests, &[]);
    world
}

/// Положить билет в сундук порта и отдать его.
fn pay(world: &mut GameWorld) {
    world.count_cargo();
    let chest = world.store_chests()[0];
    for (slot, line) in world.voyage.cargo.clone().iter().enumerate() {
        let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
        slots[slot] = Stack::new(line.item, line.need);
    }
    assert_eq!(world.build_rocket(), None);
}

/// Посадить котика на этом месте в кабину и подвести к красной кнопке.
fn board(world: &mut GameWorld, who: usize) {
    enter(world, who);
    stand(world, who, 10);
}

/// Подвести котика в кабине к вещи в этом столбце.
fn stand(world: &mut GameWorld, who: usize, column: i32) {
    world.pass_turn(who);
    let corner = world.room().expect("котик в кабине").corner;
    let across = f64::from(column) * 16. + 8.;
    world.hero.position = corner.offset(across, -11.);
    world.share_turn();
}

fn enter(world: &mut GameWorld, who: usize) {
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    world.pass_turn(who);
    world.hero.position = center((pad.x, pad.y)).offset(0., -8.);
    world.share_turn();
    turn(world, Vec::new(), &[who]);
    turn(world, Vec::new(), &[]);
}

fn has(said: &[String], words: &str) -> bool {
    said.iter().any(|line| line == words)
}

#[test]
fn a_port_asks_for_a_ticket_to_the_next_world() {
    let mut world = murgrad();
    assert!(world.laps() && world.course_words()[0] == "Облёт планеты");

    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    live(&mut world, 0.5);
    assert!(world.flies_out() && world.is_port() && !world.laps());
    // Билет называет файл мира, а доска и сундук — порта, а не чьего-нибудь склада.
    assert_eq!(world.course(), Some(id("kosmosklon").into()));
    let cargo: Vec<_> = world
        .voyage
        .cargo
        .iter()
        .map(|line| (line.item, line.need))
        .collect();
    assert_eq!(cargo, [(Item::LOG, 4)]);
    assert!(!world.can_fly(Biome::Snow) && !world.can_fly(Biome::Meadow));
    let [head, blurb] = world.course_words();
    assert_eq!(head, "«Космосклон»");
    assert_eq!(
        blurb,
        "Летим в соседний мир. Там: снег, лёд и ёлочки, котики в ушанках и варежках. Летят те, кто в \
         кабине; рюкзак там свой."
    );
    // Брёвна есть в рюкзаке новичка: доска сперва предложит сложить их.
    let (caption, hint, _) = world.board_button();
    let packed = "Из рюкзака на склад: Бревно ×4";
    assert_eq!((caption, &*hint), ("СЛОЖИТЬ ГРУЗ!", packed));
    world.bag.slots.fill(Stack::EMPTY);
    let (caption, hint, live_button) = world.board_button();
    assert_eq!((caption, live_button), ("ОТДАТЬ БИЛЕТ!", false));
    assert!(hint.starts_with("Билет — то, что в списке."), "{hint}");
    let hitch = world.launch_hitch().unwrap();
    assert_eq!(hitch, Hitch::Ticket(id("kosmosklon").into()));
    assert_eq!(
        hitch.words(&world),
        "Нужен билет до мира «Космосклон»: положи его в сундук у доски склада и загрузи котолёт."
    );

    // Стрелки листают соседей по кругу.
    let next = world.turn_course(1).unwrap();
    assert_eq!(next, id("rubber_forest").into());
    let answer = world.set_course(next);
    assert_eq!(
        answer.words(&world),
        "Летим в мир «Резиновый лес»! Билет: бревно 0/4."
    );
    // За соседями — дорога домой, а за ней снова первый из них.
    assert_eq!(world.turn_course(1), Some(Port::Home));
    assert_eq!(world.turn_course(-1), Some(id("kosmosklon").into()));

    // Сосед уснул: рейса нет, но выбрать его можно.
    let mut asleep = sisters();
    asleep[1].rests = Some(Shut::Asleep);
    turn(&mut world, vec![Crossing::Worlds(asleep)], &[]);
    let hitch = world.launch_hitch().unwrap();
    assert_eq!(
        hitch.words(&world),
        "Мир «Резиновый лес» сейчас спит — рейса пока нет."
    );
    let answer = world.set_course(next);
    assert_eq!(
        answer.words(&world),
        "Летим в мир «Резиновый лес»! Билет: бревно 0/4. Сейчас он спит — рейса пока нет."
    );

    // Билет отдан — порт заправляет котолёт сам, ядро и ночь не нужны.
    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    pay(&mut world);
    let events: Vec<_> = std::mem::take(&mut world.voyage.events);
    assert!(events.contains(&VoyageEvent::Loaded(next)));
    assert_eq!(
        VoyageEvent::Loaded(next).words(&world),
        "Билет в трюме! Котолёт летит в мир «Резиновый лес»: садитесь в кабину — и красная кнопка."
    );
    live(&mut world, 0.1);
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.fuel, rocket.hold), (1., Some(next)));
    assert_eq!(world.board_button().0, "БИЛЕТ В ТРЮМЕ");
    assert_eq!(world.launch_hitch(), None);
    assert!(!world.clock.is_night() && world.phantoms.is_empty());

    // Курс и билет ложатся в файл, а соседей сервер расскажет заново.
    let saved = decode(&encode(&world.save())).unwrap();
    let back = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(back.voyage.rocket.as_ref().unwrap().hold, Some(next));
    assert!(back.sisters.is_empty());
    // А новый гость узнаёт их из снимка.
    let guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!((guest.sisters.len(), guest.digest()), (2, world.digest()));
}

#[test]
fn riders_leave_for_the_next_world_and_their_cats_wait_at_the_hatch() {
    let mut world = murgrad();
    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    pay(&mut world);
    world.pass_turn(0);
    world.bag.slots[3] = Stack::new(Item::BALL, 7);
    world.share_turn();
    board(&mut world, 0);
    let mut said = turn(&mut world, Vec::new(), &[0]);
    assert!(world.voyage.countdown.is_some());
    said.extend(live(&mut world, 12.9));
    assert!(
        has(
            &said,
            "Рейс в мир «Космосклон»! Кто в кабине — летит. 10… 9… 8…"
        ),
        "{said:?}"
    );
    assert_eq!(world.departure_of(0), None);

    // Середина полёта: Мура в пути, а её котик стоит у дверцы. Пушок не летит и звёзд не видит.
    said.extend(live(&mut world, 0.3));
    let flown = Departure {
        to: id("kosmosklon").into(),
        is_paid: true,
        cargo: Vec::new(),
    };
    assert_eq!(world.departure_of(0), Some(&flown));
    assert_eq!(world.departure_of(1), None);
    let seen = [0, 1].map(|who| {
        world.pass_turn(who);
        let seen = (world.is_in_flight(), world.flight_words());
        world.share_turn();
        seen
    });
    assert!(seen[0].0 && !seen[1].0);
    assert_eq!(seen[0].1, "Летим в мир «Космосклон»…");
    let rocket = world.voyage.rocket.clone().unwrap();
    assert_eq!(rocket.hold, None);
    assert_eq!(
        world.diary.pages().count(),
        0,
        "в нарисованном мире писем нет"
    );

    // Её игра уже стучится к соседям, а здесь связь закрыта.
    turn(&mut world, vec![Crossing::Part(MURA)], &[]);
    live(&mut world, 3.2);
    assert!(world.voyage.flight.is_none() && world.players() == 1);
    assert_eq!(
        world.launch_hitch(),
        Some(Hitch::Ticket(id("kosmosklon").into()))
    );

    // Обратно она выходит из того же котолёта, и рюкзак её ждал.
    world.pass_turn(0);
    assert_eq!(world.bag.count_of(Item::BALL), 0, "это рюкзак Пушка");
    world.share_turn();
    let arrival = Arrival {
        from: id("kosmosklon"),
        name: "Космосклон".into(),
        is_paid: false,
    };
    let crossings = vec![join(&world, MURA, "Мура"), Crossing::Arrive(MURA, arrival)];
    let said = turn(&mut world, crossings, &[]);
    assert!(has(&said, "Гость из мира «Космосклон»: Мура!"), "{said:?}");
    world.pass_turn(1);
    assert_eq!(world.bag.count_of(Item::BALL), 7);
    let door = center((rocket.cell.x, rocket.cell.y)).offset(0., -4.);
    assert!(world.hero.position.distance_to(door) < 8.);
    world.share_turn();
    let mut pages = world.chronicle.pages("Пончик", true);
    let story = pages.next().unwrap().1;
    let flights = [
        "Рейс из мира «Космосклон»: Мура",
        "Рейс в мир «Космосклон»: Мура",
    ];
    assert!(
        flights
            .iter()
            .all(|line| story.iter().any(|told| told == line)),
        "{story:?}"
    );
}

/// Трюм: в кабине у каждого котика свой ящик, и груз летит вместе с ним.
#[test]
fn a_hold_carries_what_the_backpack_cannot() {
    let gifts = r#"{"rules": {"starter_extra": [["LAMP", 2]]},"#;
    let mut world = found(&MURGRAD.replacen('{', gifts, 1));
    enter(&mut world, 0);
    world.pass_turn(0);
    let has_hold = |world: &GameWorld| {
        let mut things = world.room().unwrap().things.iter();
        things.any(|thing| thing.kind == Fixture::Hold)
    };
    assert!(!has_hold(&world), "без соседей трюма нет");
    world.share_turn();
    stand(&mut world, 0, 2);
    turn(&mut world, Vec::new(), &[0]);
    turn(&mut world, Vec::new(), &[]);

    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    pay(&mut world);
    enter(&mut world, 0);
    stand(&mut world, 0, 1);
    let give = |world: &mut GameWorld, stack: Stack| {
        world.pass_turn(0);
        world.bag.slots.fill(Stack::EMPTY);
        world.bag.selected = 0;
        world.bag.slots[0] = stack;
        world.share_turn();
    };
    let words = |world: &mut GameWorld| {
        world.pass_turn(0);
        let words = world.room_words().unwrap();
        world.share_turn();
        words
    };
    let press = |world: &mut GameWorld| {
        let said = turn(world, Vec::new(), &[0]);
        turn(world, Vec::new(), &[]);
        said
    };
    give(&mut world, Stack::EMPTY);
    assert_eq!(
        words(&mut world),
        "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E"
    );
    // Подарок новичкам отсюда не вывозят, и из рюкзака он не ушёл.
    give(&mut world, Stack::new(Item::LAMP, 2));
    assert_eq!(
        words(&mut world),
        "Это мир дарит новичкам — отсюда его не вывозят."
    );
    press(&mut world);
    world.pass_turn(0);
    assert_eq!(world.bag.count_of(Item::LAMP), 2);
    world.share_turn();
    assert!(world.voyage.hold_of(MURA).is_empty());
    give(&mut world, Stack::new(Item::RUBBER, 6));
    assert_eq!(
        words(&mut world),
        "[E] — положить в трюм: Резиновый блок ×6"
    );
    let said = press(&mut world);
    let packed = "В трюме: Резиновый блок ×6. Полетишь в другой мир — груз полетит с тобой.";
    assert!(has(&said, packed), "{said:?}");
    for item in [Item::GLASS, Item::COAL, Item::IRON_INGOT] {
        give(&mut world, Stack::new(item, 5));
        press(&mut world);
    }
    give(&mut world, Stack::new(Item::LOG, 8));
    let said = press(&mut world);
    assert!(
        has(
            &said,
            "Трюм полон: 4 стопки. Забери что-нибудь — E с пустой лапой."
        ),
        "{said:?}"
    );
    give(&mut world, Stack::new(Item::RUBBER, 3));
    press(&mut world);
    assert_eq!(
        world.voyage.hold_of(MURA)[0],
        Stack::new(Item::RUBBER, 9),
        "та же вещь докладывается"
    );
    assert!(
        world.voyage.hold_of(PUSHOK).is_empty(),
        "у Пушка свой отсек"
    );

    // Отсек живёт в файле мира, а с пустой лапой всё возвращается в рюкзак.
    let saved = decode(&encode(&world.save())).unwrap();
    let back = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(back.voyage.hold_of(MURA), world.voyage.hold_of(MURA));
    // С подарком в лапе тоже: им бывает занят весь быстрый ряд.
    for held in [Stack::EMPTY, Stack::new(Item::LAMP, 2)] {
        give(&mut world, held);
        assert_eq!(words(&mut world), "[E] — забрать из трюма всё: 4 стопки");
    }
    let said = press(&mut world);
    assert!(has(&said, "Из трюма — всё тебе: 4 стопки."), "{said:?}");
    assert!(world.voyage.hold_of(MURA).is_empty());

    // Летит она — летит и груз, а здесь его больше нет.
    give(&mut world, Stack::new(Item::RUBBER, 6));
    press(&mut world);
    give(&mut world, Stack::EMPTY);
    assert_eq!(
        words(&mut world),
        "[E] — забрать из трюма: Резиновый блок ×6"
    );
    stand(&mut world, 0, 10);
    turn(&mut world, Vec::new(), &[0]);
    live(&mut world, 13.2);
    let cargo = vec![Stack::new(Item::RUBBER, 6)];
    assert_eq!(world.departure_of(0).unwrap().cargo, cargo);
    assert!(world.voyage.hold_of(MURA).is_empty());
    turn(&mut world, vec![Crossing::Part(MURA)], &[]);
    live(&mut world, 3.2);

    // Груз вернулся, пока её не было: отсек ждёт, и о нём скажут, когда она зайдёт.
    let strange = Stack::new(Item::CUSTOM_0, 4);
    let back = Letter {
        from: id("murgrad"),
        title: "Мурград".into(),
        load: Load::Cargo(MURA, [cargo.clone(), vec![strange]].concat()),
    };
    turn(&mut world, vec![Crossing::Letter(back)], &[]);
    let is_cargo = |line: &String| line.contains("трюме");
    assert!(!live(&mut world, 3.).iter().any(is_cargo));
    assert_eq!(world.voyage.hold_of(MURA), cargo, "чужие блоки не берут");
    let crossings = vec![join(&world, MURA, "Мура")];
    let said = turn(&mut world, crossings, &[]);
    assert!(
        !said.iter().any(is_cargo),
        "мира у вошедшего ещё нет, и слова пропали бы"
    );
    let news = "В трюме котолёта твой груз: 1 стопка. Зайди в кабину — E у ящика «Трюм».";
    let said = live(&mut world, 2.1);
    let told = said.iter().filter(|line| *line == news).count();
    assert_eq!(told, 1, "{said:?}");
    assert!(
        !live(&mut world, 3.).iter().any(is_cargo),
        "второй раз не говорят"
    );
}

/// Домой — каждый к себе: билета не берут, а чужой билет в трюме и котолёт ждут остальных.
#[test]
fn a_rocket_takes_everyone_to_his_own_home() {
    let mut world = murgrad();
    assert!(
        !world.can_fly(Port::Home),
        "без соседей котолёт кружит над планетой"
    );
    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    pay(&mut world);
    let paid = world.voyage.rocket.as_ref().unwrap().hold;
    assert_eq!(paid, Some(id("kosmosklon").into()));

    let answer = world.set_course(Port::Home);
    assert_eq!(
        answer.words(&world),
        "Летим домой, каждый к себе! Билет не нужен."
    );
    assert_eq!(world.course_words()[0], "Домой");
    assert_eq!(world.board_button().0, "БИЛЕТ НЕ НУЖЕН");
    assert!(world.voyage.cargo.is_empty() && world.launch_hitch().is_none());
    let saved = decode(&encode(&world.save())).unwrap();
    let back = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(back.voyage.rocket.unwrap().hold, paid);

    enter(&mut world, 1);
    board(&mut world, 0);
    let mut said = turn(&mut world, Vec::new(), &[0]);
    said.extend(live(&mut world, 13.2));
    assert!(
        has(&said, "Рейс домой! Кто в кабине — летит. 10… 9… 8…"),
        "{said:?}"
    );
    for who in 0..2 {
        let flown = world.departure_of(who).expect("оба в пути");
        assert_eq!((flown.to, flown.is_paid), (Port::Home, false));
    }
    world.pass_turn(0);
    assert_eq!(world.flight_words(), "Летим домой…");
    world.share_turn();

    // Мура дома, а Пушок почему-то остался: котолёт сел, и он снова тут.
    turn(&mut world, vec![Crossing::Part(MURA)], &[]);
    live(&mut world, 3.2);
    assert!(world.voyage.flight.is_none() && world.departure_of(0).is_none());
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!(rocket.hold, paid, "билет ждёт того, кто полетит к соседям");
    world.set_course(id("kosmosklon"));
    assert_eq!(world.launch_hitch(), None);
}

#[test]
fn a_rocket_turns_back_when_the_next_world_fills_up() {
    let mut world = murgrad();
    turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    pay(&mut world);
    board(&mut world, 0);
    turn(&mut world, Vec::new(), &[0]);
    let mut full = sisters();
    full[0].players = 8;
    turn(&mut world, vec![Crossing::Worlds(full)], &[]);
    let said = live(&mut world, 16.5);
    let words = "Мир «Космосклон» сейчас полон — котолёт вернулся. Билет остался в трюме.";
    assert!(has(&said, words), "{said:?}");
    assert!(world.voyage.flight.is_none() && world.is_aboard(0));
    assert_eq!(world.departure_of(0), None);
    let hold = world.voyage.rocket.as_ref().unwrap().hold;
    assert_eq!(hold, Some(id("kosmosklon").into()));
}

/// Мир без порта: котолёт прилетает вместе с гостем и ждёт обратного рейса, раз тот оплачен.
#[test]
fn a_rocket_lands_with_its_guest_where_there_is_no_port() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Mode::Text);
    let known = turn(&mut world, vec![Crossing::Worlds(sisters())], &[]);
    assert!(known.is_empty());
    let from = id("rubber_forest");
    let arrival = Arrival {
        from,
        name: "Резиновый лес".into(),
        is_paid: true,
    };
    let crossings = vec![join(&world, MURA, "Мура"), Crossing::Arrive(MURA, arrival)];
    turn(&mut world, crossings, &[]);
    let rocket = world.voyage.rocket.clone().expect("котолёт сел");
    assert_eq!((rocket.fuel, rocket.hold), (1., Some(Port::World(from))));
    let camp = world.land.camp;
    assert!((14..=60).contains(&(rocket.cell.x - camp.x).abs()));
    assert!(world.is_loaded() && !world.is_port());

    // Обратный рейс уже оплачен, и нового «обратно» он не даёт. А котолёт улетает насовсем. Мир без соседа, поэтому
    // здесь живёт история, и в окно залетает первое письмо: до других краёв отсюда не добраться.
    board(&mut world, 0);
    turn(&mut world, Vec::new(), &[0]);
    let said = live(&mut world, 13.2);
    let letters = said.iter().filter(|line| line.contains("залетело письмо"));
    assert_eq!(letters.count(), 1, "{said:?}");
    assert!(world.diary.is_whole(0) && !world.diary.is_whole(1));
    // За следующим письмом страница истории зовёт к ним же.
    let page = world.story_page();
    let act = page.iter().find(|act| act.count == Some((1, 7))).unwrap();
    assert_eq!(act.title, "Письма Первой семёрки");
    assert_eq!(act.todos[0].text, "Слетай на котолёте к соседям");
    let flown = Departure {
        to: from.into(),
        is_paid: false,
        cargo: Vec::new(),
    };
    assert_eq!(world.departure_of(0), Some(&flown));
    assert!(world.voyage.rocket.is_none());
}

#[test]
fn a_world_goes_by_a_plain_name() {
    for name in ["murgrad", "rubber_forest", "Mir-7"] {
        assert_eq!(id(name).as_str(), name);
    }
    for name in ["", "мурград", "a b", "../murgrad", &"a".repeat(33)] {
        assert_eq!(WorldId::named(name), None, "{name}");
    }
    assert_eq!(Port::from(id("murgrad")).id(), "@murgrad");
}
