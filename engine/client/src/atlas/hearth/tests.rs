//! Страница «Дверь друзьям» без самого сервера. С настоящим — `tests/open_door.rs`.
use super::*;
use crate::{scene::Trip, worlds};
use mur_glitch_core::{terrain::Biome, world::Input};
use mur_glitch_net::{About, Found, Host, Udp};
use std::{
    fs::File,
    net::{Ipv4Addr, UdpSocket},
};

/// Кнопки главного меню.
const FREE: (i32, i32) = (384, 268);
const CHOOSE: (i32, i32) = (567, 300);
/// На этом порту никого: сеть в этих проверках ни при чём.
const PORT: u16 = 9;
const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

fn russian(line: &str) -> bool {
    line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'))
}

/// Компьютер, где сохранён один мир, а «Выбрать мир» открыт на нём.
fn atlas(name: &str) -> Trip {
    let mut trip = Trip::new(&format!("hearth-{name}"), Device::Keys);
    trip.app.server.port = Some(PORT);
    trip.tap(FREE);
    trip.app.save_world();
    trip.app.leave();
    trip.tap(CHOOSE);
    trip
}

fn key(trip: &mut Trip, action: Action) {
    trip.app.key(action, true);
    trip.app.key(action, false);
}

fn buttons(trip: &Trip) -> Vec<&'static str> {
    let buttons = trip.app.door_buttons(trip.app.door.as_ref().unwrap());
    buttons.into_iter().map(|(.., words)| words).collect()
}

/// За дверью столько котиков.
fn seat(trip: &mut Trip, players: u8) {
    trip.app.server.seen = Some(Some(Found {
        at: "127.0.0.1:9".parse().unwrap(),
        is_same: true,
        about: Some(About {
            id: 1,
            title: "Дом".into(),
            host: String::new(),
            biome: Biome::Meadow,
            day: 1,
            players,
            seats: 8,
            news: Default::default(),
        }),
    }));
}

/// Открыть дверь, будто сервер уже поднялся: его замок держит сама проверка.
fn open(trip: &mut Trip) -> File {
    key(trip, Action::Rocket);
    key(trip, Action::Right);
    assert_eq!(buttons(trip), ["Открыть дверь", "Назад"]);
    key(trip, Action::Enter);
    let raise = trip.app.asks_server().expect("сервер просят поднять");
    let folder = raise.journal.parent().unwrap().to_owned();
    let lock = File::create(folder.join(mur_server::LOCK)).unwrap();
    lock.try_lock().unwrap();
    // Передумали ждать: сервер при этом останется.
    trip.app.menu.as_mut().unwrap().clear();
    trip.tap(CHOOSE);
    lock
}

#[test]
fn the_page_asks_before_it_sends_friends_away() {
    let mut trip = atlas("ask");
    let lock = open(&mut trip);
    let folder = trip.app.worlds.join("hearth");
    // Теперь со страницы мира сюда ведёт «Дверь открыта».
    key(&mut trip, Action::Rocket);
    let alone = "Вместе с компьютером: нет";
    assert_eq!(buttons(&trip), ["Войти", "Закрыть дверь", "Назад", alone]);
    seat(&mut trip, 2);
    key(&mut trip, Action::Take);
    assert_eq!(buttons(&trip), ["Оставить открытой", "Всё равно закрыть"]);
    key(&mut trip, Action::Close);
    assert!(trip.app.door.as_ref().is_some_and(|card| !card.armed));
    assert!(!folder.join(mur_server::STOP).exists());
    key(&mut trip, Action::Take);
    key(&mut trip, Action::Take);
    assert!(folder.join(mur_server::STOP).exists());
    // Пока сервер записывает мир, отойти отсюда некуда.
    key(&mut trip, Action::Close);
    assert_eq!(buttons(&trip), Vec::<&str>::new());
    trip.app.advance(1000);
    assert!(folder.exists() && trip.app.door.is_some());
    drop(lock);
    trip.app.advance(1000);
    assert!(!folder.exists() && trip.app.door.is_none());
    assert!(matches!(&trip.app.page, Some(Page::Own(own)) if !own.is_open));
}

#[test]
fn a_computer_keeps_one_door() {
    let mut trip = atlas("one");
    let _lock = open(&mut trip);
    let first = trip.app.own[0].clone();
    let file = fs::read(&first).unwrap();
    trip.app.receive(&file, "Второй.mgw");
    assert_eq!(trip.app.own.len(), 2);
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Right);
    assert_eq!(buttons(&trip), ["Показать тот мир", "Назад"]);
    key(&mut trip, Action::Enter);
    assert_eq!(buttons(&trip)[0], "Войти");
    let Some(Page::Own(own)) = &trip.app.page else {
        panic!("страница того мира");
    };
    assert!(own.is_open && trip.app.own[own.number] == first);
    // Файл в игре прежний, поэтому ни отправить, ни удалить его, ни вернуть вчерашний день нельзя.
    assert!(trip.app.parcel.is_none() && own.copies == 0);
}

#[test]
fn a_world_for_one_cat_has_no_door() {
    let mut trip = atlas("alone");
    let path = trip.app.own[0].clone();
    let mut world = worlds::open(&path, worlds::player(&trip.app.profile, Device::Keys)).unwrap();
    world.set_one_life();
    let file = mur_glitch_core::world::save::encode(&world.save());
    assert_eq!(hearth::title(&file, "Мурка"), None);
    let shared = fs::read(&path).unwrap();
    assert_eq!(hearth::title(&shared, "Мурка").unwrap(), "Мир котика Мурка");
    fs::write(&path, file).unwrap();
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Right);
    assert_eq!(buttons(&trip), ["Назад"]);
    key(&mut trip, Action::Enter);
    assert!(trip.app.asks_server().is_none() && !trip.app.worlds.join("hearth").exists());
    // И «Играть вместе» такой мир не предложит.
    trip.app.leave();
    trip.app.page = None;
    trip.app.go_to_hearth();
    assert!(trip.app.door.is_none());
}

/// Игра обновилась, а сервер ещё прежний: он уступает место новому. Правила игры по сети читают раньше, чем входят.
#[test]
fn a_server_of_another_version_makes_room_for_the_new_one() {
    let server = UdpSocket::bind("127.0.0.1:0").unwrap();
    server.set_nonblocking(true).unwrap();
    let mut trip = atlas("heir");
    trip.app.server.port = Some(server.local_addr().unwrap().port());
    let lock = open(&mut trip);
    key(&mut trip, Action::Enter);
    assert!(trip.app.asks_server().is_none(), "он работает");
    // «Другая сборка» ответит на любой вопрос. Так же отвечает и тот, кто её сменит.
    let live = |trip: &mut Trip| {
        for _ in 0..200 {
            trip.app.advance(16);
            while let Ok((_, from)) = server.recv_from(&mut [0; 64]) {
                server.send_to(b"MG\x01\x07\0\0\0", from).unwrap();
            }
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
    };
    let stop = trip.app.worlds.join("hearth").join(mur_server::STOP);
    live(&mut trip);
    assert!(!stop.exists(), "правил ещё не прочли");
    key(&mut trip, Action::Enter);
    live(&mut trip);
    assert!(stop.exists() && trip.app.asks_server().is_none());
    drop(lock);
    live(&mut trip);
    assert!(trip.app.asks_server().is_some(), "на его место — новый");
    fs::remove_file(&stop).unwrap();
    live(&mut trip);
    assert!(!stop.exists(), "второй раз не просим");
}

/// На том же порту взрослый держит свой сервер: в его мир вместо своего котик не попадёт.
#[test]
fn a_stranger_on_the_same_port_is_not_taken_for_our_world() {
    let wire = Udp::bind(Ipv4Addr::LOCALHOST, 0).unwrap();
    let port = wire.port();
    let mut stranger = Host::serve(Box::new(wire), "Чужой", 8);
    let mut trip = atlas("stranger");
    let known = trip.app.worlds.clone();
    worlds::set(&known, "net", "rules_seen", true.into()).unwrap();
    trip.app.find_worlds();
    trip.app.server.port = Some(port);
    let lock = open(&mut trip);
    key(&mut trip, Action::Rocket);
    let mut live = |trip: &mut Trip| {
        for now in 0..400 {
            trip.app.advance(16);
            stranger.step(Input::default(), Vec::new(), now);
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
    };
    live(&mut trip);
    assert_eq!(trip.app.server.seen, Some(None), "наш сервер спит");
    key(&mut trip, Action::Enter);
    live(&mut trip);
    assert!(trip.app.scene.is_none());
    assert!(trip.app.back() && trip.app.in_menu());
    drop(lock);
}

/// Друзья уже в мире, а хозяин ещё в меню: он видит это сразу.
#[test]
fn the_menu_says_who_is_inside() {
    let mut trip = atlas("menu");
    let lock = open(&mut trip);
    key(&mut trip, Action::Close);
    assert!(trip.app.in_menu());
    let shot = |trip: &Trip| {
        let (wide, tall) = trip.app.frame.size;
        let mut dots = vec![0u32; (wide * tall) as usize];
        trip.app.render(&mut dots);
        // Строка под названием игры.
        dots[(52 * wide) as usize..(66 * wide) as usize].to_vec()
    };
    let quiet = shot(&trip);
    seat(&mut trip, 0);
    assert!(shot(&trip) == quiet, "никого — и сказать нечего");
    seat(&mut trip, 2);
    assert!(shot(&trip) != quiet);
    for code in LANGUAGES {
        let words = Lang::from_code(code);
        let words = words.fill(
            "Дверь открыта: котиков в твоём мире — {count}",
            &[("count", "8")],
        );
        assert!(
            !russian(&words) && text::width(&words, 1) < 420,
            "{code}: {words}"
        );
    }
    drop(lock);
}

/// Открывать дверь, когда включают компьютер, решает взрослый, а делает это система. Дверь закрыли — просить её больше
/// не о чем.
#[test]
fn the_door_opens_together_with_the_computer() {
    let mut trip = atlas("boot");
    let lock = open(&mut trip);
    let known = trip.app.worlds.clone();
    let is_kept = || worlds::Hearth::find(&known).is_some_and(|hearth| hearth.is_at_boot);
    key(&mut trip, Action::Rocket);
    trip.app.push(crate::Button::Back);
    assert_eq!(trip.app.asks_at_boot(), Some(true));
    assert_eq!(buttons(&trip)[3], "Вместе с компьютером: да");
    // Система не разрешила: на странице снова «нет».
    trip.app.at_boot_set(false);
    let notice = |trip: &Trip| trip.app.door.as_ref().unwrap().notice;
    assert_eq!(notice(&trip), Some("Не вышло. Попробуй ещё раз"));
    assert!(!is_kept() && buttons(&trip)[3] == "Вместе с компьютером: нет");
    key(&mut trip, Action::Journal);
    trip.app.at_boot_set(true);
    assert!(is_kept() && trip.app.asks_at_boot() == Some(true));
    assert_eq!(
        notice(&trip),
        Some("Включат компьютер — дверь откроется сама")
    );

    // Компьютер включили: окна у игры нет, и сервер она просит поднять, только если тот ещё не работает.
    let own = known.parent().unwrap();
    let wake = || {
        let mut app = App::game(own).unwrap().with_server(PORT);
        app.wake();
        (app.asks_server(), app.asks_at_boot())
    };
    assert_eq!(wake(), (None, None));
    drop(lock);
    let (raise, asked) = wake();
    assert!(raise.is_some_and(|raise| raise.journal.starts_with(&known)) && asked.is_none());

    // Вошли — система вспомнит, где игра лежит теперь. Закрыли дверь — забудет.
    key(&mut trip, Action::Enter);
    assert_eq!(trip.app.asks_at_boot(), Some(true));
    assert!(trip.app.asks_server().is_some());
    trip.app.menu.as_mut().unwrap().clear();
    trip.tap(CHOOSE);
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Take);
    trip.app.advance(1000);
    assert!(trip.app.door.is_none() && trip.app.asks_at_boot() == Some(false));
    // Программу разбудили зря: открывать нечего.
    assert_eq!(wake(), (None, Some(false)));
}

/// Дверь закрыли значком у часов, пока игры не было: мир возвращается, когда её открыли.
#[test]
fn a_door_closed_without_the_game_brings_the_world_home() {
    let mut trip = atlas("tray");
    let lock = open(&mut trip);
    let folder = trip.app.worlds.join("hearth");
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Journal);
    assert_eq!(trip.app.asks_at_boot(), Some(true));
    fs::write(folder.join(crate::CLOSED), "").unwrap();
    trip.app.find_worlds();
    assert!(trip.app.server.hearth().is_some(), "сервер ещё пишет мир");
    drop(lock);
    trip.app.find_worlds();
    assert!(trip.app.server.hearth().is_none() && !folder.exists());
    // И вместе с компьютером открываться больше нечему.
    assert_eq!(trip.app.asks_at_boot(), Some(false));
}

/// На телефоне держать мир некому: ни кнопки, ни клавиши.
#[test]
fn a_phone_has_no_door() {
    let mut trip = atlas("phone");
    trip.app.server.port = None;
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Right);
    assert!(trip.app.door.is_none());
}

/// Слова всех состояний и на каждом языке стоят над кнопками, а кнопки вмещают свои.
#[test]
fn every_word_fits_and_speaks_the_language() {
    let mut trip = atlas("words");
    key(&mut trip, Action::Rocket);
    key(&mut trip, Action::Right);
    let check = |trip: &mut Trip, code: &str| {
        let lang = Lang::from_code(code);
        let card = trip.app.door.as_ref().unwrap();
        let end = trip
            .app
            .door_rows(card, lang)
            .last()
            .map_or(0, |(y, size, _)| y + 7 * size);
        // Сообщение у открытой двери стоит между словами и кнопками.
        let is_open = trip.app.door_buttons(card).len() == 4;
        let room = if is_open && card.notice.is_some() {
            28
        } else {
            4
        };
        assert!(end <= MAIN[1] - room, "{code}: {end}");
        for (_, _, words) in trip.app.door_rows(card, lang) {
            assert_eq!(russian(&words), code == "ru", "{code}: {words}");
            assert!(text::width(&words, 1) <= 560, "{code}: {words}");
        }
        for ([_, _, wide, _], action, words) in trip.app.door_buttons(card) {
            let words = lang.text(words);
            assert_eq!(russian(words), code == "ru", "{code}: {words}");
            // На широкой кнопке слова крупные, а «Назад» с подписью клавиши бывает и мелким.
            let size = if wide > 200 { 2 } else { 1 };
            let key = match action {
                Action::Journal => "Back",
                _ => "Enter",
            };
            let label = format!("{key}  {words}");
            assert!(text::width(&label, size) < wide - 6, "{code}: {words}");
        }
    };
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        check(&mut trip, code);
        let title = trip.app.door.as_mut().unwrap().title.take();
        check(&mut trip, code);
        trip.app.door.as_mut().unwrap().title = title;
    }
    key(&mut trip, Action::Close);
    drop(open(&mut trip));
    key(&mut trip, Action::Rocket);
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        // Имя мира придумал игрок, и его не переводят.
        let hearth = trip.app.server.hearth().unwrap().clone();
        let own = trip.app.worlds.clone();
        let named = worlds::Hearth::light(&own, &hearth.world, "Lulu").unwrap();
        trip.app.find_hearth();
        assert_eq!(trip.app.server.hearth(), Some(&named));
        for seen in [None, Some(0), Some(3)] {
            trip.app.server.seen = Some(None);
            if let Some(players) = seen {
                seat(&mut trip, players);
            }
            check(&mut trip, code);
        }
        trip.app.server.seen = None;
        check(&mut trip, code);
        key(&mut trip, Action::Journal);
        check(&mut trip, code);
        trip.app.door.as_mut().unwrap().armed = true;
        check(&mut trip, code);
        let card = trip.app.door.as_mut().unwrap();
        card.armed = false;
        let world = std::mem::take(&mut card.world);
        check(&mut trip, code);
        trip.app.door.as_mut().unwrap().world = world;
        let lang = Lang::from_code(code);
        for words in [
            "Дверь друзьям",
            "Дверь открыта",
            "Закрываю дверь: сервер записывает мир…",
            "Дверь не открылась. Проверь, есть ли место",
            "Не вышло. Попробуй ещё раз",
            "Сервер не отвечает. Попробуй ещё раз",
            "Мир не вернулся. Попробуй ещё раз",
        ] {
            let shown = lang.text(words);
            assert_eq!(russian(shown), code == "ru", "{code}: {shown}");
            assert!(text::width(shown, 1) <= 390, "{code}: {shown}");
        }
        for words in [
            "Включат компьютер — дверь откроется сама",
            "Теперь дверь подождёт, пока ты войдёшь",
        ] {
            let shown = lang.text(words);
            assert_eq!(russian(shown), code == "ru", "{code}: {shown}");
            assert!(text::width(shown, 2) < WIDE, "{code}: {shown}");
        }
        // На странице мира эти слова стоят на кнопке «Файл мира».
        assert!(text::width(lang.text("Дверь открыта"), 1) <= 88, "{code}");
    }
}

/// Кадры для глаз: `MUR_FRAMES=папка cargo test frames_of_the_door -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_door() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    fs::create_dir_all(&folder).unwrap();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let mut trip = atlas(&format!("frames-{code}"));
        trip.app.profile.language = code.into();
        let save = |trip: &Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut dots = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut dots);
            let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            fs::write(
                folder.join(format!("{code}-{name}-{wide}x{tall}.bgra")),
                bytes,
            )
            .unwrap();
        };
        key(&mut trip, Action::Rocket);
        save(&trip, "file");
        key(&mut trip, Action::Right);
        save(&trip, "shut");
        key(&mut trip, Action::Close);
        let lock = open(&mut trip);
        trip.app.profile.language = code.into();
        save(&trip, "page");
        key(&mut trip, Action::Rocket);
        save(&trip, "asking");
        trip.app.server.seen = Some(None);
        save(&trip, "asleep");
        seat(&mut trip, 2);
        save(&trip, "open");
        key(&mut trip, Action::Journal);
        save(&trip, "boot");
        key(&mut trip, Action::Take);
        save(&trip, "armed");
        key(&mut trip, Action::Take);
        save(&trip, "closing");
        drop(lock);
        trip.app.advance(1000);
        trip.app.page = None;
        trip.app.profile.knows_rules = true;
        trip.app.open_lobby(None);
        save(&trip, "lobby");
    }
}
