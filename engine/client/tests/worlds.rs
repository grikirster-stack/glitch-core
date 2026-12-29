//! Миры игрока из версии на Godot: какие видно в атласе и как они открываются.
use mur_episode::{Action, App, HEIGHT, WIDTH};
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    world::save::{decode, encode},
};
use std::{
    fs::{self, File},
    path::Path,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

const RELEASE: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");
const OLD: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.20.0.sav");

/// Файл, который записали столько минут назад.
fn write(folder: &Path, name: &str, data: &[u8], minutes: u64) {
    let path = folder.join(name);
    fs::write(&path, data).unwrap();
    let time = SystemTime::now() - Duration::from_secs(60 * minutes);
    let file = File::options().write(true).open(path).unwrap();
    file.set_modified(time).unwrap();
}

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

/// Файл сервера читается целиком, но правила мира не позволяют войти в него.
fn unplayable_worlds(dir: &Path) {
    let own = dir.join("worlds");
    let godot = dir.join("app_userdata/Мур-Глитч");
    fs::create_dir_all(&own).unwrap();
    fs::create_dir_all(&godot).unwrap();
    let mut server = LegacySave::read(RELEASE).unwrap();
    server.data.set("world_pack", "[world]");
    write(&own, "server.mgw", &encode(&server.data), 1);
    write(&godot, "save_1.sav", b"GCSV", 2);
    write(&godot, "save_2.sav", &newer(), 3);
}

/// Мир, который записала игра новее этой: версия стоит сразу за словом GCSV.
fn newer() -> Vec<u8> {
    let mut file = RELEASE.to_vec();
    file[4] += 1;
    file
}

#[test]
fn continue_enters_the_newest_world_that_can_be_opened() {
    let dir = std::env::temp_dir().join(format!("mur-continue-{}", std::process::id()));
    unplayable_worlds(&dir);
    let saves = dir.join("app_userdata");
    let godot = saves.join("Мур-Глитч");
    write(&godot, "save_3.sav", RELEASE, 4);
    let mut older = LegacySave::read(RELEASE).unwrap();
    let seed = older.summary().seed;
    older.data.set("seed", seed + 1);
    write(&dir.join("worlds"), "older.mgw", &encode(&older.data), 5);

    let mut app = App::open(&dir).unwrap().with_saves(saves).at_menu();
    // «Продолжить» идёт за «Играть», миром дня и свободной игрой.
    for _ in 0..3 {
        press(&mut app, Action::Down);
    }
    press(&mut app, Action::Enter);
    let state = app.summary();
    assert!(state.starts_with(&format!("world={seed} ")), "{state}");
    assert!(fs::read(godot.join("save_3.sav")).unwrap() == RELEASE);
    assert!(!dir.join("worlds/3.mgw").exists());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn menu_starts_a_new_world_when_no_save_can_be_opened() {
    let dir = std::env::temp_dir().join(format!("mur-no-continue-{}", std::process::id()));
    unplayable_worlds(&dir);
    let mut app = App::open(&dir)
        .unwrap()
        .with_saves(dir.join("app_userdata"))
        .at_menu();
    press(&mut app, Action::Enter);
    let state = app.summary();
    assert!(state.starts_with("world="), "{state}");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn own_worlds_come_first_and_open_where_the_hero_stood() {
    let dir = std::env::temp_dir().join(format!("mur-own-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let (now, before) = (saves.join("Мур-Глитч"), saves.join("ГЛИТЧ-КОРЕ"));
    fs::create_dir_all(&now).unwrap();
    fs::create_dir_all(&before).unwrap();
    write(&now, "save_s_Замок.sav", RELEASE, 5);
    write(&now, "save_1.sav", b"GCSV", 10);
    write(&before, "save_1.sav", OLD, 15);
    // Другой край той же игры, файл теста, отложенная копия и профиль — не миры игрока.
    write(&now, "save_1@snow.sav", RELEASE, 1);
    write(&now, "save_1~t77.sav", RELEASE, 1);
    write(&now, "save_1.sav.1766000000.bak", RELEASE, 1);
    write(&now, "profile.cfg", b"", 1);

    let mut app = App::open(&dir).unwrap().with_saves(saves);
    press(&mut app, Action::Atlas);
    let castle = app.summary();
    assert!(castle.starts_with("own=0 day=1 seed="), "{castle}");
    let mut map = vec![0; WIDTH * HEIGHT];
    app.render(&mut map);

    // Из файла, который не открылся, в мир не попасть.
    press(&mut app, Action::Right);
    let damaged = app.summary();
    assert!(damaged.contains("Файл повреждён"), "{damaged}");
    let mut page = map.clone();
    app.render(&mut page);
    assert!(page != map);
    press(&mut app, Action::Enter);
    app.pointer(0, 320, 180, true);
    app.pointer(0, 320, 180, false);
    assert_eq!(app.summary(), damaged);
    // Мир из самых первых версий стоит в том же ряду.
    press(&mut app, Action::Right);
    let old = LegacySave::read(OLD).unwrap().summary();
    let line = format!("own=2 day={} seed={} ", old.day, old.seed);
    assert!(app.summary().starts_with(&line), "{}", app.summary());
    press(&mut app, Action::Right);
    assert_eq!(app.summary(), castle);

    // Котик там, где его оставили, куда бы ни коснулись карты.
    let save = LegacySave::read(RELEASE).unwrap();
    let hero = save.data.get("player").and_then(|player| player.get("pos"));
    let Some(&Variant::Vector2([x, y])) = hero else {
        panic!("место героя {hero:?}");
    };
    app.pointer(0, 100, 120, true);
    app.pointer(0, 100, 120, false);
    let place = format!(" x={} y={} ", x as i32, y as i32);
    assert!(app.summary().starts_with("world="));
    assert!(app.summary().contains(&place), "{}{place}", app.summary());
    let mut frame = map.clone();
    app.advance(100);
    app.render(&mut frame);
    assert!(frame != map);
    press(&mut app, Action::Atlas);
    assert_eq!(app.summary(), castle);

    // За последним сидом атлас снова показывает свои миры.
    for page in [
        "seed=31337 biome=0",
        "seed=4242 biome=0",
        "seed=12345 biome=0",
    ] {
        press(&mut app, Action::Place);
        assert_eq!(app.summary(), page);
    }
    press(&mut app, Action::Place);
    assert_eq!(app.summary(), castle);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn look_skills_and_quick_row_come_from_the_profile() {
    let dir = std::env::temp_dir().join(format!("mur-profile-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let folder = saves.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let enter = |profile: &str| {
        write(&folder, "profile.cfg", profile.as_bytes(), 1);
        let mut app = App::open(&dir).unwrap().with_saves(saves.clone());
        press(&mut app, Action::Atlas);
        press(&mut app, Action::Enter);
        app.advance(100);
        let mut frame = vec![0; WIDTH * HEIGHT];
        app.render(&mut frame);
        (app.summary(), frame)
    };
    // Прямоугольник кадра: котик стоит посередине, быстрый ряд внизу.
    let part = |frame: &[u32], (x, y): (usize, usize), (w, h): (usize, usize)| -> Vec<u32> {
        let rows = frame.chunks(WIDTH).skip(y).take(h);
        rows.flat_map(|row| row[x..x + w].to_vec()).collect()
    };
    let cat = |frame: &[u32]| part(frame, (300, 160), (40, 40));
    let row = |frame: &[u32]| part(frame, (170, 310), (300, 50));

    let (summary, usual) = enter("");
    assert!(summary.contains(" hp=100 "), "{summary}");
    // «Крепкий котик» третьего уровня.
    let (summary, strong) = enter("[skills]\nlevels=48\n");
    assert!(summary.contains(" hp=145 "), "{summary}");
    assert!(cat(&strong) == cat(&usual) && row(&strong) == row(&usual));
    let (_, dressed) = enter("[profile]\nlook=835\n");
    assert!(cat(&dressed) != cat(&usual) && row(&dressed) == row(&usual));
    let (_, wide) = enter("[access]\nhotbar=6\n");
    assert!(cat(&wide) == cat(&usual) && row(&wide) != row(&usual));
    fs::remove_dir_all(dir).unwrap();
}

/// Котик копает землю под лапами, пока что-нибудь не окажется в рюкзаке.
fn dig(app: &mut App) {
    let before = app.summary();
    app.pointer(0, 320, 205, true);
    (0..16).for_each(|_| app.advance(250));
    app.pointer(0, 0, 0, false);
    assert_ne!(app.summary(), before);
}

#[test]
fn world_of_the_godot_version_goes_on_in_a_copy() {
    let dir = std::env::temp_dir().join(format!("mur-copy-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let folder = saves.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    write(&folder, "save_s_Замок.sav", RELEASE, 5);
    write(&folder, "save_s_Замок@snow.sav", OLD, 7);
    let mut app = App::open(&dir).unwrap().with_saves(saves);
    press(&mut app, Action::Atlas);
    let castle = app.summary();
    press(&mut app, Action::Enter);
    dig(&mut app);
    let left = app.summary();
    press(&mut app, Action::Atlas);

    // Первой теперь стоит копия, сохранение игры осталось каким было.
    assert_eq!(app.summary(), castle);
    let copy = dir.join("worlds").join("s_Замок.mgw");
    let first = fs::read(&copy).unwrap();
    assert!(fs::read(folder.join("save_s_Замок.sav")).unwrap() == RELEASE);
    // Край, из которого улетел котолёт, ждёт и в копии.
    let parks = decode(&first).unwrap().data;
    let snow = parks.get("parks").and_then(|parks| parks.get("snow"));
    assert_eq!(snow.and_then(Variant::as_bytes), Some(OLD));
    // И помнит, с каких пор: его файл записали семь минут назад.
    let since = parks.get("parked").unwrap().int("snow", 0);
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
    let waits = now.as_secs() as i64 - since;
    assert!((420..600).contains(&waits), "{waits}");
    press(&mut app, Action::Enter);
    assert_eq!(app.summary(), left);
    dig(&mut app);
    let left = app.summary();
    app.pause().unwrap();
    assert!(fs::read(&copy).unwrap() != first);
    press(&mut app, Action::Atlas);

    // Из сохранения можно начать ещё раз, прежняя копия от этого не пропадёт.
    press(&mut app, Action::Right);
    assert_eq!(app.summary(), castle.replace("own=0", "own=1"));
    press(&mut app, Action::Enter);
    dig(&mut app);
    press(&mut app, Action::Atlas);
    assert!(dir.join("worlds").join("s_Замок_2.mgw").exists());
    press(&mut app, Action::Right);
    press(&mut app, Action::Enter);
    assert_eq!(app.summary(), left);
    fs::remove_dir_all(dir).unwrap();
}

fn godot_workshop() -> Vec<u8> {
    // У слота из релиза оставляем заголовок GCSV с версией, меняем только настройки мира.
    let mut save = LegacySave::read(RELEASE).unwrap();
    let game = save.data.get_mut("game").unwrap();
    game.set("creative", true);
    game.set("clock_mode", 0_i64);
    let raw = save.data.encode();
    let mut original = RELEASE[..8].to_vec();
    original.extend((raw.len() as u32).to_le_bytes());
    original.extend(mur_glitch_core::godot::zstd::compress(&raw));
    original
}

#[test]
fn workshop_slot_opens_a_godot_world_then_keeps_using_its_local_copy() {
    let dir = std::env::temp_dir().join(format!("mur-creative-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let folder = saves.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let original = godot_workshop();
    let old = "save_s_Мастерская_1.sav";
    write(&folder, old, &original, 5);
    let copy = dir.join("worlds/s_Мастерская_1.mgw");
    // Свежий редактор останавливает часы днём. После ночи включаем ход часов.
    for mode in [3, 0] {
        let mut app = App::open(&dir).unwrap().with_saves(saves.clone());
        press(&mut app, Action::Atlas);
        press(&mut app, Action::WorkshopClock);
        press(&mut app, Action::Enter);
        assert!(app.summary().starts_with("world="));
        assert!(copy.is_file());
        assert!(app.editing());
        press(&mut app, Action::WorkshopClock);
        press(&mut app, Action::Atlas);
        let saved = decode(&fs::read(&copy).unwrap()).unwrap();
        assert_eq!(saved.data.get("game").unwrap().int("clock_mode", -1), mode);
        assert!(fs::read(folder.join(old)).unwrap() == original);
    }
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn changing_only_the_workshop_clock_creates_and_updates_a_copy() {
    let dir = std::env::temp_dir().join(format!("mur-clock-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let folder = saves.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let original = godot_workshop();
    write(&folder, "save_s_Часы.sav", &original, 5);

    // Сначала открывается слот Godot, после перезапуска первой идёт его копия с ночью.
    let copy = dir.join("worlds").join("s_Часы.mgw");
    for mode in [3, 0] {
        let mut app = App::open(&dir).unwrap().with_saves(saves.clone());
        press(&mut app, Action::Atlas);
        press(&mut app, Action::Enter);
        assert!(app.summary().starts_with("world="));
        assert!(app.editing());
        press(&mut app, Action::WorkshopClock);
        press(&mut app, Action::Atlas);

        let saved = decode(&fs::read(&copy).unwrap()).unwrap();
        assert!(saved.summary().creative);
        let game = saved.data.get("game").unwrap();
        assert_eq!(game.int("clock_mode", -1), mode);
        assert_eq!(game.float("time_of_day", -1.0), 0.85);
        assert!(fs::read(folder.join("save_s_Часы.sav")).unwrap() == original);
    }
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn repeated_exits_and_imports_never_drop_an_unwritten_world() {
    let dir = std::env::temp_dir().join(format!("mur-full-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    // Вместо папки миров лежит файл: записать в неё ничего нельзя.
    fs::write(dir.join("worlds"), b"").unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Enter);
    dig(&mut app);
    let world = app.summary();
    assert!(app.pause().is_err());
    press(&mut app, Action::Atlas);
    assert_eq!(app.summary(), world, "мир ещё открыт");
    press(&mut app, Action::Atlas);
    assert_eq!(
        app.summary(),
        world,
        "повторное нажатие тоже пробует записать"
    );
    for _ in 0..2 {
        app.receive(RELEASE, "Замок.sav");
        assert_eq!(app.summary(), world, "импорт не сбросил открытый мир");
    }
    fs::remove_file(dir.join("worlds")).unwrap();
    press(&mut app, Action::Atlas);
    assert!(app.summary().starts_with("own=0 day=1"));
    press(&mut app, Action::Enter);
    assert_eq!(app.summary(), world, "можно вернуться к добыче");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn damaged_world_explains_itself_in_the_atlas() {
    let dir = std::env::temp_dir().join(format!("mur-damaged-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    fs::create_dir(dir.join("worlds")).unwrap();
    fs::write(dir.join("worlds").join("meadow_7.mgw"), b"MGRW\x01").unwrap();
    press(&mut app, Action::Atlas);
    assert_eq!(app.summary(), "own=0 day=0 Файл повреждён");
    fs::remove_dir_all(dir).unwrap();
}

/// Файл для друга, как его пишет `SaveFiles.pack_bundle`.
fn bundle(title: &str, main: &[u8], parks: &[(&str, &[u8])]) -> Vec<u8> {
    let mut body = Variant::Nil;
    body.set("title", title);
    body.set("main", main);
    let mut lands = Variant::Nil;
    for (biome, file) in parks {
        lands.set(biome, *file);
    }
    body.set("parks", lands);
    let mut file = b"GCPK".to_vec();
    file.extend(1u32.to_le_bytes());
    file.extend(body.encode());
    file
}

#[test]
fn world_from_a_friend_becomes_own() {
    let dir = std::env::temp_dir().join(format!("mur-friend-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    // Файл пришёл, пока игрок был в эпизоде: сразу показываем мир в атласе.
    let friend = bundle("Замок Барсика", RELEASE, &[("snow", OLD)]);
    app.receive(&friend, "world.mursave");
    let castle = app.summary();
    assert!(castle.starts_with("own=0 day=1 seed="), "{castle}");
    let saved = dir.join("worlds").join("s_Замок_Барсика.mgw");
    let tree = decode(&fs::read(&saved).unwrap()).unwrap().data;
    assert_eq!(tree.text("title", ""), "Замок Барсика");
    // Край, куда летал котолёт, едет вместе с миром.
    let snow = tree.get("parks").unwrap().get("snow");
    assert_eq!(snow.and_then(Variant::as_bytes), Some(OLD));

    // Второй раз тот же файл — ещё один мир. Безымянному имя даёт файл.
    app.receive(&friend, "world.mursave");
    assert!(dir.join("worlds").join("s_Замок_Барсика_2.mgw").exists());
    let nameless = bundle("", RELEASE, &[]);
    app.receive(&nameless, "мир_7_день_3.mursave");
    assert!(dir.join("worlds").join("s_мир_7_день_3.mgw").exists());

    // Файл принесли прямо в открытый мир: он записывается и уступает место новому.
    press(&mut app, Action::Enter);
    dig(&mut app);
    let left = app.summary();
    app.receive(RELEASE, "castle.sav");
    assert_eq!(app.summary(), castle);
    let files = || {
        let worlds = dir.join("worlds");
        assert!(worlds.join("purse.txt").is_file());
        assert!(worlds.join("purse.lock").is_file());
        let mut names: Vec<_> = fs::read_dir(worlds)
            .unwrap()
            .map(|file| file.unwrap().path())
            .collect();
        names.sort();
        names
    };
    let expected = files();
    assert_eq!(
        expected
            .iter()
            .filter(|p| p.extension().is_some_and(|ext| ext == "mgw"))
            .count(),
        4
    );
    assert!(dir.join("worlds/history").is_dir());
    assert!(dir.join("worlds/worlds.lock").is_file());
    assert_eq!(
        expected.len(),
        8,
        "четыре мира, история, кошелёк и две блокировки"
    );
    press(&mut app, Action::Right);
    press(&mut app, Action::Enter);
    assert_eq!(app.summary(), left);
    press(&mut app, Action::Atlas);

    // Чужой файл, испорченный и слишком новый мир ничего не меняют.
    let page = app.summary();
    let mut before = vec![0; WIDTH * HEIGHT];
    app.render(&mut before);
    for file in [b"PNG".as_slice(), &friend[..40], &newer(), b""] {
        app.receive(file, "что-то.png");
        assert_eq!(app.summary(), page);
        let mut refused = before.clone();
        app.render(&mut refused);
        assert!(refused != before, "игрок видит отказ");
    }
    assert_eq!(files(), expected);
    fs::remove_dir_all(dir).unwrap();
}
