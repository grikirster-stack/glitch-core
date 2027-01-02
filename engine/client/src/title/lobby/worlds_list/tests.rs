use super::*;
use crate::{
    scene::Trip,
    title::lobby::{Lobby, Plea, Spot},
    update::{channel, Updates},
    App, Device,
};
use mur_glitch_core::world::{Greets, Input, WorldId};
use mur_glitch_net::{
    ether::{Air, Ether},
    About, Host,
};

#[test]
fn paper_cards_have_all_their_dots_and_no_old_server_address() {
    let cards = Worlds::open(None, Vec::new()).cards;
    assert_eq!(cards.len(), 4);
    for card in cards {
        assert!(matches!(card.route, Route::Postcard) && card.status(Lang::default()).2.is_none());
        for row in &card.print.unwrap().rows {
            assert_eq!(row.len(), 32);
            assert!(row
                .bytes()
                .all(|c| matches!(c, b'.' | b'1'..=b'9' | b'a'..=b'f')));
        }
    }
}

#[test]
fn configured_cards_use_server_ports_and_do_not_guess_on_errors() {
    let list = r#"{"format":"glitch-servers/1","worlds":[{"id":"murgrad","addr":"127.0.0.1"},{"id":"nova","title":"Новая","addr":"nova.test:1234"}]}"#;
    let cards = parse(list).unwrap();
    assert_eq!(cards.len(), 2);
    assert_eq!(cards[0].name(Lang::default()), "Мурград");
    assert!(cards[0].print.is_some());
    let place = |i: usize| match &cards[i].route {
        Route::Listed { place, .. } => place.clone(),
        _ => panic!("у мира из файла должен быть адрес"),
    };
    assert_eq!(place(0), Place::At("127.0.0.1:24642".parse().unwrap()));
    assert_eq!(place(1), Place::Name("nova.test".into(), 1234));
    for bad in [
        list.replace("/1", "/2"),
        list.replace("nova\"", "murgrad\""),
        list.replace(":1234", ":0"),
        String::from("{}"),
    ] {
        assert!(parse(&bad).is_err());
    }
}

/// Файл канала назвал Мурград и новый мир: у них есть адрес, а остальные три ещё в старой версии.
#[test]
fn the_channel_says_which_of_our_worlds_have_moved() {
    let mut trip = Trip::new("our-worlds", Device::Keys);
    trip.app.updates = Updates::of("0.94.0", "windows");
    let folder = trip.app.worlds.clone();
    let tell = |app: &mut App, worlds: Option<&str>| {
        let news = channel("0.94.0").replacen('{', &format!("{{{}", worlds.unwrap_or_default()), 1);
        app.web_answered(Some(news.as_bytes()));
        let cards = Worlds::open(Some(&folder), Vec::new()).cards;
        let place = |card: &Card| match &card.route {
            Route::Listed { place, .. } => Some(place.clone()),
            _ => None,
        };
        let name = |card: &Card| card.name(Lang::default()).to_owned();
        cards
            .iter()
            .map(|card| (name(card), place(card)))
            .collect::<Vec<_>>()
    };
    let way = |port| Some(Place::At(SocketAddr::from(([127, 0, 0, 1], port))));
    let old = |name: &str| (name.to_owned(), None);
    let paper = ["Мурград", "Космосклон", "Резиновый лес", "Заводной двор"];
    let nobody: Vec<_> = paper.into_iter().map(old).collect();
    assert_eq!(tell(&mut trip.app, None), nobody);

    // Без адреса, без названия и второй раз тот же мир — такие записи пропускаем, остальные остаются.
    let list = r#""worlds": [{"id": "kosmosklon"}, {"id": "nova", "title": "Нова", "addr": "127.0.0.1:7"},
        {"id": "murgrad", "addr": "127.0.0.1:5"}, {"id": "luna", "addr": "127.0.0.1:8"}, 7,
        {"id": "murgrad", "addr": "127.0.0.1:6"}], "#;
    let mut moved = nobody.clone();
    moved[0].1 = way(5);
    moved.push(("Нова".into(), way(7)));
    assert_eq!(tell(&mut trip.app, Some(list)), moved);

    // Сети нет или ответил кто-то другой: миры помним с прошлого раза.
    for body in [None, Some(&b"<html>"[..])] {
        trip.app.web_answered(body);
        assert_eq!(Worlds::open(Some(&folder), Vec::new()).cards.len(), 5);
    }
    // Список взрослого главнее, а убрал он его — снова наши.
    let own = folder.join(LIST);
    let mine = r#"{"format":"glitch-servers/1","worlds":[{"id":"home","title":"Дом","addr":"127.0.0.1"}]}"#;
    fs::write(&own, mine).unwrap();
    assert_eq!(Worlds::open(Some(&folder), Vec::new()).cards.len(), 1);
    fs::remove_file(own).unwrap();
    // Мир вернулся на Godot — и карточка говорит об этом, как раньше.
    assert_eq!(tell(&mut trip.app, None), nobody);
}

/// Имя не нашлось. Адрес нашего мира игрок не набирал — и проверять его не зовём, а в своём списке взрослому это поможет.
#[test]
fn only_an_address_someone_typed_is_worth_checking() {
    let trip = Trip::new("no-such-name", Device::Keys);
    let folder = trip.app.worlds.clone();
    fs::create_dir_all(&folder).unwrap();
    let list = r#"{"format":"glitch-servers/1","worlds":[{"id":"murgrad","addr":"127.0.0.1:5"}]}"#;
    let say = |file: &str| {
        fs::write(folder.join(file), list).unwrap();
        let mut worlds = Worlds::open(Some(&folder), Vec::new());
        let card = &mut worlds.cards[0];
        // Адрес, по которому игра не ходит, даёт тот же ответ, что и имя, которого нет.
        let place = Place::At("[::1]:5".parse().unwrap());
        let Route::Listed { probe, .. } = &mut card.route else {
            panic!("у Мурграда есть адрес");
        };
        let mut lost = Probe::new(Ether::new(Air::default()).wire(1), place);
        lost.step();
        assert_eq!(lost.answer(), &Answer::NoAddress);
        *probe = Some(lost);
        card.status(Lang::default()).0
    };
    assert_eq!(say(OURS), "не отвечает");
    assert_eq!(say(LIST), "Имя не найдено — проверь адрес");
}

#[test]
fn a_world_on_the_network_is_not_an_invitation_until_the_reply_matches() {
    let mut found = Found {
        at: Ether::address(1),
        is_same: true,
        about: Some(About {
            id: 4,
            title: "Своя поляна".into(),
            host: String::new(),
            biome: Biome::Forest,
            day: 12,
            players: 2,
            seats: 2,
            news: Default::default(),
        }),
    };
    assert_eq!(Card::online(&found, Lang::default()).2, None);
    found.about.as_mut().unwrap().players = 0;
    assert_eq!(Card::online(&found, Lang::default()).2, Some(found.at));
    // С другой версией внутрь не пустят, но сервер узнает по стуку, что игры обновились.
    found.is_same = false;
    for about in [found.about.clone(), None] {
        found.about = about;
        let (words, _, at) = Card::online(&found, Lang::default());
        assert!(words.contains("другая версия"));
        assert_eq!(at, Some(found.at));
    }
}

/// Страница с одной открыткой, и та спрашивает мир по этому адресу.
fn asking(ether: &Ether, at: SocketAddr) -> Lobby {
    Lobby {
        knows_rules: true,
        worlds: Some(Worlds::over(ether.wire(2), at)),
        ..Lobby::default()
    }
}

/// Войти нельзя, но стук слышен: по нему сервер и узнаёт, что игры обновились.
#[test]
fn a_server_of_another_version_hears_the_knock_and_the_player_learns_what_to_do() {
    let ether = Ether::new(Air::default());
    let at = Ether::address(1);
    let mut server = ether.wire(1);
    let mut lobby = asking(&ether, at);
    lobby.advance(17);
    let (from, ask) = server.receive().unwrap();
    assert_eq!(ask, b"MG\0");
    // Рассказ о мире другая сборка не поймёт, а номер — да.
    server.send(from, b"MG\x01\x07\0\0\0");
    lobby.advance(17);
    let plea = Some(Plea::Knock(Place::At(at), 0));
    assert_eq!(lobby.press(Spot::Card(0)), plea);
    let me = Trip::new("another-build", Device::Keys).app.me();
    lobby.knock_over(ether.wire(3), at, 0, me);
    lobby.advance(17);
    let (from, knock) = server.receive().unwrap();
    assert!(knock.starts_with(b"MG\x02"));
    // «Версии разные» — с номером встречи из стука.
    let refusal = [b"MG\x03", &knock[3..7], &[0]].concat();
    server.send(from, &refusal);
    lobby.advance(17);
    assert!(lobby.road.is_none());
    assert!(
        lobby.told.contains("сервер обновится сам"),
        "{}",
        lobby.told
    );
    // И сама игра спросит, не вышла ли новая.
    assert!(lobby.is_misfit);
}

#[test]
fn the_card_knocks_on_the_world_that_answered_but_takes_no_seat_itself() {
    let ether = Ether::new(Air::default());
    let at = Ether::address(1);
    let mut host = Host::serve(ether.wire(1), "Мурград", 8);
    let mut lobby = asking(&ether, at);
    assert_eq!(lobby.press(Spot::Card(0)), None);
    lobby.advance(17);
    host.step(Input::default(), Vec::new(), 0);
    lobby.advance(17);
    assert!(host.is_asleep(), "от одной открытки не просыпаются");
    assert_eq!(
        lobby.press(Spot::Card(0)),
        Some(Plea::Knock(Place::At(at), 0))
    );
    // На остановке мир ещё на связи, но впускать не должен.
    host.lock();
    let card = &mut lobby.worlds.as_mut().unwrap().cards[0];
    card.route = Route::Listed {
        place: Place::At(at),
        probe: Some(Probe::new(ether.wire(2), Place::At(at))),
    };
    lobby.advance(17);
    host.step(Input::default(), Vec::new(), 1);
    lobby.advance(17);
    assert_eq!(lobby.press(Spot::Card(0)), None);
    assert!(lobby
        .worlds
        .as_ref()
        .unwrap()
        .note(Lang::default())
        .contains("Вход закрыт"));
}

#[test]
fn cards_follow_the_rules_fit_the_screen_and_give_back_the_lobby() {
    let mut lobby = Lobby::default();
    lobby.press(Spot::OurWorlds);
    assert!(lobby.worlds.is_none());
    assert_eq!(lobby.press(Spot::Agree), Some(Plea::Agree));
    lobby.press(Spot::OurWorlds);
    let worlds = lobby.worlds.as_mut().unwrap();
    worlds.cards.push(Card::from_print(&PRINTS[0]));
    for page in 0..2 {
        assert_eq!(lobby.worlds.as_ref().unwrap().page, page);
        for (spot, (x, y, w, h), _) in lobby.spots() {
            assert!(x >= 0 && x + w <= 640 && y >= 0 && y + h <= 360);
            assert_eq!(lobby.hit(x + w / 2, y + h / 2), Some(spot));
        }
        lobby.press(Spot::Later);
    }
    assert_eq!(lobby.press(Spot::Earlier), None);
    let mut dots = vec![0; 640 * 360];
    lobby.draw(&mut Canvas::new(&mut dots, (640, 360)), false, None, false);
    // Жёлтая нитка-солнце на первой открытке, ряд 1, столбец 25.
    assert_eq!(
        dots[(66 + 5 + 3) * 640 + 38 + 7 + 25 * 3] & 0xffffff,
        0xf2d03b
    );
    assert_eq!(lobby.press(Spot::Back), None);
    assert!(lobby.worlds.is_none());
    assert_eq!(lobby.press(Spot::Back), Some(Plea::Close));
}

#[test]
fn a_server_that_starts_after_opening_the_page_can_appear_and_go_away() {
    let ether = Ether::new(Air::default());
    let at = (Ether::address(1).ip(), SERVER).into();
    let mut lobby = Lobby {
        knows_rules: true,
        search: Some(Search::new(ether.wire(2))),
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    assert_eq!(lobby.press(Spot::Card(0)), None);
    // Первый запрос ушёл в пустой порт. Обновлять руками страницу не надо.
    lobby.advance(17);
    let mut server = Host::serve(ether.wire_at(at), "Мурград", 8);
    for _ in 0..120 {
        lobby.advance(17);
        server.step(Input::default(), Vec::new(), 0);
        ether.tick();
    }
    assert_eq!(
        lobby.press(Spot::Card(0)),
        Some(Plea::Knock(Place::At(at), 0))
    );
    assert!(server.is_asleep());
    drop(server);
    for _ in 0..360 {
        lobby.advance(17);
        ether.tick();
    }
    assert_eq!(lobby.press(Spot::Card(0)), None);
    assert!(lobby
        .worlds
        .as_ref()
        .unwrap()
        .note(Lang::default())
        .contains("не отвечает"));
}

#[test]
fn the_same_title_is_not_the_same_server_and_the_counts_can_change() {
    let first = Found {
        at: Ether::address(1),
        is_same: true,
        about: Some(About {
            id: 4,
            title: "Мурград".into(),
            host: String::new(),
            biome: Biome::Meadow,
            day: 12,
            players: 2,
            seats: 8,
            news: Default::default(),
        }),
    };
    let mut second = first.clone();
    second.at = Ether::address(2);
    second.about.as_mut().unwrap().id = 5;
    let mut worlds = Worlds::open(None, vec![&first, &second]);
    let mut places = worlds
        .cards
        .iter()
        .filter_map(|card| card.status(Lang::default()).2);
    assert_eq!(
        (places.next(), places.next()),
        (Some(first.at), Some(second.at))
    );
    assert_eq!(places.next(), None);
    second.about.as_mut().unwrap().players = 8;
    hear_neighbours(&mut worlds.cards, vec![&second]);
    assert_eq!(worlds.choose(0), None);
    assert!(worlds
        .cards
        .iter()
        .any(|card| card.status(Lang::default()).0.contains("все места заняты")));
    assert!(worlds
        .cards
        .iter()
        .all(|card| card.status(Lang::default()).2.is_none()));
}

#[test]
fn a_typed_server_address_is_checked_before_the_cat_goes_there() {
    use crate::title::lobby::Road;
    use mur_glitch_core::{
        skills::Skills,
        terrain::Lands,
        world::{Guest, Player, Purse, Sower},
    };
    let me = Guest {
        uid: 77,
        player: Player {
            hotbar: 10,
            skills: Skills(0),
            auto_step: false,
        },
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    let mut lobby = Lobby {
        knows_rules: true,
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    lobby.press(Spot::ServerAddress);
    assert!(!lobby.spots().iter().any(|(spot, ..)| *spot == Spot::Switch));
    for letter in "127.0.0.1".chars() {
        lobby.type_char(letter);
    }
    let typed = "127.0.0.1:24642".parse().unwrap();
    assert_eq!(
        lobby.type_char('\r'),
        Some(Plea::Knock(Place::At(typed), 0))
    );
    // Порт 1: никакой настоящий сервер на этом компьютере не получит стук из проверки.
    let at = "127.0.0.1:1".parse().unwrap();
    let ether = Ether::new(Air::default());
    let mut server = Host::serve(ether.wire_at(at), "Мурград", 8);
    server.lock();
    lobby.road = Some(Road::Checking(Probe::new(ether.wire(2), Place::At(at)), me));
    for _ in 0..4 {
        lobby.advance(17);
        server.step(Input::default(), Vec::new(), 0);
        ether.tick();
    }
    assert!(lobby.road.is_none() && server.is_asleep());
    assert_eq!(lobby.told, "Вход закрыт");
    assert_eq!(
        lobby.typed.as_ref().map(|entry| entry.text.as_str()),
        Some("127.0.0.1")
    );
    // «Назад» закрывает набор адреса, потом список, потом страницу.
    assert_eq!(lobby.press(Spot::Back), None);
    assert!(lobby.typed.is_none() && lobby.worlds.is_some());
}

#[test]
fn a_list_postcard_accepts_only_fourteen_rows_of_palette_dots() {
    let row = format!("\"{}\"", "F".repeat(32));
    let read = |n: usize, row: &str| {
        let art = vec![row; n].join(",");
        let json = format!(r#"{{"art":[{art}]}}"#);
        drawing(&Variant::from_json(&json).unwrap())
    };
    let art = read(14, &row).unwrap();
    assert_eq!(art[13], "f".repeat(32));
    assert!(read(13, &row).is_none());
    assert!(read(14, &row.replace('F', "0")).is_none());

    let mut card = Card::from_print(&PRINTS[0]);
    card.drawing = Some(art);
    let mut pixels = vec![0; 640 * 360];
    card.draw(
        &mut Canvas::new(&mut pixels, (640, 360)),
        (38, 60, 564, 52),
        &Pass::default(),
        false,
        false,
    );
    // Рисунок из файла заменил в том числе небо готовой открытки в левом верхнем углу.
    assert_eq!(pixels[65 * 640 + 45] & 0xffffff, 0xf4c89a);
}

#[test]
fn the_postcard_page_translates_status_but_leaves_names_alone() {
    let mut lobby = Lobby {
        knows_rules: true,
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    let found = Found {
        at: Ether::address(1),
        is_same: true,
        about: Some(About {
            id: 1,
            title: "Назад".into(),
            host: String::new(),
            biome: Biome::Snow,
            day: 2,
            players: 3,
            seats: 8,
            news: Default::default(),
        }),
    };
    let worlds = lobby.worlds.as_mut().unwrap();
    hear_neighbours(&mut worlds.cards, vec![&found]);
    worlds.page = 1;
    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        let mut pixels = vec![0; 640 * 360];
        let mut canvas = Canvas::new(&mut pixels, (640, 360));
        canvas.lang = lang;
        let labels = text::shown(|| lobby.draw(&mut canvas, false, None, false));
        assert!(
            labels.iter().any(|s| s == lang.text("Наши миры")),
            "{code}: {labels:?}"
        );
        assert!(
            labels.iter().any(|s| s == "Назад"),
            "имя игрока нельзя переводить"
        );
        let (status, _, _) = Card::online(&found, lang);
        assert!(labels.contains(&status), "{code}: {status}");
        assert!(status.contains("3/8") && status.contains('2'));
        if code != "ru" {
            assert!(!status.contains("котиков"));
        }
        for (_, (_, _, wide, _), key) in lobby.spots() {
            assert!(text::width(lang.text(key), 1) < wide - 6, "{code}: {key}");
        }
    }
}

/// Где котик был, на карточке штемпель, а помог соседу — на нём звёздочка. Слова до штемпеля не доходят ни на одном
/// языке, и строка паспорта помещается над карточками.
#[test]
fn a_visited_world_has_a_stamp_on_its_card() {
    let day = 1_798_502_400; // 29 декабря, полночь по Гринвичу.
    let mut lobby = Lobby {
        knows_rules: true,
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    let draw = |lobby: &Lobby, code: &str| {
        let mut dots = vec![0; 640 * 360];
        let mut canvas = Canvas::new(&mut dots, (640, 360));
        canvas.lang = Lang::from_code(code);
        let words = text::shown(|| lobby.draw(&mut canvas, false, None, false));
        (dots, words)
    };
    let (empty, words) = draw(&lobby, "ru");
    assert!(words.iter().any(|line| line.starts_with("Паспорт пуст")));

    lobby.pass.zone = -3600;
    let passport = &mut lobby.pass.passport;
    assert!(passport.stamp("murgrad", day) && passport.stamp("kosmosklon", day));
    assert!(passport.help("kosmosklon", day));
    let (stamped, words) = draw(&lobby, "ru");
    let line = "Паспорт: штампов 2 из 4. Облети все миры!";
    assert!(words.iter().any(|known| known == line), "{words:?}");
    // День на штемпеле — по часам устройства: к западу от Гринвича ещё двадцать восьмое.
    let letters: String = words
        .iter()
        .filter(|word| word.len() == 1)
        .cloned()
        .collect();
    assert_eq!(letters, "28.1228.12");
    let changed = |row: i32| {
        let (left, top) = (602 - stamp::WIDE, 66 + row * 55);
        let dots = (top..top + 52).flat_map(|y| (left..602).map(move |x| (y * 640 + x) as usize));
        dots.filter(|&i| empty[i] != stamped[i]).count()
    };
    assert!(changed(0) > 800 && changed(1) > changed(0));
    assert_eq!([2, 3].map(changed), [0, 0], "там котик ещё не был");
    // Космосклон запомнил имя котика — рядом со звёздочкой нотка.
    assert!(lobby.pass.passport.sing("kosmosklon", day));
    let (sung, _) = draw(&lobby, "ru");
    let new: Vec<usize> = (0..sung.len()).filter(|&i| sung[i] != stamped[i]).collect();
    let (left, right) = (602 - stamp::WIDE, 602 - stamp::WIDE / 2);
    let is_inside =
        |&i: &usize| (left..right).contains(&(i as i32 % 640)) && (121..147).contains(&(i / 640));
    assert!(new.len() > 50 && new.iter().all(is_inside), "{}", new.len());

    // Строка паспорта помещается на каждом языке: штампы собирают, потом — ноты, потом — сердечки, и вот всё сделано.
    let mut said = Vec::new();
    for step in 0..4 {
        let worlds = ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"];
        for world in worlds {
            let passport = &mut lobby.pass.passport;
            match step {
                1 => passport.stamp(world, day),
                2 => passport.sing(world, day),
                _ => false,
            };
        }
        if step == 3 {
            let before = draw(&lobby, "ru").0;
            let greets = Greets {
                given: worlds.iter().filter_map(|id| WorldId::named(id)).collect(),
                ..Greets::default()
            };
            assert!(lobby.pass.passport.follow(&greets, day).1);
            let after = draw(&lobby, "ru").0;
            assert_ne!(before, after, "на каждом штемпеле сердечко");
        }
        for code in crate::title::languages::LANGUAGES {
            let (_, words) = draw(&lobby, code);
            let is_line = |line: &&String| {
                let digits: String = line.chars().filter(char::is_ascii_digit).collect();
                digits == ["24", "14", "04", "44"][step]
            };
            let line = words.iter().find(is_line);
            let line = line.unwrap_or_else(|| panic!("{code}: {words:?}"));
            assert!(!crate::title::languages::russian(line), "{code}: {line}");
            assert!(text::width(line, 1) <= 636, "{code}: {line}");
            said.push(line.clone());
        }
    }
    said.dedup();
    assert_eq!(said.len(), 20, "{said:?}");
}

/// Штампы собирают по тем мирам, что видно в меню: наши четыре, новые из файла канала или список взрослого.
#[test]
fn the_passport_counts_the_worlds_of_the_menu() {
    let folder = std::env::temp_dir().join(format!("mur-stamps-{}", std::process::id()));
    fs::create_dir_all(&folder).unwrap();
    let ids = |folder: &Path| our_worlds(folder).into_iter().map(|(id, _)| id);
    let ours = ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"];
    assert!(ids(&folder).eq(ours));
    let nova = r#"[{"id": "nova", "title": "Нова", "addr": "127.0.0.1:7"}]"#;
    let news = Variant::from_json(nova).unwrap();
    remember(&folder, news.as_array().unwrap()).unwrap();
    assert!(ids(&folder).eq(ours.into_iter().chain(["nova"])));
    let own = format!(r#"{{"format": "{FORMAT}", "worlds": {nova}}}"#);
    fs::write(folder.join(LIST), own).unwrap();
    assert_eq!(our_worlds(&folder), [("nova".into(), "Нова".into())]);
    fs::remove_dir_all(folder).unwrap();
}

#[test]
fn a_ready_code_and_a_parsed_server_address_keep_the_main_fill_under_the_pointer() {
    use crate::title::{primary, PLAY_HOVER};
    let mut lobby = Lobby {
        knows_rules: true,
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    lobby.press(Spot::ServerAddress);
    let go = |lobby: &Lobby| {
        lobby
            .spots()
            .into_iter()
            .find(|(spot, ..)| *spot == Spot::Go)
            .unwrap()
            .1
    };
    let fill = |lobby: &Lobby, pointed: bool| {
        let (x, y, w, h) = go(lobby);
        let mut pixels = vec![0; 640 * 360];
        let spot = pointed.then_some(Spot::Go);
        lobby.draw(
            &mut Canvas::new(&mut pixels, (640, 360)),
            false,
            spot,
            false,
        );
        pixels[(y + h / 2) as usize * 640 + (x + 4 + w / 8) as usize] & 0xffffff
    };
    // Пустой адрес — обычная кнопка.
    assert_ne!(fill(&lobby, false), primary(false, false));
    for letter in "192.168.1.20".chars() {
        lobby.type_char(letter);
    }
    assert_eq!(fill(&lobby, false), primary(false, false));
    assert_eq!(fill(&lobby, true), PLAY_HOVER);
}

/// Страница «Наших миров» с паспортом для глаз: `MUR_FRAMES=папка cargo test passport_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn passport_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let mut lobby = Lobby {
        knows_rules: true,
        ..Lobby::default()
    };
    lobby.press(Spot::OurWorlds);
    let day = 1_798_416_000;
    for world in ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"] {
        let passport = &mut lobby.pass.passport;
        assert!(passport.stamp(world, day) && passport.help(world, day));
        assert!(passport.sing(world, day));
    }
    let given = ["kosmosklon", "rubber_forest"].map(|id| WorldId::named(id).unwrap());
    let greets = Greets {
        from: Some(given[1]),
        given: given.into(),
        ..Greets::default()
    };
    lobby.pass.passport.follow(&greets, day);
    for code in ["ru", "en"] {
        let mut dots = vec![0u32; 640 * 360];
        let mut canvas = Canvas::new(&mut dots, (640, 360));
        canvas.lang = Lang::from_code(code);
        lobby.draw(&mut canvas, false, None, false);
        let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        std::fs::write(folder.join(format!("passport-{code}-640x360.bgra")), bytes).unwrap();
    }
}
