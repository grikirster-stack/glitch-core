//! Страница «Мир» и скелет мурозавра глазами игрока. Слово в слово их сверяет
//! examples/verify_chronicle.rs.
use mur_glitch_core::{
    body::center,
    catalog::balance::MURO_FISH,
    godot::Variant,
    math::Vec2,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Chronicle, GameWorld, Player, Purse, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const NICK: &str = "Мурзик";

fn pages(chronicle: &Chronicle) -> Vec<(String, Vec<String>)> {
    chronicle.pages("", true).collect()
}

fn reopen(world: &GameWorld) -> GameWorld {
    GameWorld::open(decode(&encode(&world.save())).unwrap(), PLAYER).unwrap()
}

#[test]
fn shifts_with_news_share_a_page_and_a_quiet_one_starts_anew() {
    let mut chronicle = Chronicle::default();
    let mut live = |days: std::ops::RangeInclusive<i64>| {
        for day in days {
            chronicle.note(day, ["raid", "", ""], 1);
            chronicle.note(day, ["speed", NICK, ""], 40 + day);
            chronicle.close(day);
        }
    };
    // Двенадцать смен на страницу, на тринадцатой начинается следующая.
    live(2..=14);
    // Пятнадцатая прошла тихо.
    live(16..=17);
    let page = |days: &str, raids: i64, speed: i64| {
        let events = [
            format!("Отбито налётов теней: {raids}"),
            format!("Рекорд скорости: {speed} км/ч — {NICK}"),
        ];
        (days.to_owned(), events.to_vec())
    };
    assert_eq!(
        pages(&chronicle),
        [
            page("Дни 16–17", 2, 57),
            page("День 14", 1, 54),
            page("Дни 2–13", 12, 53)
        ]
    );
}

#[test]
fn a_page_keeps_the_best_record_and_ten_events() {
    let mut chronicle = Chronicle::default();
    for jump in [9, 14, 11] {
        chronicle.note(1, ["jump", NICK, ""], jump);
    }
    assert_eq!(
        pages(&chronicle)[0].1,
        [format!("Рекорд прыжка: 14 м — {NICK}")]
    );
    for kitten in 0..20 {
        chronicle.note(1, ["kitten", "", &format!("№{kitten}")], 1);
    }
    assert_eq!(pages(&chronicle)[0].1.len(), 10);
    // Такой бурный день остаётся отдельной страницей, а всего мир помнит сорок.
    chronicle.close(1);
    for day in 2..=60 {
        for news in ["brew", "muro", "knock", "hit"] {
            chronicle.note(day, [news, "", ""], 1);
        }
        chronicle.close(day);
    }
    let pages = pages(&chronicle);
    assert_eq!(pages.len(), 40);
    assert_eq!(pages[0].0, "День 60");
    assert_eq!(pages[39].0, "День 21");
}

#[test]
fn the_page_tells_what_the_neighbour_did() {
    let day = |day: i64, fixed: i64| {
        let mut page = Variant::Nil;
        let mut work = Variant::Nil;
        work.set("fix", fixed);
        page.set("a", day);
        page.set("b", day);
        page.set("who", Variant::Array(Vec::new()));
        page.set("n", work);
        page.set("ev", Variant::Array(Vec::new()));
        page
    };
    let mut file = Variant::Nil;
    file.set("list", Variant::Array(vec![day(4, 3), day(5, 6)]));
    let mut chronicle = Chronicle::read(Some(&file));
    for _ in 0..2 {
        chronicle.note(5, ["lib", "Мельница", ""], 1);
    }
    chronicle.close(5);
    let told = [
        "Сосед — поставлено блоков: 9",
        "Новая постройка: «Мельница»",
    ];
    assert_eq!(
        pages(&chronicle),
        [("Дни 4–5".to_owned(), told.map(String::from).to_vec())]
    );
    let saved = chronicle.save();
    let page = &saved.list("list")[0];
    assert_eq!(page.get("n").unwrap().int("fix", 0), 9);
    let built = page.list("ev")[0].as_array().unwrap();
    assert_eq!(built[3].as_int(), Some(1), "постройку записали один раз");
}

#[test]
fn dawn_turns_the_page_and_the_file_keeps_it() {
    let mut world = GameWorld::new(12345, Biome::Meadow, PLAYER);
    world.clock.day = 6;
    for _ in 0..2 {
        world.chronicle.note(world.clock.day, ["raid", "", ""], 1);
        // Вот-вот рассветёт.
        world.clock.time = 0.0399;
        let day = world.clock.day;
        while world.clock.day == day {
            world.step();
        }
    }
    let raids = vec!["Отбито налётов теней: 2".to_owned()];
    assert_eq!(pages(&world.chronicle), [("Дни 6–7".to_owned(), raids)]);
    assert_eq!(reopen(&world).chronicle, world.chronicle);
}

#[test]
fn the_card_names_the_world_and_the_number_only_if_it_can_be_built_again() {
    let words = |world: &GameWorld| -> Vec<String> {
        let card = world.world_card().into_iter();
        card.map(|(_, words)| words).collect()
    };
    let number = "Номер мира: 12345. Назови его другу — у него будет такой же мир.";
    let mut world = GameWorld::new(12345, Biome::Meadow, PLAYER);
    world.clock.day = 3;
    assert_eq!(words(&world)[..3], ["Мир «Мурград»", "День 3", number]);
    world.title = "Дом у озера".into();
    assert_eq!(words(&world)[0], "Мир «Дом у озера»");

    for (shop, name) in [
        (
            GameWorld::new_workshop(12345, Biome::Snow, PLAYER, 2),
            "Мир «Мастерская 2»",
        ),
        (
            GameWorld::new_flat_workshop(12345, Biome::Snow, PLAYER, 2),
            "Мир «Ровная площадка»",
        ),
    ] {
        assert_eq!(words(&shop)[0], name);
        let map = shop.play_map(PLAYER).unwrap();
        for world in [&shop, &map] {
            assert!(!words(world).iter().any(|row| row.starts_with("Номер")));
        }
    }
}

#[test]
fn the_skeleton_is_found_once() {
    let mut world = GameWorld::new(12345, Biome::Bones, PLAYER);
    world.sower.nick = NICK.into();
    let purse = Purse {
        fish: Some(5),
        ..Purse::default()
    };
    world.take_purse(purse, 77);
    let cave = world.land.murosaur.unwrap().cave;
    let floor = cave.y + cave.h - 1;
    let visit = |world: &mut GameWorld, x: i32| {
        world.hero.position = center((x, floor));
        world.hero.velocity = Vec2::default();
        let (mut said, mut rockets, mut fanfares) = (Vec::new(), 0, 0);
        for _ in 0..(0.5 / STEP) as usize {
            world.step();
            said.extend(
                world
                    .said
                    .iter()
                    .filter(|words| words.contains("мурозавр"))
                    .cloned(),
            );
            rockets += world.fireworks.len();
            let cues = world.ear.cues.iter();
            fanfares += cues.filter(|cue| cue.sound == Sound::Fanfare).count();
        }
        (said.len(), rockets, fanfares)
    };
    assert_eq!(
        visit(&mut world, cave.x - 3),
        (0, 0, 0),
        "до пещеры ещё идти"
    );
    assert_eq!(visit(&mut world, cave.x + 4), (1, 3, 1));
    assert_eq!(world.purse.fish, Some(5 + i64::from(MURO_FISH)));
    let found = [format!("Найден скелет мурозавра — {NICK}")];
    assert_eq!(pages(&world.chronicle)[0].1, found);

    // Второй раз пещера уже знакома, и запись мира это помнит.
    assert_eq!(visit(&mut world, cave.x + 9), (0, 0, 0));
    let mut again = reopen(&world);
    assert_eq!(visit(&mut again, cave.x + 9), (0, 0, 0));
    assert_eq!(pages(&again.chronicle).len(), 1);

    let mut shop = GameWorld::new_workshop(12345, Biome::Bones, PLAYER, 1);
    assert_eq!(
        visit(&mut shop, cave.x + 4),
        (0, 0, 0),
        "в мастерской не ищут"
    );
}
