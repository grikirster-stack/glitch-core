//! Сервер от входа до перезапуска: мир спит без гостей, просыпается с первым и переживает остановку.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    chat::{purr, Line, Mode as Chat, Words, PHRASES},
    godot::{ConfigFile, Variant},
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    paws::Hands,
    profile::Profile,
    room::Fixture,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save, Barter, Command, Crossing, GameWorld, Guest, GuestStory, Input, Load, Pay, Player,
        Purse, Record, Sister, Slot, Sower, Trade, WorldFile, WorldId,
    },
    worldgen::Cell,
};
use mur_glitch_net::{
    ether::{Air, Ether},
    End, Host, Next, Reason, Report, Status, Visit,
};
use mur_server::{
    links::{Links, Own},
    mark_alive,
    moderation::{Mode, NOTE_LINE},
    trial::Trial,
    Bans, Complaint, Desk, Diary, Hall, Heads, Moderation, News, Office, Papers, Played, Vault,
};
use std::{
    io,
    path::{Path, PathBuf},
    time::SystemTime,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const NOON: i64 = 1_800_000_000;
const HOUR: i64 = 3600;

fn guest(uid: i64, nick: &str) -> Guest {
    Guest {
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
        greets: Default::default(),
    }
}

/// Котик на другом конце провода.
struct Cat {
    visit: Visit,
    world: Option<GameWorld>,
    /// Что ему сказал мир.
    said: Vec<String>,
    /// Что сказали другие и он сам своими словами, а из других краёв — и фразами: номер профиля и слова.
    heard: Vec<(i64, String)>,
}

impl Cat {
    fn new(ether: &Ether, wire: u8, uid: i64, nick: &str) -> Self {
        Self::at(ether, wire, 1, uid, nick)
    }

    /// Котик, который стучится в сервер на этом проводе.
    fn at(ether: &Ether, wire: u8, server: u8, uid: i64, nick: &str) -> Self {
        Self {
            visit: Visit::new(ether.wire(wire), Ether::address(server), guest(uid, nick)),
            world: None,
            said: Vec::new(),
            heard: Vec::new(),
        }
    }

    fn step(&mut self, input: Input, deeds: Vec<Command>) {
        self.visit.step(input, deeds);
        while let Some(next) = self.visit.due() {
            match (next, &mut self.world) {
                (Next::World(bytes), world) => *world = GameWorld::from_snapshot(&bytes),
                (Next::Turn(turn), Some(world)) => {
                    world.take_turn(&turn);
                    for crossing in turn.crossings {
                        match crossing {
                            Crossing::Say(uid, _, words) => self.heard.push((uid, words)),
                            Crossing::FarPhrase(uid, number) => {
                                self.heard.push((uid, PHRASES[usize::from(number)].into()))
                            }
                            _ => {}
                        }
                    }
                    let seat = world.seat_of(self.visit.uid()).unwrap();
                    world.pass_turn(seat);
                    self.said.append(&mut world.said);
                }
                (Next::Turn(_), None) => panic!("сначала приходит мир"),
            }
            self.visit.played(self.world.as_mut().unwrap());
        }
    }

    fn world(&mut self) -> &mut GameWorld {
        let seat = |world: &GameWorld| world.seat_of(self.visit.uid()).unwrap();
        let world = self.world.as_mut().unwrap();
        world.pass_turn(seat(world));
        world
    }
}

/// Сколько-то шагов вместе. Ответ — что случилось на сервере.
fn live(ether: &Ether, hall: &mut Hall, cats: &mut [&mut Cat], steps: u32, unix: i64) -> Vec<News> {
    let mut news = Vec::new();
    for step in 0..steps {
        news.extend(hall.step(unix + i64::from(step / 60)));
        for cat in cats.iter_mut() {
            cat.step(Input::default(), Vec::new());
        }
        ether.tick();
    }
    news
}

fn hall(ether: &Ether, world: GameWorld, since: i64) -> Hall {
    Hall::new(world, Host::serve(ether.wire(1), "Мурград", 8), since)
}

fn fresh() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Chat::Text);
    world
}

#[test]
fn the_world_sleeps_without_guests_and_grows_up_with_the_first_one() {
    let ether = Ether::new(Air::default());
    // Мир три часа лежал в файле.
    let mut hall = hall(&ether, fresh(), NOON - 3 * HOUR);
    assert!(live(&ether, &mut hall, &mut [], 300, NOON).is_empty() && hall.is_asleep());

    let mut cat = Cat::new(&ether, 2, 77, "Пушок");
    let news = live(&ether, &mut hall, &mut [&mut cat], 200, NOON);
    let [News::Woke { slept, lived }, News::Joined(nick, 1, 1)] = &news[..] else {
        panic!("{news:?}");
    };
    assert_eq!((*slept, nick.as_str()), (3 * HOUR, "Пушок"));
    assert!(*lived > 0. && !hall.is_asleep() && hall.players() == 1);

    // Второго мир уже не ждёт: он не спал.
    let mut other = Cat::new(&ether, 3, 78, "Клёпа");
    let news = live(
        &ether,
        &mut hall,
        &mut [&mut cat, &mut other],
        200,
        NOON + 60,
    );
    assert_eq!(news, [News::Joined("Клёпа".into(), 2, 2)]);
    cat.visit.leave();
    let news = live(&ether, &mut hall, &mut [&mut other], 60, NOON + 70);
    assert_eq!(news, [News::Left("Пушок".into(), 1, 1)]);

    // Пять минут игры — и мир пора записать, хотя до рассвета ещё далеко.
    let news = live(&ether, &mut hall, &mut [&mut other], 5 * 60 * 60, NOON + 80);
    assert_eq!(news, [News::Save("прошло пять минут")]);
    assert!(hall.is_dirty());
    hall.save();
    assert!(!hall.is_dirty());

    other.visit.leave();
    let news = live(&ether, &mut hall, &mut [], 60, NOON + 400);
    let ends = [
        News::Left("Клёпа".into(), 2, 0),
        News::Slept,
        News::Save("последний котик вышел"),
    ];
    assert_eq!(news, ends);
    assert!(hall.is_asleep() && hall.repairs() == 0);
}

#[test]
fn a_trial_guest_plays_until_the_worlds_are_compared_and_leaves() {
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON - HOUR);
    let mut trial = Trial::new(ether.wire(2), Ether::address(1));
    let mut news = Vec::new();
    let end = (0..20 * 60).find_map(|step| {
        news.extend(hall.step(NOON + step / 60));
        let end = trial.step();
        ether.tick();
        end
    });
    let stay = end.expect("проба должна кончиться").unwrap();
    assert!(stay.world > 1000 && stay.repairs == 0, "{stay:?}");
    news.extend(live(&ether, &mut hall, &mut [], 60, NOON + 20));
    assert!(
        news.contains(&News::Joined("Проба".into(), 1, 1)),
        "{news:?}"
    );
    assert!(news.contains(&News::Left("Проба".into(), 1, 0)), "{news:?}");

    // Там, где мира нет, она не ждёт вечно.
    let mut trial = Trial::new(ether.wire(3), Ether::address(9));
    let end = (0..20 * 60).find_map(|_| {
        ether.tick();
        trial.step()
    });
    assert_eq!(end, Some(Err("мир не отвечает")));
}

fn folder(name: &str) -> PathBuf {
    for n in 0.. {
        let folder =
            std::env::temp_dir().join(format!("mur-server-{name}-{}-{n}", std::process::id()));
        match std::fs::create_dir(&folder) {
            Ok(()) => return folder,
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(error) => panic!("{error}"),
        }
    }
    unreachable!()
}

/// Сервер, каким его собирает `main.rs`, только за столом с бумагами никого: работаем за ним тут же.
struct Server {
    hall: Hall,
    vault: Vault,
    papers: Papers,
    office: Office,
    journal: Vec<String>,
}

impl Server {
    /// `common` — общая папка: модератор, запреты входа, созвездие, рисунки соседу. Мир лежит в ней же.
    fn new(hall: Hall, common: &Path, title: &str) -> Self {
        let folder = common.join(title);
        let vault = Vault::new(&folder, title).unwrap();
        let papers = Papers {
            world: vault.path().into(),
            stop: folder.join("server_stop"),
            started: SystemTime::now(),
            watch: None,
            links: None,
            heads: Heads::new(common),
            bans: Bans::open(common).unwrap(),
            diary: Diary::new(&folder, title),
        };
        Self {
            hall,
            vault,
            papers,
            office: Office::default(),
            journal: Vec::new(),
        }
    }

    fn step(&mut self, now: i64, clock: f64) -> Vec<News> {
        let (hall, office) = (&mut self.hall, &mut self.office);
        let news = hall.step(now);
        office.note(hall, news.clone(), now, clock);
        office.write(hall, &mut self.vault, now, clock);
        let reply = self.papers.work(office.errand(hall, now, clock));
        office.hand(hall, reply, clock);
        self.journal.append(&mut office.journal);
        news
    }

    /// Остановить. В ответе — журнал за всё время и записался ли мир.
    fn close(self, now: i64, clock: f64) -> (Vec<String>, io::Result<()>) {
        let Self {
            mut hall,
            mut vault,
            papers,
            office,
            mut journal,
        } = self;
        let desk = Desk::new(papers, Papers::work);
        let (last, saved) = office.close(&mut hall, &mut vault, desk, now, clock);
        journal.extend(last);
        (journal, saved)
    }
}

/// Взрослый потом прочтёт, чем был занят каждый котик, а мир о дневниках не знает.
#[test]
fn a_diary_is_written_when_the_cat_leaves_and_when_the_server_stops() {
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON);
    hall.keep_diaries();
    let mut anya = Cat::new(&ether, 2, 123_456_789, "Аня");
    let mut klyopa = Cat::new(&ether, 3, 78, "Клёпа");
    live(&ether, &mut hall, &mut [&mut anya, &mut klyopa], 100, NOON);
    // Аня скачет туда и обратно по четыре секунды, Клёпа стоит.
    for step in 0..40 * 60 {
        let is_right = step / 240 % 2 == 0;
        let keys = Keys {
            right: is_right,
            left: !is_right,
            jump: step % 60 < 20,
            ..Keys::default()
        };
        hall.step(NOON + 2 + step / 60);
        anya.step(
            Input {
                keys,
                ..Input::default()
            },
            Vec::new(),
        );
        klyopa.step(Input::default(), Vec::new());
        ether.tick();
    }
    anya.visit.leave();
    let news = live(&ether, &mut hall, &mut [&mut klyopa], 60, NOON + 42);
    let [News::Left(..), News::Played(played)] = &news[..] else {
        panic!("{news:?}");
    };
    assert_eq!((played.uid, &*played.nick), (123_456_789, "Аня"));
    assert_eq!((played.from, played.to), (NOON, NOON + 42));
    assert!((40..=43).contains(&played.seconds), "{played:?}");
    assert!(
        played.gist.starts_with("больше всего — ходил"),
        "{played:?}"
    );

    // Сервер выключают: у того, кто остался, тоже есть дневник.
    let rest = hall.end_sessions(NOON + 50);
    let [still] = &rest[..] else {
        panic!("{rest:?}");
    };
    assert_eq!((&*still.nick, &*still.gist), ("Клёпа", "стоял"));
    assert_eq!(hall.repairs(), 0);

    let folder = folder("diary");
    let diary = Diary::new(&folder, "Мурград");
    let line = diary.write(played).unwrap();
    assert!(line.starts_with("ДНЕВНИК: Аня — 0:4"), "{line}");
    diary.write(still).unwrap();
    let text = std::fs::read_to_string(diary.path()).unwrap();
    let rows: Vec<_> = text
        .lines()
        .map(|row| Variant::from_json(row).unwrap())
        .collect();
    let [first, second] = &rows[..] else {
        panic!("{text}");
    };
    assert_eq!(
        (first.text("who", ""), second.text("who", "")),
        ("Аня", "Клёпа")
    );
    assert_eq!(first.text("world", ""), "Мурград");
    assert_eq!(first.text("key", ""), Record::tag(123_456_789));
    assert_eq!((first.int("v", 0), first.int("from", 0)), (1, NOON));
    assert!(
        first.get("activity").unwrap().int("ходил", 0) > 20,
        "{text}"
    );
    // Номера профиля в файле нет: по метке его не узнать.
    assert!(!text.contains("123456789"));

    // Кто заглянул на миг, тот ещё не играл.
    let glance = Played {
        seconds: 29,
        ..Played::clone(played)
    };
    assert_eq!(diary.write(&glance), None);
    // Большой файл уходит в сторону, и начинается новый.
    std::fs::write(diary.path(), vec![b'\n'; 3 << 20]).unwrap();
    diary.write(played).unwrap();
    let old = folder.join("diary").join("sessions.jsonl.old");
    assert_eq!(std::fs::metadata(old).unwrap().len(), 3 << 20);
    assert_eq!(
        std::fs::read_to_string(diary.path())
            .unwrap()
            .lines()
            .count(),
        1
    );
    std::fs::remove_dir_all(folder).unwrap();
}

#[test]
fn a_restart_keeps_the_world_and_everyones_things() {
    let folder = folder("restart");
    let mut vault = Vault::new(&folder, "Мур-Глитч у моря").unwrap();
    assert_eq!(vault.path(), folder.join("Мур_Глитч_у_моря.mgw"));
    assert!(Vault::read(vault.path()).unwrap().is_none());

    let ether = Ether::new(Air::default());
    let mut old = hall(&ether, fresh(), NOON);
    let mut cat = Cat::new(&ether, 2, 77, "Пушок");
    live(&ether, &mut old, &mut [&mut cat], 200, NOON);
    // Котик выбросил всё из первой ячейки и отошёл: теперь он не новичок.
    let kit = cat.world().bag.slots[0];
    assert_ne!(kit, Stack::EMPTY);
    cat.step(
        Input::default(),
        vec![Command::ThrowFrom(Slot::Bag(0), 1000)],
    );
    let run = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..Input::default()
    };
    for _ in 0..120 {
        old.step(NOON);
        cat.step(run, Vec::new());
        ether.tick();
    }
    let place = cat.world().hero.position;

    // Просят остановиться: всем сказали, никого не пускают, а мир записан вместе с тем, кто ещё играет.
    old.warn("Сервер перезапускается.");
    let mut late = Cat::new(&ether, 3, 78, "Клёпа");
    cat.said.clear();
    live(&ether, &mut old, &mut [&mut cat, &mut late], 60, NOON);
    assert!(cat.said.contains(&"Сервер перезапускается.".to_string()));
    assert!(matches!(late.visit.status(), Status::Over(End::Refused(_))));
    vault.save(old.save(), NOON).unwrap();
    old.close();
    vault.finish().unwrap();
    live(&ether, &mut old, &mut [&mut cat], 3, NOON);
    assert_eq!(cat.visit.status(), Status::Over(End::Closed));

    let (save, _) = Vault::read(vault.path()).unwrap().unwrap();
    let mut world = GameWorld::open(save, PLAYER).unwrap();
    world.open_to_guests(Chat::Text);
    let ether = Ether::new(Air::default());
    let mut new = hall(&ether, world, NOON);
    let mut cat = Cat::new(&ether, 2, 77, "Пушок");
    live(&ether, &mut new, &mut [&mut cat], 200, NOON + HOUR);
    assert_eq!(cat.world().bag.slots[0], Stack::EMPTY);
    assert!(cat.world().hero.position.distance_to(place) < 200.);
    // Сервер остановили при нём, и отметка ухода — с той минуты: карточка скажет, что его не было час.
    let Some(GuestStory::Return(welcome)) = cat.world().guest_story() else {
        panic!("{:?}", cat.world().guest_story());
    };
    assert!((HOUR..HOUR + 5).contains(&welcome.seconds), "{welcome:?}");
    drop(vault);
    std::fs::remove_dir_all(&folder).unwrap();
}

#[test]
fn yesterday_stays_beside_today_and_a_bad_file_is_not_a_world() {
    let folder = folder("days");
    let mut vault = Vault::new(&folder, "Дом").unwrap();
    let world = fresh().save();
    let names = || -> Vec<String> {
        let files = std::fs::read_dir(folder.join("Дом.history")).unwrap();
        let mut names: Vec<String> = files
            .map(|file| file.unwrap().file_name().into_string().unwrap())
            .collect();
        names.sort();
        names
    };
    let now = std::time::SystemTime::now();
    let now = now.duration_since(std::time::UNIX_EPOCH).unwrap().as_secs() as i64;
    for _ in 0..2 {
        vault.save(world.clone(), now).unwrap();
    }
    vault.finish().unwrap();
    assert!(
        !folder.join("Дом.history").exists(),
        "за один день копий не бывает"
    );

    // Девять дней подряд: прошлых остаётся семь.
    let is_copy = |name: &&String| name.starts_with("Дом-20");
    for day in 1..=9 {
        vault.save(world.clone(), now + day * 24 * HOUR).unwrap();
        vault.finish().unwrap();
        let date = std::fs::metadata(vault.path()).unwrap().modified().unwrap();
        let file = std::fs::File::options()
            .append(true)
            .open(vault.path())
            .unwrap();
        let date = date + std::time::Duration::from_secs(day as u64 * 86_400);
        file.set_modified(date).unwrap();
    }
    assert_eq!(names().iter().filter(is_copy).count(), 7);

    // Черновик не должен менять старые копии. Здесь имитируем отдельный испорченный файл.
    std::fs::remove_file(vault.path()).unwrap();
    std::fs::write(vault.path(), b"mur").unwrap();
    assert_eq!(Vault::read(vault.path()).unwrap_err(), "файл повреждён");
    let prior = vault.path().with_extension("mgw.1800000000.bak");
    std::fs::write(&prior, b"pervaya").unwrap();
    let aside = vault.set_aside(NOON).unwrap();
    assert_eq!(std::fs::read(prior).unwrap(), b"pervaya");
    assert!(aside.ends_with("Дом.mgw.1800000000.1.bak") && aside.exists());
    assert!(Vault::read(vault.path()).unwrap().is_none());
    drop(vault);
    std::fs::remove_dir_all(&folder).unwrap();
}

/// После загрузки Rust-файла игрок снова получает свои вещи.
#[test]
fn a_saved_world_opens_with_the_things_of_everyone_who_played() {
    let mut world = fresh();
    world.join(guest(77, "Пушок"));
    world.pass_turn(0);
    world.bag.slots[5] = Stack::new(Item::BUTTON, 5);
    world.part(77);
    let file = save::encode(&world.save());
    let save = save::read(&file).unwrap();
    let players = save.data.get("players").and_then(Variant::as_dictionary);
    assert_eq!(players.unwrap().0.len(), 1);
    let mut world = GameWorld::open(save, PLAYER).unwrap();
    world.open_to_guests(Chat::Text);
    world.join(guest(77, "Пушок"));
    world.pass_turn(0);
    assert_eq!(world.bag.slots[5], Stack::new(Item::BUTTON, 5));
}

/// Игра на Godot брала для номера профиля и числа меньше нуля. Такой котик входит, как все, и находит то, что оставил в мире,
/// пока тот был на Godot.
#[test]
fn a_cat_whose_old_number_is_below_zero_comes_back_to_its_things() {
    const OLD: i64 = -1_234_567_890_123_456_789;
    let things = Stack::new(Item::BUTTON, 5);
    let mut world = fresh();
    world.join(guest(77, "Пушок"));
    world.pass_turn(0);
    world.bag.slots[5] = things;
    world.part(77);
    let mut data = world.save();
    let Some(Variant::Dictionary(players)) = data.get_mut("players") else {
        panic!("Пушка в файле нет");
    };
    players.0[0].0 = OLD.into();
    let mut world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    world.open_to_guests(Chat::Text);

    let profile = ConfigFile::parse(format!("[profile]\nuid={OLD}\n").as_bytes());
    let uid = Profile::read(&profile.unwrap()).uid;
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, world, NOON);
    let mut pushok = Cat::new(&ether, 2, uid, "Пушок");
    live(&ether, &mut hall, &mut [&mut pushok], 200, NOON);
    assert_eq!(pushok.visit.status(), Status::Playing);
    assert_eq!(pushok.world().bag.slots[5], things);
    assert!(pushok.world().has_been_here());

    // Вышел — и запись о нём в мире по-прежнему одна.
    pushok.visit.leave();
    live(&ether, &mut hall, &mut [], 60, NOON);
    let saved = hall.save().finish();
    let players = saved.get("players").and_then(Variant::as_dictionary);
    let uids: Vec<_> = players.unwrap().0.iter().map(|(uid, _)| uid).collect();
    assert_eq!(uids, [&Variant::Int(uid)]);
}

/// Мир из одиночной игры: рюкзак и двор хозяина ждут его, а не пробу и не подругу, которая зашла после него.
#[test]
fn a_world_from_the_game_finds_its_owner_among_the_guests() {
    let mut own = GameWorld::new(31337, Biome::Meadow, PLAYER);
    own.give_kit();
    own.bag.slots[20] = Stack::new(Item::BUTTON, 5);
    let (x, y) = cell_of(own.spawn);
    let mut cells = (3..40).map(|far| Cell { x: x + far, y });
    let chest = cells.find(|&cell| own.build(Machine::Chest, cell).is_ok());
    let chest = chest.unwrap();
    let file = save::decode(&save::encode(&own.save())).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    world.unix = NOON;
    assert!(world.await_settler(NOON - 3 * HOUR));
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Chat::Text);

    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, world, NOON - 3 * HOUR);
    let mut trial = Trial::new(ether.wire(2), Ether::address(1));
    let mut news = Vec::new();
    for step in 0..14 * 60 {
        news.extend(hall.step(NOON + step / 60));
        let _ = trial.step();
        ether.tick();
    }
    let is_settled = |news: &News| matches!(news, News::Settled(_));
    assert!(!news.iter().any(is_settled), "{news:?}");

    let mut mura = Cat::new(&ether, 3, 77, "Мура");
    let news = live(&ether, &mut hall, &mut [&mut mura], 120, NOON + 60);
    assert!(news.contains(&News::Settled("Мура".into())), "{news:?}");
    let mut pushok = Cat::new(&ether, 4, 78, "Пушок");
    let news = live(
        &ether,
        &mut hall,
        &mut [&mut mura, &mut pushok],
        1300,
        NOON + 70,
    );
    assert!(!news.iter().any(is_settled), "{news:?}");
    let button = |cat: &mut Cat| cat.world().bag.count_of(Item::BUTTON);
    assert_eq!((button(&mut mura), button(&mut pushok)), (5, 0));
    let Some(GuestStory::Return(welcome)) = mura.world().guest_story() else {
        panic!("хозяйку не встретили");
    };
    assert_eq!(welcome.seconds, 3 * HOUR + 60);
    assert!(welcome.farm[0].words.contains("переехал на сервер"));
    let world = mura.world();
    let owner = |world: &GameWorld| {
        let i = world.building_at(chest)?;
        world.buildings[i].chest.as_ref()?.owner
    };
    assert_eq!(owner(world), Some(77));
    assert_eq!(owner(hall.world()), Some(77));
    assert_eq!(hall.repairs(), 0);
}

#[test]
fn two_empty_restarts_keep_the_original_rest_and_do_not_grow_the_world_twice() {
    let folder = folder("sleep");
    let mut vault = Vault::new(&folder, "Сон").unwrap();
    assert!(
        Vault::new(&folder, "Другой").is_err(),
        "на папку один хранитель"
    );
    let ether = Ether::new(Air::default());
    let since = NOON - 3 * HOUR;
    let mut game = hall(&ether, fresh(), since);
    for now in [NOON - HOUR, NOON] {
        assert!(live(&ether, &mut game, &mut [], 5, now).is_empty());
        vault.save(game.save(), now).unwrap();
        vault.finish().unwrap();
        let (saved, at) = Vault::read(vault.path()).unwrap().unwrap();
        assert_eq!(at, since, "срок считают от ухода, не от перезапуска");
        assert!(saved.data.get("server_slept_at").is_none());
        let mut world = GameWorld::open(saved, PLAYER).unwrap();
        world.open_to_guests(Chat::Text);
        game = hall(&ether, world, at);
    }
    let mut cat = Cat::new(&ether, 2, 77, "Мура");
    let news = live(&ether, &mut game, &mut [&mut cat], 200, NOON);
    assert!(
        matches!(news.first(), Some(News::Woke { slept, lived }) if *slept == 3 * HOUR && *lived > 0.)
    );
    assert!(game.save().finish().get("server_slept_at").is_none());
    assert!(live(&ether, &mut game, &mut [&mut cat], 60, NOON + 5).is_empty());
    drop(vault);
    std::fs::remove_dir_all(folder).unwrap();
}

/// Сервер отмечает, что жив. По отметке, а без неё по файлу мира видно, сколько он простоял.
#[test]
fn a_living_server_leaves_a_stamp_beside_the_world() {
    let folder = folder("stamp");
    let vault = Vault::new(&folder, "Дом").unwrap();
    let stamp = folder.join("Дом.alive");
    assert_eq!(vault.alive_at(vault.path()), 0, "ни мира, ни отметки");
    mark_alive(vault.path(), NOON);
    assert_eq!(vault.alive_at(vault.path()), NOON);

    // Чужому файлу, из которого взяли мир, эта отметка ни о чём не говорит, а испорченная — никакому.
    let other = folder.join("чужой.sav");
    std::fs::write(&other, "мир").unwrap();
    let written = vault.alive_at(&other);
    assert!((now() - 60..=now() + 60).contains(&written));
    std::fs::write(&stamp, "вчера").unwrap();
    assert_eq!(vault.alive_at(vault.path()), 0);
    std::fs::copy(&other, vault.path()).unwrap();
    assert!(vault.alive_at(vault.path()) >= written);
    drop(vault);
    std::fs::remove_dir_all(folder).unwrap();
}

/// Хозяин не вернулся за сто дней. Мир всё это время спал, и вышедший срок находит первый, кто его разбудил.
#[test]
fn a_farm_without_its_cat_becomes_everyones_and_the_journal_knows() {
    let ether = Ether::new(Air::default());
    let mut world = fresh();
    world.unix = NOON;
    let anna = world.join(guest(77, "Аня"));
    world.pass_turn(anna);
    let (x, y) = cell_of(world.hero.position);
    let mut lots = (2..40).map(|right| Cell { x: x + right, y });
    let cell = lots.find(|&lot| world.build(Machine::Chest, lot).is_ok());
    let cell = cell.expect("рядом есть место для сундука");
    world.hero.position = world.hero.position.offset(64., 0.);
    world.part(77);
    let mut hall = hall(&ether, world, NOON);
    let mut boris = Cat::new(&ether, 2, 78, "Борис");
    let news = live(
        &ether,
        &mut hall,
        &mut [&mut boris],
        200,
        NOON + 101 * 24 * HOUR,
    );
    assert!(news.contains(&News::Freed("Аня".into(), 1)), "{news:?}");
    let told = "Хозяйство котика Аня стало общим: его можно разобрать и построить своё.";
    assert!(
        boris.said.iter().any(|words| words == told),
        "{:?}",
        boris.said
    );
    let chest = boris.world().building_at(cell).unwrap();
    assert!(boris.world().can_take(chest));

    // Опоздала — прочтёт об этом один раз, и у обоих мир один.
    let mut anna = Cat::new(&ether, 3, 77, "Аня");
    let now = NOON + 101 * 24 * HOUR + 60;
    live(&ether, &mut hall, &mut [&mut boris, &mut anna], 400, now);
    let Some(GuestStory::Return(welcome)) = anna.world().guest_story() else {
        panic!("{:?}", anna.world().guest_story());
    };
    assert!(welcome.farm[0].words.contains("твоё хозяйство стало общим"));
    assert_eq!(hall.repairs(), 0);
}

/// Сервер с модератором и котики в гостях.
struct Watched {
    ether: Ether,
    server: Server,
    /// Папка модератора.
    folder: PathBuf,
    cats: Vec<Cat>,
    steps: u32,
}

impl Watched {
    fn now(&self) -> i64 {
        NOON + i64::from(self.steps / 60)
    }

    fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            self.steps += 1;
            let (now, clock) = (self.now(), f64::from(self.steps) / 60.);
            self.server.step(now, clock);
            for cat in &mut self.cats {
                cat.step(Input::default(), Vec::new());
            }
            self.ether.tick();
        }
    }

    fn say(&mut self, who: usize, words: &str) {
        let words = Command::Say(Words::Text(Line::new(words)));
        self.cats[who].step(Input::default(), vec![words]);
    }

    /// Служба жива и ответила: `verdicts` — как в `lines.json`.
    fn answer(&self, verdicts: &str) {
        let alive = self.now();
        let text = format!(r#"{{"alive":{alive},"hold":true,"verdicts":[{verdicts}]}}"#);
        std::fs::write(self.folder.join("lines.json"), text).unwrap();
    }
}

#[test]
fn own_words_pass_the_censor_before_anyone_hears_them() {
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON);
    hall.keep_text();
    let root = folder("censor");
    let watch = Moderation::open(Mode::Act, &root, "Мурград", NOON).unwrap();
    let folder = watch.folder().to_owned();
    let mut server = Server::new(hall, &root, "Мурград");
    server.papers.watch = Some(watch);
    let cats = [(2, 77, "Мура"), (3, 78, "Пушок")];
    let cats = cats.map(|(wire, uid, nick)| Cat::new(&ether, wire, uid, nick));
    let mut room = Watched {
        ether,
        server,
        folder,
        cats: cats.into(),
        steps: 0,
    };
    room.live(300);
    room.answer("");
    room.live(200);

    // Пушок обижает. Пока цензор думает, этого не слышит никто, потом все слышат одно и то же мурчание.
    let bad = "уходи, с тобой никто не играет";
    room.say(1, bad);
    room.live(60);
    assert!(room.cats.iter().all(|cat| cat.heard.is_empty()));
    room.answer(r#"{"n":1,"v":"bad","category":"bullying","confidence":0.9}"#);
    room.live(60);
    let heard = [(78, purr(bad))];
    assert!(room.cats.iter().all(|cat| cat.heard == heard));
    let told = |cat: &Cat| cat.said.iter().any(|said| said == NOTE_LINE);
    assert_eq!([told(&room.cats[0]), told(&room.cats[1])], [false, true]);
    let judged = |line: &&String| line.starts_with("МОДЕРАТОР:");
    assert_eq!(room.server.journal.iter().filter(judged).count(), 1);

    // На мурчание можно пожаловаться, а взрослый прочтёт, что было сказано на самом деле.
    let report = Report {
        on: 78,
        reason: Reason::Rude,
        words: purr(bad),
    };
    room.cats[0].visit.report(&report);
    room.live(30);
    let reports = std::fs::read_to_string(room.folder.join("reports.jsonl")).unwrap();
    assert!(reports.contains(bad) && reports.contains("\"n\":1"));

    // Цензор замолчал — свой текст закрыт у всех, и у того, кто вошёл только что. Вернулся — открыт.
    room.live(16 * 60);
    let late = Cat::new(&room.ether, 4, 79, "Клёпа");
    room.cats.push(late);
    room.live(200);
    let rests = |room: &mut Watched| {
        let worlds = room.cats.iter_mut().map(Cat::world);
        worlds
            .map(|world| world.is_text_resting())
            .collect::<Vec<_>>()
    };
    assert_eq!(rests(&mut room), [true; 3]);
    room.say(0, "ау");
    room.live(200);
    assert!(room.cats.iter().all(|cat| cat.heard.len() < 2));
    room.answer("");
    room.live(200);
    assert_eq!(rests(&mut room), [false; 3]);
    room.say(0, "ау");
    room.live(30);
    room.answer(r#"{"n":2,"v":"ok"}"#);
    room.live(30);
    let last = (77, "ау".to_string());
    assert!(room.cats.iter().all(|cat| cat.heard.last() == Some(&last)));
    assert_eq!(room.server.hall.repairs(), 0);
    drop(room);
    std::fs::remove_dir_all(root).unwrap();
}

#[test]
fn a_report_is_checked_against_what_the_server_heard() {
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, fresh(), NOON);
    let mut mura = Cat::new(&ether, 2, 77, "Мура");
    let mut pushok = Cat::new(&ether, 3, 78, "Пушок");
    live(&ether, &mut hall, &mut [&mut mura, &mut pushok], 300, NOON);
    pushok.step(
        Input::default(),
        vec![Command::Say(Words::Text(Line::new("отдай кирку")))],
    );
    live(
        &ether,
        &mut hall,
        &mut [&mut mura, &mut pushok],
        60,
        NOON + 5,
    );
    let report = |on: i64, reason: Reason, words: &str| Report {
        on,
        reason,
        words: words.into(),
    };
    let complaints = |news: Vec<News>| {
        let mut complaints: Vec<Complaint> = news
            .into_iter()
            .filter_map(|news| match news {
                News::Report(complaint) => Some(complaint),
                _ => None,
            })
            .collect();
        complaints.sort_by_key(|complaint| complaint.from);
        complaints
    };
    mura.visit.report(&report(78, Reason::Rude, "отдай кирку"));
    // Слов, которых Мура не говорила, в жалобе не будет. На себя и на того, кого тут нет, не жалуются.
    pushok
        .visit
        .report(&report(77, Reason::Other, "Мура сказала гадость"));
    pushok
        .visit
        .report(&report(78, Reason::Other, "отдай кирку"));
    pushok
        .visit
        .report(&report(99, Reason::Scare, "отдай кирку"));
    let news = live(
        &ether,
        &mut hall,
        &mut [&mut mura, &mut pushok],
        60,
        NOON + 10,
    );
    assert_eq!(
        complaints(news),
        [
            Complaint {
                from: 77,
                from_nick: "Мура".into(),
                on: 78,
                on_nick: "Пушок".into(),
                reason: Reason::Rude,
                said: Some((0, "отдай кирку".into())),
            },
            Complaint {
                from: 78,
                from_nick: "Пушок".into(),
                on: 77,
                on_nick: "Мура".into(),
                reason: Reason::Other,
                said: None,
            },
        ]
    );
    // На того же второй раз за пять минут: первая уже записана. Пушок вышел, но его слова сервер помнит.
    mura.visit.report(&report(78, Reason::Scare, "отдай кирку"));
    pushok.visit.leave();
    let news = live(&ether, &mut hall, &mut [&mut mura], 120, NOON + 20);
    assert!(complaints(news).is_empty());
    mura.visit.report(&report(78, Reason::Scare, "отдай кирку"));
    let news = live(&ether, &mut hall, &mut [&mut mura], 60, NOON + 400);
    let complaints = complaints(news);
    assert_eq!(complaints.len(), 1);
    assert_eq!(
        (complaints[0].on_nick.as_str(), complaints[0].said.clone()),
        ("Пушок", Some((0, "отдай кирку".to_string())))
    );
}

#[path = "hall/alone.rs"]
mod alone;
#[path = "hall/fence.rs"]
mod fence;
#[path = "hall/heads.rs"]
mod heads;
#[path = "hall/office.rs"]
mod office;
#[path = "hall/universe.rs"]
mod universe;

const MURGRAD: &str = include_str!("../../../worlds/murgrad.json");
const SPACE: &str = include_str!("../../../worlds/kosmosklon.json");

fn found(text: &str) -> GameWorld {
    let mut world = WorldFile::read(text).unwrap().found(31337, PLAYER);
    world.take_purse(Purse::default(), 7);
    world
}

/// Сервер созвездия: мир с портом и его карточка в общей папке.
fn port(ether: &Ether, folder: &Path, wire: u8, id: &str, mut world: GameWorld) -> Server {
    let title = if id == "murgrad" {
        "Мурград"
    } else {
        "Космосклон"
    };
    world.open_to_guests(Chat::Text);
    // Новички появляются у дверцы котолёта.
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    world.spawn = center((pad.x, pad.y)).offset(0., -4.);
    let own = Own {
        id: WorldId::named(id).unwrap(),
        name: title.into(),
        biome: world.land.biome,
        port: 24640 + u16::from(wire),
        hosts: Vec::new(),
        seats: 8,
    };
    let links = Links::open(folder, own, now()).unwrap();
    let mut hall = Hall::new(world, Host::serve(ether.wire(wire), title, 8), now());
    hall.hold_door();
    let mut server = Server::new(hall, folder, title);
    server.papers.links = Some(links);
    server.office = Office::new(true);
    server
}

fn now() -> i64 {
    let since = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
    since.unwrap().as_secs() as i64
}

/// Котик садится в котолёт одного сервера, и другой узнаёт в нём гостя с рейса.
#[test]
fn a_cat_flies_from_one_server_to_another() {
    let folder = std::env::temp_dir().join(format!("mur-flight-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&folder);
    let ether = Ether::new(Air::default());
    let mut home = port(&ether, &folder, 1, "murgrad", found(MURGRAD));
    let mut snow = port(&ether, &folder, 9, "kosmosklon", found(SPACE));
    let mut cat = Cat::new(&ether, 2, 77, "Мура");
    let mut clock = 0.;
    let mut live = |cat: &mut Cat, input: Input, deeds: &[Command], steps: u32| {
        let mut news = Vec::new();
        for step in 0..steps {
            clock += 1. / 60.;
            news.extend(home.step(now(), clock));
            news.extend(snow.step(now(), clock));
            let deeds = deeds.iter().filter(|_| step == 0);
            cat.step(input, deeds.cloned().collect());
            ether.tick();
        }
        news
    };
    let still = Input::default();
    live(&mut cat, still, &[], 240);
    assert!(cat.world().is_port(), "сервер не рассказал о соседе");

    // Билет — брёвна из рюкзака новичка.
    let store = Command::StoreCargo { sent: false };
    live(&mut cat, still, &[store], 30);
    live(&mut cat, still, &[Command::BuildRocket], 30);
    let hold = |cat: &mut Cat| cat.world().voyage.rocket.as_ref().unwrap().hold;
    assert_eq!(hold(&mut cat), WorldId::named("kosmosklon").map(Into::into));

    // В кабину, к красной кнопке, десять секунд отсчёта и три — до середины полёта.
    let touch = Input {
        touch: true,
        ..still
    };
    live(&mut cat, touch, &[], 6);
    live(&mut cat, still, &[], 30);
    let [left, right] = [true, false].map(|left| Input {
        keys: Keys {
            left,
            right: !left,
            ..Keys::default()
        },
        ..still
    });
    let is_at = |world: &GameWorld, kind: Fixture| {
        let (room, at) = (world.room().unwrap(), world.hero.position);
        let thing = room.thing_near(at).filter(|_| !room.leads_out(at));
        thing.is_some_and(|(thing, _)| thing.kind == kind)
    };
    // Уголь из рюкзака новичка — в трюм, он полетит следом.
    let coal = |slot: &Stack| slot.item == Item::COAL;
    let coal = cat.world().bag.slots.iter().position(coal);
    let coal = coal.expect("в наборе новичка есть уголь");
    let stack = cat.world().bag.slots[coal];
    live(&mut cat, still, &[Command::Select(coal)], 10);
    for (way, kind) in [(left, Fixture::Hold), (right, Fixture::Button)] {
        for _ in 0..400 {
            if is_at(cat.world(), kind) {
                break;
            }
            live(&mut cat, way, &[], 1);
        }
        live(&mut cat, still, &[], 20);
        live(&mut cat, touch, &[], 6);
    }
    assert_eq!(cat.world().voyage.hold_of(77), [stack]);
    let news = live(&mut cat, still, &[], 14 * 60);
    let flew = news.iter().find_map(|item| match item {
        News::Flew(uid, nick, to, _) => Some((*uid, nick.as_str(), to.as_str())),
        _ => None,
    });
    assert_eq!(flew, Some((77, "Мура", "kosmosklon")));
    let flight = folder.join("rust").join("flights").join("77.json");
    assert!(flight.exists());
    let has_cargo = news.iter().any(|item| matches!(item, News::Opened(_)));
    assert!(has_cargo, "груз прилетел раньше котика и ждёт его в трюме");

    // Игра уходит с прежнего сервера и стучится в соседний.
    cat.visit.leave();
    let mut there = Cat::at(&ether, 3, 9, 77, "Мура");
    let news = live(&mut there, still, &[], 300);
    let landed = news.iter().find_map(|item| match item {
        News::Landed(_, nick, from) => Some((nick.as_str(), from.as_str())),
        _ => None,
    });
    assert_eq!(landed, Some(("Мура", "Мурград")), "{news:?}");
    assert!(!flight.exists(), "рейс использован");
    let story = there.world().chronicle.pages("", true).next().unwrap().1;
    assert_eq!(story, ["Рейс из мира «Мурград»: Мура"]);
    assert_eq!(there.world().voyage.hold_of(77), [stack]);
    let mut said = there.said.iter();
    assert!(said.any(|line| line.contains("твой груз: 1 стопка")));
    snow.close(now(), clock).1.unwrap();
    let mut left = std::fs::read_dir(folder.join("rust/cargo/kosmosklon")).unwrap();
    assert!(
        left.next().is_none(),
        "груз забрали, и записи о нём больше нет"
    );
    let _ = std::fs::remove_dir_all(&folder);
}

/// Сколько такой вещи лежит в сундуке на этой клетке.
fn stock(world: &GameWorld, cell: Cell, item: Item) -> u32 {
    let chest = world.building_at(cell).unwrap();
    world.buildings[chest].count_of(item)
}

fn put(world: &mut GameWorld, cell: Cell, item: Item, count: u32) {
    let chest = world.building_at(cell).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    let same = slots.iter_mut().filter(|slot| slot.item == item);
    same.for_each(|slot| *slot = Stack::EMPTY);
    let mut free = slots.iter_mut().filter(|slot| slot.is_empty());
    *free.next().unwrap() = Stack::new(item, count);
}

/// Почтовая ракета одного сервера везёт посылку соседу другого, и тот доплачивает хозяину почты своим излишком.
#[test]
fn a_rocket_brings_a_parcel_to_another_server() {
    let folder = std::env::temp_dir().join(format!("mur-post-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&folder);
    let ether = Ether::new(Air::default());

    // У соседа «Космосклона» пропали огоньки, а угля с избытком.
    let mut there = found(SPACE);
    let mut cells = there.buildings.iter().map(|building| building.cell);
    let post = cells.find(|&cell| there.is_keeper_post(cell)).unwrap();
    let store = Cell {
        x: post.x + 1,
        ..post
    };
    put(&mut there, store, Item::EMBER, 0);
    put(&mut there, store, Item::COAL, 70);
    let trade = Trade {
        keeper: "Иней".into(),
        asks: vec![(Item::EMBER, 4)],
        gives: vec![(Item::COAL, 30)],
    };

    // Почта Муры в небе над Мурградом. Заказ уже на доске, товар — в сундуке, скоро рассвет.
    let mut here = found(MURGRAD);
    (here.uid, here.sower.nick) = (77, "Мура".into());
    let [pad, chest] = [100, 102].map(|x| Cell { x, y: 13 });
    for x in 95..=105 {
        for y in 8..14 {
            here.set_tile(x, y, Tile::AIR.0);
        }
        here.set_tile(x, 14, Tile::STEEL.0);
    }
    here.build(Machine::Chest, chest).unwrap();
    here.build(Machine::Mail, pad).unwrap();
    here.sisters = vec![Sister {
        id: WorldId::named("kosmosklon").unwrap(),
        name: "Космосклон".into(),
        biome: Biome::Snow,
        hosts: Vec::new(),
        port: 1,
        players: 0,
        seats: 8,
        rests: None,
        trade: trade.clone(),
        news: Default::default(),
    }];
    here.clock.time = 0.2;
    for _ in 0..60 {
        here.play(Input::default());
    }
    put(&mut here, chest, Item::EMBER, 3);
    put(&mut here, chest, Item::COAL, 2);
    here.clock.time = 0.03;
    // Дальше за миром присматривает сторож, а Мура войдёт сама.
    (here.uid, here.sower.nick) = (0, String::new());

    let mut home = port(&ether, &folder, 1, "murgrad", here);
    let mut snow = port(&ether, &folder, 9, "kosmosklon", there);
    let mut cat = Cat::new(&ether, 2, 77, "Мура");
    let mut clock = 0.;
    let mut news = Vec::new();
    let mut said = String::new();
    while !said.contains("доплатил") {
        clock += 1. / 60.;
        assert!(clock < 60., "плата не пришла: {news:?}");
        news.extend(home.step(now(), clock));
        news.extend(snow.step(now(), clock));
        cat.step(Input::default(), Vec::new());
        said.extend(cat.said.drain(..));
        ether.tick();
    }
    let barter = Barter {
        item: Item::COAL,
        count: 10,
        fish: 2,
    };
    let sent = news.iter().filter_map(|item| match item {
        News::Posted(to, load) => Some((to.as_str(), load)),
        _ => None,
    });
    let parcel = Load::Parcel {
        nick: "Мура".into(),
        goods: (Item::EMBER, 3),
        back: Some((77, barter)),
    };
    let payment = Load::Payment(77, Pay::Goods(Item::COAL, 10));
    let sent: Vec<_> = sent.collect();
    assert_eq!(sent, [("kosmosklon", &parcel), ("murgrad", &payment)]);
    let words = "Мир «Космосклон» доплатил за посылку: Уголь × 10. Ищи у почтовой площадки.";
    assert!(said.contains(words), "{said}");

    let there = snow.hall.world();
    assert_eq!(stock(there, store, Item::EMBER), 3);
    assert_eq!(stock(there, store, Item::COAL), 60);
    assert_eq!(stock(home.hall.world(), chest, Item::COAL), 10);
    assert_eq!(home.hall.repairs(), 0, "мир гостьи сошёлся с сервером");
    let left = Trade {
        asks: vec![(Item::EMBER, 1)],
        gives: vec![(Item::COAL, 20)],
        ..trade
    };
    assert_eq!(snow.hall.trade(), Some(left));
    for server in [home, snow] {
        server.close(now(), clock).1.unwrap();
    }
    for to in ["murgrad", "kosmosklon"] {
        let mut left = std::fs::read_dir(folder.join("rust/parcels").join(to)).unwrap();
        assert!(left.next().is_none(), "записи розданы и стёрты");
    }
    let _ = std::fs::remove_dir_all(&folder);
}
