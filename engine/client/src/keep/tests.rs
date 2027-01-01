//! Медленный диск: поручение лежит у писаря, а игра идёт дальше. Остальные проверки клиента смотрят в файл сразу, и там
//! писарь пишет на месте.
use crate::{flights, scene::Trip, worlds, Action, Device};
use mur_glitch_core::{
    campaign::{Chapter, Station},
    godot::Variant,
    hero::Hurt,
    math::Vec2,
    terrain::Biome,
    world::{save, GameWorld},
};
use mur_glitch_net::{
    ether::{Air, Ether},
    PORT,
};
use std::{
    fs::{self, File},
    thread::sleep,
    time::{Duration, Instant},
};

/// Мир, который уже лежит на диске.
fn begin(name: &str) -> Trip {
    let mut trip = Trip::new(name, Device::Keys);
    trip.app.toggle_atlas();
    trip.press(Action::Enter);
    trip.app.quick_save();
    assert!(trip.app.file.is_file() && !trip.app.first_write);
    trip
}

/// То же, а дальше диск не отвечает, пока его не отпустят.
fn slow(name: &str) -> Trip {
    let mut trip = begin(name);
    trip.app.clerk.is_slow = true;
    trip
}

fn world(trip: &mut Trip) -> &mut GameWorld {
    trip.scene().map_to_save()
}

/// Рассвело. Возвращает новый день.
fn dawn(trip: &mut Trip) -> i64 {
    world(trip).clock.day += 1;
    trip.live(0.05);
    world(trip).clock.day
}

fn earn(trip: &mut Trip, fish: i64) {
    let purse = &mut world(trip).purse;
    purse.fish = purse.fish.map(|now| now + fish);
}

/// Диск ответил, и игра это услышала.
fn release(trip: &mut Trip) {
    trip.app.clerk.release();
    trip.live(0.05);
}

fn on_disk(trip: &Trip) -> GameWorld {
    let player = worlds::player(&trip.app.profile, Device::Keys);
    worlds::open(&trip.app.file, player).unwrap()
}

fn fish(trip: &Trip) -> i64 {
    let purse = worlds::purse(&trip.app.worlds, &trip.app.profile);
    purse.fish.unwrap()
}

#[test]
fn the_morning_does_not_wait_for_a_slow_disk() {
    let mut trip = slow("keep-dawn");
    let old = fs::read(&trip.app.file).unwrap();
    let day = dawn(&mut trip);
    let at_dawn = world(&mut trip).clock.seconds;
    trip.live(2.);
    assert!(trip.app.clerk.is_busy() && world(&mut trip).clock.seconds > at_dawn + 1.);
    assert!(fs::read(&trip.app.file).unwrap() == old);

    release(&mut trip);
    assert!(!trip.app.clerk.is_busy());
    // В файле мир на рассвете, а не тот, что был, когда диск ответил.
    let saved = on_disk(&trip);
    assert_eq!(saved.clock.day, day);
    assert!(saved.clock.seconds <= at_dawn);
    let file = trip.app.version.as_ref().unwrap();
    assert!(file.unchanged(&trip.app.file));
    let history = trip.app.worlds.join("history");
    let history = history.join(trip.app.file.file_name().unwrap());
    let copy = fs::read(history.join(format!("d{day}.mgw"))).unwrap();
    assert!(copy == file.bytes(), "рассвет лёг и в историю");
}

#[test]
fn every_fish_is_written_though_the_clerk_is_busy() {
    let mut trip = slow("keep-fish");
    let start = fish(&trip);
    for more in [5, 7] {
        earn(&mut trip, more);
        trip.live(0.1);
    }
    assert_eq!(fish(&trip), start);
    trip.app.clerk.release();
    assert_eq!(fish(&trip), start + 5);
    // Вернулся — и сразу берёт следующее.
    trip.live(0.05);
    assert!(trip.app.clerk.is_busy() && trip.app.purse_ahead);
    release(&mut trip);
    assert_eq!(fish(&trip), start + 12);
    assert!(!trip.app.clerk.is_busy() && trip.app.purse_ahead);

    // Пока он писал рыбок, игрок попросил сохранить мир: сохранит следом и скажет, когда всё ляжет.
    earn(&mut trip, 1);
    trip.live(0.05);
    trip.app.quick_save();
    assert!(trip.app.due.button);
    release(&mut trip);
    assert!(!trip.app.due.button && trip.app.clerk.is_busy());
    release(&mut trip);
    assert_eq!(fish(&trip), start + 13);
    assert!(!trip.app.purse_ahead && !trip.app.clerk.is_busy());
}

#[test]
fn what_another_window_changed_the_game_settles_itself() {
    let mut trip = slow("keep-windows");
    dawn(&mut trip);
    let mut other = on_disk(&trip);
    other.clock.day += 40;
    let other = save::encode(&other.save());
    fs::write(&trip.app.file, &other).unwrap();
    release(&mut trip);
    assert!(trip.said("Мир не записался"));
    assert!(fs::read(&trip.app.file).unwrap() == other);

    // Рассвело и в соседнем окне: рыбки за оба утра целы.
    let mut trip = slow("keep-dawns");
    let start = fish(&trip);
    earn(&mut trip, 3);
    world(&mut trip).purse.paid.insert("dawn_22_0".into(), 2);
    trip.live(0.05);
    fs::write(trip.app.worlds.join("purse.txt"), "3\ndawn_11_0 2\n").unwrap();
    release(&mut trip);
    assert_eq!(fish(&trip), start + 6);
    assert_eq!(world(&mut trip).purse.fish, Some(start + 6));
    assert!(!trip.app.purse_pending);
}

#[test]
fn leaving_and_reloading_wait_for_the_clerk() {
    let mut trip = slow("keep-leave");
    let start = fish(&trip);
    dawn(&mut trip);
    earn(&mut trip, 3);
    world(&mut trip).clock.day += 1;
    let day = world(&mut trip).clock.day;
    trip.app.leave();
    assert!(trip.app.in_menu() && !trip.app.clerk.is_busy());
    assert_eq!((on_disk(&trip).clock.day, fish(&trip)), (day, start + 3));

    let mut trip = slow("keep-reload");
    let day = dawn(&mut trip);
    // День не прожит, а уже позади: F9 вернёт рассвет, которого на диске ещё нет.
    world(&mut trip).clock.day += 1;
    for down in [true, false, true, false] {
        trip.app.reload_key(down);
    }
    assert_eq!(world(&mut trip).clock.day, day);
    assert!(!trip.app.clerk.is_busy());
}

#[test]
fn the_clerk_does_not_bring_back_a_finished_life() {
    let mut trip = Trip::new("keep-life", Device::Keys);
    trip.app.toggle_atlas();
    trip.app.one_life = true;
    trip.press(Action::Enter);
    trip.app.quick_save();
    trip.app.clerk.is_slow = true;
    dawn(&mut trip);
    let own = trip.app.worlds.clone();
    assert!(trip.app.clerk.is_busy() && worlds::list(&own, None).len() == 1);
    let hero = &mut world(&mut trip).hero;
    hero.invuln = 0.;
    assert!(hero.strike(500., Vec2::default(), Hurt::Shadow));
    trip.live(1.);
    assert!(!trip.app.clerk.is_busy() && worlds::list(&own, None).is_empty());
}

#[test]
fn a_new_world_gets_a_free_name() {
    let mut trip = Trip::new("keep-first", Device::Keys);
    trip.app.toggle_atlas();
    trip.press(Action::Enter);
    trip.app.clerk.is_slow = true;
    let name = trip.app.file.clone();
    trip.app.quick_save();
    assert!(trip.app.first_write && !name.exists() && !trip.said("Игра сохранена"));
    // Пока писарь упаковывал мир, имя занял кто-то другой.
    fs::create_dir_all(&trip.app.worlds).unwrap();
    fs::write(&name, b"other").unwrap();
    release(&mut trip);
    assert!(trip.app.file != name && !trip.app.first_write && trip.said("Игра сохранена"));
    assert_eq!(on_disk(&trip).land.seed, world(&mut trip).land.seed);
    assert_eq!(fs::read(name).unwrap(), b"other");
}

#[test]
fn deeds_of_a_chapter_wait_their_turn() {
    let mut trip = Trip::new("keep-chapter", Device::Keys);
    trip.press(Action::Enter);
    let journal = flights::path(&trip.app.worlds, Chapter::Postcard);
    trip.app.clerk.is_slow = true;
    trip.skip_to(0, &[Station::Table]);
    trip.live(0.05);
    trip.skip_to(1, &[]);
    trip.live(0.05);
    assert!(trip.app.clerk.is_busy() && !journal.exists());
    let stage = |trip: &Trip| on_disk(trip).mission.unwrap().stage;
    release(&mut trip);
    assert_eq!(stage(&trip), 0);
    release(&mut trip);
    assert_eq!(stage(&trip), 1);
    assert!(!trip.app.clerk.is_busy() && trip.app.version.is_some());
}

/// Рекорд батута и новая птица ждут своей очереди, ложатся разом и не теряются, если уйти.
#[test]
fn notes_for_the_profile_wait_too() {
    let sorry = "Альбом не записался";
    let kept = |trip: &Trip| worlds::profile(&trip.app.worlds, None);
    let mut trip = slow("keep-jots");
    dawn(&mut trip);
    for best in [6, 9] {
        trip.app
            .jot("play", "trampoline_best", Variant::Int(best), "");
    }
    trip.app.jot("birds", "snow", true.into(), sorry);
    trip.live(0.05);
    release(&mut trip);
    // Мир записан, писарь взял заметки.
    assert!(trip.app.clerk.is_busy() && trip.app.jots.is_empty());
    assert_eq!(kept(&trip).jump_best, 0);
    release(&mut trip);
    assert_eq!(kept(&trip).jump_best, 9);
    assert!(kept(&trip).album.has(Biome::Snow));
    trip.app
        .jot("play", "trampoline_best", Variant::Int(12), "");
    trip.app.leave();
    assert_eq!(kept(&trip).jump_best, 12);

    // Профиль не читается — его не трогаем, а игроку говорим.
    let mut trip = slow("keep-jots-broken");
    let settings = trip.app.worlds.join("settings.cfg");
    fs::write(&settings, "[birds\n").unwrap();
    trip.app.jot("birds", "snow", true.into(), sorry);
    trip.live(0.05);
    release(&mut trip);
    assert!(trip.said(sorry) && !trip.app.clerk.is_busy());
    assert_eq!(fs::read_to_string(settings).unwrap(), "[birds\n");
}

/// Обычный мир, вещь под курсором, глава и мир с друзьями: в файле ровно то, что записала бы сама игра.
#[test]
fn the_clerk_writes_what_the_game_would() {
    let ether = Ether::new(Air {
        delay: 1,
        jitter: 0,
        loss: 0,
    });
    let setups: [(&str, &dyn Fn(&mut Trip)); 4] = [
        ("plain", &|_| ()),
        ("hand", &|trip| {
            trip.press(Action::Bag);
            let world = world(trip);
            world.hand = std::mem::take(&mut world.bag.slots[0]);
            assert!(!world.hand.is_empty());
        }),
        ("chapter", &|trip| {
            trip.app.begin_flight(Chapter::Postcard);
            trip.scene().touched = true;
        }),
        ("friends", &|trip| {
            trip.scene().invite(ether.wire(1), PORT);
            trip.live(0.2);
        }),
    ];
    for (name, setup) in setups {
        let mut trip = begin(&format!("keep-same-{name}"));
        setup(&mut trip);
        trip.app.quick_save();
        let clerk = trip.app.version.as_ref().unwrap().bytes().to_vec();
        trip.app.store().unwrap();
        let game = trip.app.version.as_ref().unwrap().bytes();
        assert!(clerk == game, "{name}");
        assert_eq!(on_disk(&trip).land.seed, world(&mut trip).land.seed);
    }
}

#[test]
fn frames_go_on_while_the_thread_writes() {
    let mut trip = begin("keep-thread");
    trip.app.clerk.is_apart = true;
    let lock = trip.app.worlds.join("worlds.lock");
    let lock = File::options().write(true).open(lock).unwrap();
    lock.try_lock().unwrap();
    let day = dawn(&mut trip);
    assert!(trip.app.clerk.is_busy());
    drop(lock);
    let start = Instant::now();
    while trip.app.clerk.is_busy() {
        assert!(start.elapsed() < Duration::from_secs(60));
        sleep(Duration::from_millis(2));
        trip.app.advance(17);
    }
    assert_eq!(on_disk(&trip).clock.day, day);
}
