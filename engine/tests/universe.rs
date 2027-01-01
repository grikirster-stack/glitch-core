//! Вселенная: котолёт увозит котика из края в край вместе с рюкзаком, а остальные играют где играли
//! (engine/src/world/voyage/universe.rs). Котиков между краями носит сервер, здесь его работу делает тест.
use mur_glitch_core::{
    afar::Name,
    body::center,
    catalog::{Item, Machine, Tile},
    chat::Mode,
    echo::song::{Shape, SCALE},
    inventory::Stack,
    lore::{Page, PARTS},
    night::{Pending, Shadow},
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Command, Common, Crossing, GameWorld, Input, KnockStage, Park, Player, Port, Purse, Slot,
        Turn, STEP,
    },
    worldgen::Cell,
};

#[path = "universe/cradle.rs"]
mod cradle;
#[path = "universe/farms.rs"]
mod farms;
#[path = "universe/stars.rs"]
mod stars;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURA: i64 = 11;
const PUSHOK: i64 = 12;
const NOW: i64 = 1_800_000_000;
const SNOW: Biome = Biome::Snow;
const HOME: Port = Port::Land(Biome::Meadow);

fn join(world: &GameWorld, uid: i64, nick: &str) -> Crossing {
    let mut guest = world.guest();
    (guest.uid, guest.sower.nick) = (uid, nick.into());
    guest.purse = Purse {
        fish: Some(10),
        ..Purse::default()
    };
    Crossing::Join(guest.into())
}

/// Сыграть ход, как его присылает сервер. В ответе — что услышал каждый, по местам.
fn turn(world: &mut GameWorld, crossings: Vec<Crossing>, touches: &[usize]) -> Vec<Vec<String>> {
    let input = |who| Input {
        touch: touches.contains(&who),
        ..Input::default()
    };
    world.take_turn(&Turn {
        unix: NOW,
        crossings,
        inputs: (0..4).map(input).collect(),
        deeds: Vec::new(),
    });
    let events = std::mem::take(&mut world.voyage.events).into_iter();
    let events: Vec<String> = events.map(|event| event.words(world)).collect();
    let said = (0..world.players()).map(|who| {
        world.pass_turn(who);
        [&events[..], &world.said].concat()
    });
    let said = said.collect();
    world.share_turn();
    said
}

fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let turns = (seconds / STEP).round() as usize;
    (0..turns)
        .flat_map(|_| turn(world, Vec::new(), &[]).concat())
        .collect()
}

fn as_cat<T>(world: &mut GameWorld, uid: i64, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(world.seat_of(uid).expect("котик здесь"));
    let done = act(world);
    world.share_turn();
    done
}

/// Мурград вселенной, в нём двое.
fn town() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.unix = NOW;
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Mode::Text);
    world.join_universe();
    let guests = vec![join(&world, MURA, "Мура"), join(&world, PUSHOK, "Пушок")];
    turn(&mut world, guests, &[]);
    world
}

/// То же, а во дворе готовый котолёт: бак полон, в трюме груз для Снега.
fn launchpad() -> GameWorld {
    let mut world = town();
    load(&mut world, SNOW);
    world
}

/// Построить котолёт для этого рейса и заправить его.
fn load(world: &mut GameWorld, to: impl Into<Port>) {
    let home = world.land.camp.x - 60;
    let floor = i32::from(world.land.surface[home as usize]);
    for x in home - 20..=home + 20 {
        for y in 0..floor {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, floor, Tile::STEEL.0);
    }
    let ground = |x| Cell { x, y: floor - 1 };
    if world.voyage.board.is_none() {
        world.build(Machine::Storage, ground(home)).unwrap();
        world.build(Machine::Chest, ground(home + 1)).unwrap();
    }
    let _ = world.set_course(to);
    live(world, 0.3);
    let chest = world.building_at(ground(home + 1)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, line) in slots.iter_mut().zip(&world.voyage.cargo) {
        *slot = Stack::new(line.item, line.need);
    }
    assert_eq!(world.build_rocket(), None);
    live(world, 4.1);
    world.voyage.rocket.as_mut().unwrap().fuel = 1.;
}

/// Сесть в кабину котолёта.
fn enter(world: &mut GameWorld, uid: i64) {
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    as_cat(world, uid, |world| {
        world.hero.teleport(center((pad.x, pad.y)));
    });
    let who = world.seat_of(uid).unwrap();
    turn(world, Vec::new(), &[who]);
    turn(world, Vec::new(), &[]);
}

/// Нажать красную кнопку и ждать, пока котолёт не окажется в пути.
fn launch(world: &mut GameWorld, uid: i64) -> Vec<String> {
    enter(world, uid);
    let who = world.seat_of(uid).unwrap();
    as_cat(world, uid, |world| {
        let corner = world.room().expect("котик в кабине").corner;
        world.hero.position = corner.offset(168., -11.);
    });
    let mut said = turn(world, Vec::new(), &[who]).concat();
    said.extend(live(world, 13.1));
    said
}

fn bag(world: &mut GameWorld, uid: i64, item: Item) -> u32 {
    as_cat(world, uid, |world| world.bag.count_of(item))
}

/// Последний котик улетел из края, где в вентиляции уже гудело. Следующий слышит этот гул, и тень выходит как всегда. А
/// раньше на первом же шаге падал весь сервер.
#[test]
fn a_vent_that_hummed_for_nobody_waits_for_the_next_cat() {
    let mut town = town();
    let gone = vec![Crossing::Part(MURA), Crossing::Part(PUSHOK)];
    turn(&mut town, gone, &[]);
    town.clock.time = 0.85;
    let vent = town.land.vents[0];
    town.night.pending.push(Pending {
        cell: vent,
        kind: Shadow::Echo,
        seconds: 1.,
        raid: false,
    });
    let guests = vec![join(&town, 13, "Клёпа")];
    turn(&mut town, guests, &[]);
    let hears = |town: &mut GameWorld| {
        let hums = as_cat(town, 13, |world| world.ear.hums());
        let at = center((vent.x, vent.y));
        hums.iter().filter(|hum| hum.at == at).count()
    };
    assert_eq!(hears(&mut town), 1);
    live(&mut town, 2.);
    assert_eq!(hears(&mut town), 0, "тень вышла");
}

#[test]
fn a_rider_takes_everything_along_and_leaves_no_second_backpack() {
    let mut home = launchpad();
    assert!(home.takes_riders() && !home.laps() && !home.is_alone());
    assert!(home.can_fly(SNOW) && !home.can_fly(Biome::Mushroom));
    as_cat(&mut home, MURA, |world| {
        world.bag.slots[3] = Stack::new(Item::BALL, 7);
        world.hero.hp = 41.;
        // Стопка у неё под курсором: окно рюкзака открыто.
        let slot = Slot::Bag(3);
        world.fulfil(Command::Click {
            slot,
            second: false,
        });
        assert_eq!(world.hand.count, 7);
    });
    let said = launch(&mut home, MURA);
    let start = "Рейс в «Снег»! Кто в кабине — летит. 10… 9… 8…";
    assert!(said.iter().any(|line| line == start), "{said:?}");

    // Середина полёта: Мура уже в пути, Пушок звёзд не видит, а котолёт улетел с ней.
    let (to, traveler) = home.traveler(MURA).expect("она летит");
    assert_eq!((to, traveler.uid, traveler.from), (SNOW.into(), MURA, HOME));
    let hp = as_cat(&mut home, MURA, |world| world.hero.hp);
    assert!(home.traveler(PUSHOK).is_none() && home.voyage.rocket.is_none());
    assert!(!as_cat(&mut home, PUSHOK, |world| world.is_in_flight()));
    // Обратно этот котолёт не прилетит, и карточка Пушка его не ждёт, а Мурина — ждёт посадки.
    let card = |world: &mut GameWorld| world.now(false).map(|card| card.text);
    let flies = "Котолёт в полёте";
    assert_eq!(as_cat(&mut home, MURA, card).as_deref(), Some(flies));
    assert_ne!(as_cat(&mut home, PUSHOK, card).as_deref(), Some(flies));
    let day = home.clock;
    turn(&mut home, vec![Crossing::Part(MURA)], &[]);
    let said = live(&mut home, 3.2);
    assert!(home.voyage.flight.is_none() && home.players() == 1);
    assert!(
        !said.iter().any(|line| line.contains("Посадка")),
        "{said:?}"
    );

    // Дома помнят, как её зовут и куда она делась, а рюкзака там нет.
    let file = home.save();
    let players = file.get("players").unwrap().as_dictionary().unwrap();
    let entry = players.0.iter().find(|(uid, _)| uid.as_int() == Some(MURA));
    let entry = &entry.unwrap().1;
    assert_eq!(
        (entry.text("nick", ""), entry.text("flown", "")),
        ("Мура", "snow")
    );
    assert!(entry.get("state").is_none() && entry.get("away").is_some());
    assert!(home.residents().is_empty());

    // В Снегу ещё не были: край построен, и время в нём то же.
    let mut snow = home.open_land(SNOW, None).unwrap();
    assert_eq!((snow.home, snow.land.biome), (home.home, SNOW));
    assert_eq!(snow.land.seed, SNOW.seed(home.home));
    assert!(snow.is_served() && snow.is_universe && snow.players() == 1);
    assert_eq!((snow.clock.day, snow.unix), (day.day, NOW));
    let guests = vec![join(&snow, 13, "Клёпа")];
    turn(&mut snow, guests, &[]);
    let said = turn(
        &mut snow,
        vec![Crossing::Land(traveler.clone().into())],
        &[],
    );
    // Почту у лагеря видят обе, а о том, что летит Мура, говорят только Клёпе.
    let greets = |lines: &Vec<String>| {
        let arrival = "Мура прилетает из края «Мурград»!";
        lines.iter().any(|line| line == arrival)
    };
    assert!(greets(&said[0]) && !greets(&said[1]), "{said:?}");
    assert_eq!(bag(&mut snow, MURA, Item::BALL), 7);
    let rocket = snow.voyage.rocket.clone().expect("котолёт сел у лагеря");
    assert_eq!((rocket.fuel, rocket.hold), (0., None));
    let door = center((rocket.cell.x, rocket.cell.y)).offset(0., -4.);
    as_cat(&mut snow, MURA, |world| {
        assert!(world.hero.position.distance_to(door) < 8.);
        assert!((hp..hp + 1.).contains(&world.hero.hp) && world.hero.invuln > 2.);
        assert_eq!(
            (world.sower.nick.as_str(), world.purse.fish),
            ("Мура", Some(10))
        );
        assert!(world.flown.is_none() && !world.is_in_flight());
    });
    // Второй раз того же котика не впустят.
    turn(&mut snow, vec![Crossing::Land(traveler.into())], &[]);
    assert_eq!(snow.players(), 2);

    // Назад — в тот же дом: двор её ждал, а рюкзак летит с ней.
    load(&mut snow, Biome::Meadow);
    launch(&mut snow, MURA);
    let (to, traveler) = snow.traveler(MURA).unwrap();
    assert_eq!(to, HOME);
    turn(&mut snow, vec![Crossing::Part(MURA)], &[]);
    turn(&mut home, vec![Crossing::Land(traveler.into())], &[]);
    assert_eq!(bag(&mut home, MURA, Item::BALL), 7);
    let file = home.save();
    let entry = file.get("players").unwrap().as_dictionary().unwrap();
    let entry = entry.0.iter().find(|(uid, _)| uid.as_int() == Some(MURA));
    let entry = &entry.unwrap().1;
    assert!(entry.get("flown").is_none() && entry.get("state").is_some());
}

/// Файл у вселенной один, и он такой же, как у одиночной игры: дом, а в нём остальные края.
#[test]
fn all_lands_lie_in_one_file() {
    let mut home = launchpad();
    as_cat(&mut home, MURA, |world| {
        world.bag.slots[3] = Stack::new(Item::BALL, 7);
    });
    launch(&mut home, MURA);
    let (_, traveler) = home.traveler(MURA).unwrap();
    let mut snow = home.open_land(SNOW, None).unwrap();
    turn(&mut home, vec![Crossing::Part(MURA)], &[]);
    turn(&mut snow, vec![Crossing::Land(traveler.into())], &[]);
    snow.set_tile(200, 5, Tile::STEEL.0);

    let mut tree = home.save();
    let park = |id: &str, world: &GameWorld| Park {
        id: id.into(),
        file: encode(&world.save()),
        left: NOW,
    };
    let star = Park {
        id: "star/3".into(),
        ..park("snow", &snow)
    };
    Park::stow([park("snow", &snow), star], &mut tree);
    let mut back = GameWorld::open(decode(&encode(&tree)).unwrap(), PLAYER).unwrap();
    let parks = back.take_parks();
    assert!(back.rest.get("parks").is_none() && back.rest.get("parked").is_none());
    let places: Vec<_> = parks.iter().map(|park| (park.port(), park.left)).collect();
    let star = Name::numbered(3).map(Port::Star);
    assert_eq!(places, [(Some(SNOW.into()), NOW), (star, NOW)]);

    back.unix = NOW + 60;
    back.open_to_guests(Mode::Text);
    back.join_universe();
    let mut land = back.open_land(SNOW, Some(&parks[0].file)).unwrap();
    assert_eq!(land.cells.tile(200, 5), Tile::STEEL.0);
    assert_eq!(
        (land.residents(), back.residents()),
        (vec![MURA], vec![PUSHOK])
    );
    let guests = vec![join(&land, MURA, "Мура")];
    turn(&mut land, guests, &[]);
    assert_eq!(bag(&mut land, MURA, Item::BALL), 7);

    // Файл другой игры и испорченный файл краем не станут.
    let other = GameWorld::new(5, SNOW, PLAYER);
    assert!(back.open_land(SNOW, Some(&encode(&other.save()))).is_err());
    assert!(back.open_land(SNOW, Some(b"MGRW")).is_err());

    // Этот дом открыли обычным сервером: до Снега отсюда не добраться, и Мура начинает заново.
    let mut plain = GameWorld::open(decode(&encode(&tree)).unwrap(), PLAYER).unwrap();
    plain.open_to_guests(Mode::Text);
    let guests = vec![join(&plain, MURA, "Мура")];
    turn(&mut plain, guests, &[]);
    assert_eq!(bag(&mut plain, MURA, Item::BALL), 0);
    assert!(as_cat(&mut plain, MURA, |world| {
        world.bag.slots.iter().any(|slot| !slot.is_empty())
    }));
}

/// Играли дома, и друг летал вместе с хозяином: прежний край помнит его рюкзак. Верят записи поновее.
#[test]
fn an_old_backpack_in_another_land_is_forgotten() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.unix = NOW;
    world.open_to_guests(Mode::Text);
    let guests = vec![join(&world, MURA, "Мура")];
    turn(&mut world, guests, &[]);
    as_cat(&mut world, MURA, |world| {
        world.bag.slots[3] = Stack::new(Item::BALL, 7);
    });
    turn(&mut world, vec![Crossing::Part(MURA)], &[]);
    assert_eq!(world.residents(), [MURA]);
    world.forget_twin(MURA, SNOW.into());
    assert!(world.residents().is_empty());
    let guests = vec![join(&world, MURA, "Мура")];
    turn(&mut world, guests, &[]);
    assert_eq!(bag(&mut world, MURA, Item::BALL), 0);
}

/// Письма ждут по краям, как в своей игре: страница истории зовёт в Снег, а там — к терминалу.
#[test]
fn the_story_calls_into_the_next_land() {
    let letters = |world: &GameWorld| {
        let mut acts = world.story_page().into_iter();
        let act = acts.find(|act| act.title == "Письма Первой семёрки");
        act.map(|mut act| act.todos.remove(0).text)
    };
    let mut home = launchpad();
    assert_eq!(letters(&home), None, "внизу ещё не стучали");
    home.knock.stage = KnockStage::Done;
    assert_eq!(letters(&home).unwrap(), "Лети в край «Снег»");
    launch(&mut home, MURA);
    let (_, traveler) = home.traveler(MURA).unwrap();
    let mut snow = home.open_land(SNOW, None).unwrap();
    turn(&mut snow, vec![Crossing::Land(traveler.into())], &[]);
    assert_eq!(letters(&snow).unwrap(), "Прочитай терминал · 0 из 3");
}

fn page(land: u8, part: u8) -> Page {
    Page::Letter { land, part }
}

/// История у вселенной одна: что прочли и назвали в одном краю, знают и в остальных.
#[test]
fn lands_share_letters_names_and_plans() {
    let mut home = launchpad();
    let mut snow = home.open_land(SNOW, None).unwrap();
    assert!(!snow.common().lacks(&home.common()));
    let guests = vec![join(&snow, 13, "Клёпа")];
    turn(&mut snow, guests, &[]);

    // В Снегу сложили письмо, а дома дали имя роще и озеру.
    let letter: Vec<i64> = (0..PARTS).map(|part| page(0, part).number()).collect();
    let mut file = snow.save();
    file.get_mut("tech").unwrap().set(
        "read_chapters",
        mur_glitch_core::godot::Variant::from_iter(letter),
    );
    let mut read = GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();
    read.open_to_guests(Mode::Text);
    read.join_universe();
    let found = read.common();
    let song = &mut home.echo.song;
    (song.fallen, song.awake) = (true, true);
    (song.color, song.beats) = (1, 2);
    song.remember(Shape::Lake);
    assert!(song.learn(Shape::Lake, SCALE[1], &[SCALE[1], 1]));
    (home.rainbow.sends, home.rainbow.heard) = (2, 0b101);

    let mut all = Common::default();
    all.absorb(&home.common());
    all.absorb(&found);
    assert!(home.common().lacks(&all) && snow.common().lacks(&all));
    let said = turn(&mut home, vec![Crossing::Common(all.clone().into())], &[]);
    let folded = "Письмо Комета — сложено! Прочитай в журнале (J)";
    for said in &said {
        let told = said.iter().filter(|line| line.contains("сложено!"));
        assert_eq!(told.count(), 1, "{folded}: {said:?}");
        assert!(!said.iter().any(|line| line.contains("залетело")));
    }
    turn(&mut snow, vec![Crossing::Common(all.clone().into())], &[]);
    assert!(home.diary.is_whole(0) && snow.diary.is_whole(0));
    assert_eq!(snow.echo.song, home.echo.song);
    assert_eq!((snow.rainbow.sends, snow.rainbow.heard), (2, 0b101));
    assert!(snow.rainbow.sent);
    assert!(!home.common().lacks(&all) && !snow.common().lacks(&all));

    // Своё, поновее, чужое старое не отнимет.
    home.echo.song.remember(Shape::Cottage);
    let song = &mut home.echo.song;
    assert!(song.learn(Shape::Cottage, SCALE[2], &[SCALE[2], 1]));
    let ours = home.echo.song.clone();
    home.share_common(&all);
    assert_eq!(home.echo.song, ours);
}
