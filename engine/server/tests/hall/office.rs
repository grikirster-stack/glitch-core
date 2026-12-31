//! Канцелярия: мир не ждёт диска, а пишется всё в том порядке, в каком ничего не теряется.

use super::*;
use mur_server::Round;
use std::{fs, sync::mpsc::channel, thread, time::Duration};

fn snow() -> WorldId {
    WorldId::named("kosmosklon").unwrap()
}

fn cargo() -> Load {
    Load::Cargo(77, vec![Stack::new(Item::RUBBER, 6)])
}

/// Диск замер. Котик ходит дальше, а его слова дождутся модератора.
#[test]
fn the_game_goes_on_while_the_disk_is_stuck() {
    let common = folder("office-stuck");
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON);
    hall.keep_text();
    let watch = Moderation::open(Mode::Act, &common, "Мурград", NOON).unwrap();
    let mut server = Server::new(hall, &common, "Мурград");
    server.papers.watch = Some(watch);
    let Server {
        mut hall,
        mut vault,
        papers,
        mut office,
        ..
    } = server;
    let (release, gate) = channel::<()>();
    let work = move |papers: &mut Papers, round: Round| {
        let _ = gate.recv();
        papers.work(round)
    };
    let mut desk = Desk::new(papers, work);
    let mut cat = Cat::new(&ether, 2, 77, "Мура");
    let mut steps = 0;
    let mut live = |cat: &mut Cat, input: Input, deeds: Vec<Command>| {
        steps += 1;
        let (now, clock) = (NOON + steps / 60, steps as f64 / 60.);
        let news = hall.step(now);
        office.step(&mut hall, &mut vault, &mut desk, news, now, clock);
        cat.step(input, deeds);
        ether.tick();
    };
    let still = Input::default();
    for _ in 0..300 {
        live(&mut cat, still, Vec::new());
    }
    let words = Command::Say(Words::Text(Line::new("пойдём копать руду")));
    live(&mut cat, still, vec![words]);
    let from = cat.world().hero.position.x;
    let right = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..still
    };
    for _ in 0..120 {
        live(&mut cat, right, Vec::new());
    }
    assert!(cat.world().hero.position.x > from, "мир идёт");
    assert!(cat.heard.is_empty(), "модератор её ещё не слышал");
    drop(release);
    for _ in 0..2000 {
        live(&mut cat, still, Vec::new());
        if !cat.heard.is_empty() {
            break;
        }
        thread::sleep(Duration::from_millis(5));
    }
    assert_eq!(cat.heard, [(77, "пойдём копать руду".into())]);
    let told = |words: &str| {
        let lines = office.journal.iter();
        lines.filter(|line| line.contains(words)).count()
    };
    let slow = (told("диск не отвечает"), told("диск ответил через"));
    assert_eq!(slow, (1, 1), "{:?}", office.journal);
    drop((hall, vault, desk));
    fs::remove_dir_all(common).unwrap();
}

/// Груз улетел, и тут же рассвет, а стол занят. Мир без груза ляжет на диск, только когда груз уже лежит в чужом ящике.
#[test]
fn the_world_is_not_written_before_its_cargo_is_sent() {
    let common = folder("office-cargo");
    let ether = Ether::new(Air::default());
    let mut server = port(&ether, &common, 1, "murgrad", found(MURGRAD));
    let Server {
        hall,
        vault,
        papers,
        office,
        ..
    } = &mut server;
    let slow = office.errand(hall, NOON, 0.);
    let news = vec![News::Posted(snow(), cargo()), News::Save("рассвет")];
    office.note(hall, news, NOON, 1.);
    let mut is_written = |office: &mut Office, hall: &mut Hall, clock: f64| {
        office.write(hall, vault, NOON, clock);
        vault.finish().unwrap();
        vault.path().exists()
    };
    assert!(!office.is_settled(hall) && !is_written(office, hall, 1.));
    office.hand(hall, papers.work(slow), 2.);
    assert!(!is_written(office, hall, 2.), "груз всё ещё на столе");
    let reply = papers.work(office.errand(hall, NOON, 3.));
    let sent = fs::read_dir(common.join("rust/cargo/kosmosklon")).unwrap();
    assert_eq!(sent.count(), 1);
    office.hand(hall, reply, 3.);
    assert!(office.is_settled(hall) && is_written(office, hall, 3.));
    drop(server);
    fs::remove_dir_all(common).unwrap();
}

/// Чужой ящик не открылся — груз снова в трюме, и в файле мира тоже.
#[test]
fn a_cargo_that_was_not_sent_comes_back_to_the_hold() {
    let common = folder("office-back");
    let ether = Ether::new(Air::default());
    let mut server = port(&ether, &common, 1, "murgrad", found(MURGRAD));
    fs::write(common.join("rust/cargo"), "не папка").unwrap();
    let news = vec![News::Posted(snow(), cargo())];
    server.office.note(&mut server.hall, news, NOON, 0.);
    for step in 0..3 {
        server.step(NOON, f64::from(step));
    }
    let Load::Cargo(_, stacks) = cargo() else {
        unreachable!()
    };
    assert_eq!(server.hall.world().voyage.hold_of(77), stacks);
    let path = server.vault.path().to_owned();
    let (journal, saved) = server.close(NOON, 3.);
    saved.unwrap();
    let told = |words: &str| journal.iter().filter(|line| line.contains(words)).count();
    assert_eq!(told("в другой мир не улетело"), 1, "{journal:?}");
    let (save, _) = Vault::read(&path).unwrap().unwrap();
    let world = GameWorld::open(save, PLAYER).unwrap();
    assert_eq!(world.voyage.hold_of(77), stacks);
    fs::remove_dir_all(common).unwrap();
}

/// Мир не записался — через минуту пробуем снова, а запись о письме лежит в ящике, пока он не записан: упади сервер, оно
/// нашлось бы снова.
#[test]
fn a_letter_is_kept_until_the_world_with_it_is_written() {
    let common = folder("office-letter");
    let ether = Ether::new(Air::default());
    let mut home = port(&ether, &common, 1, "murgrad", found(MURGRAD));
    let mut server = port(&ether, &common, 9, "kosmosklon", found(SPACE));
    let links = home.papers.links.as_mut().unwrap();
    links.dispatch(snow(), &cargo(), now()).unwrap();
    let letters = || {
        let letters = fs::read_dir(common.join("rust/cargo/kosmosklon"));
        letters.unwrap().count()
    };
    // На месте файла мира — папка.
    let world = server.vault.path().to_owned();
    fs::create_dir(&world).unwrap();
    let count = |server: &Server, words: &str| {
        let lines = server.journal.iter();
        lines.filter(|line| line.contains(words)).count()
    };
    let live_until = |server: &mut Server, clock: f64, is_done: &dyn Fn(&Server) -> bool| {
        for _ in 0..4000 {
            server.step(now(), clock);
            if is_done(server) {
                return;
            }
            thread::sleep(Duration::from_millis(5));
        }
        panic!("{:?}", server.journal);
    };
    live_until(&mut server, 1., &|server| {
        count(server, "мир не записался") == 1
    });
    fs::remove_dir(&world).unwrap();
    server.step(now(), 60.);
    assert_eq!((count(&server, "пишу мир"), letters()), (1, 1));
    live_until(&mut server, 61., &|_| letters() == 0);
    assert_eq!(count(&server, "пишу мир"), 2, "{:?}", server.journal);
    let (save, _) = Vault::read(&world).unwrap().unwrap();
    let saved = GameWorld::open(save, PLAYER).unwrap();
    assert!(!saved.voyage.hold_of(77).is_empty());
    drop((home, server));
    fs::remove_dir_all(common).unwrap();
}

/// Владелец закрыл вход — котик, который играет, отключён, а в журнале его метка. Потом владелец просит остановиться.
#[test]
fn the_owner_bars_a_cat_and_stops_the_server_with_files() {
    let common = folder("office-owner");
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON);
    hall.keep_diaries();
    let mut server = Server::new(hall, &common, "Мурград");
    // Старый файл остановки новому серверу не указ.
    let stop = server.papers.stop.clone();
    fs::write(&stop, "").unwrap();
    let old = server.papers.started - Duration::from_secs(60);
    let file = fs::File::options().append(true).open(&stop).unwrap();
    file.set_modified(old).unwrap();
    let mut cats = [(2, 77, "Мура"), (3, 78, "Пушок")]
        .map(|(wire, uid, nick)| Cat::new(&ether, wire, uid, nick));
    let mut steps = 0;
    let mut live = |server: &mut Server, seconds: i64| {
        for _ in 0..seconds * 60 {
            steps += 1;
            server.step(NOON + steps / 60, steps as f64 / 60.);
            for cat in &mut cats {
                cat.step(Input::default(), Vec::new());
            }
            ether.tick();
        }
    };
    live(&mut server, 31);
    assert_eq!((server.hall.players(), server.office.must_stop), (2, false));
    let tag = server.papers.bans.tag(78);
    let bans = format!(r#"{{"version":1,"bans":{{"{tag}":{{"until":4000000000}}}}}}"#);
    fs::write(server.papers.bans.path(), bans).unwrap();
    live(&mut server, 6);
    let line =
        format!("МОДЕРАЦИЯ: вход закрыт владельцем сервера — игрок Пушок (метка {tag}) отключён");
    assert!(server.journal.contains(&line), "{:?}", server.journal);
    assert_eq!(server.hall.players(), 1);

    file.set_modified(server.papers.started + Duration::from_secs(60))
        .unwrap();
    live(&mut server, 1);
    assert!(server.office.must_stop && server.office.is_settled(&server.hall));
    let diary = server.papers.diary.path().to_owned();
    let world = server.vault.path().to_owned();
    let (journal, saved) = server.close(NOON + 38, 38.);
    saved.unwrap();
    // Муру отпустили вместе с сервером, и день её тоже записан.
    let diary = fs::read_to_string(diary).unwrap();
    assert_eq!(diary.lines().count(), 2, "{journal:?}");
    let alive = fs::read_to_string(world.with_extension("alive")).unwrap();
    assert_eq!(alive, (NOON + 38).to_string());
    assert!(Vault::read(&world).unwrap().is_some());
    fs::remove_dir_all(common).unwrap();
}
