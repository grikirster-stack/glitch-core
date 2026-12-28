//! Мастерские глазами игрока в атласе. Состояние мира проверяем по файлу между входами.
use mur_episode::{Action, App, Button, Device, Gamepad, Screen, HEIGHT, WIDTH};
use mur_glitch_core::{
    editor::workshop_seed,
    terrain::Biome,
    world::{save::decode, GameWorld},
};
use std::{fs, path::Path};

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

fn tap(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

fn enter_seed(app: &mut App, text: &str) {
    press(app, Action::Down);
    assert!(app.naming());
    for ch in text.chars() {
        app.type_name(ch);
    }
    app.type_name('\r');
    assert!(!app.naming());
}

fn frame(app: &App) -> Vec<u32> {
    let mut image = vec![0; WIDTH * HEIGHT];
    app.render(&mut image);
    image
}

fn check_clock(path: &Path, mode: i64, time: f64) {
    let saved = decode(&fs::read(path).unwrap()).unwrap();
    let game = saved.data.get("game").unwrap();
    assert_eq!(game.int("clock_mode", -1), mode);
    assert_eq!(game.float("time_of_day", -1.), time);
}

fn world_pack(path: &Path) -> String {
    let saved = decode(&fs::read(path).unwrap()).unwrap();
    saved.data.text("world_pack", "").to_owned()
}

#[test]
fn keyboard_creates_the_chosen_land_and_resumes_it_after_restart() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-keys-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Place);
    press(&mut app, Action::Right);
    assert_eq!(app.summary(), "seed=4242 biome=1");
    let atlas = frame(&app);
    app.key(Action::WorkshopClock, true);
    app.key(Action::WorkshopClock, true);
    app.key(Action::WorkshopClock, false);
    assert!(frame(&app) != atlas);
    press(&mut app, Action::Close);
    assert!(frame(&app) == atlas);

    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Right);
    press(&mut app, Action::Down);
    assert!(app.naming());
    app.type_name('9');
    assert!(app.back());
    assert!(!app.naming());
    app.key(Action::Save, true);
    assert!(app.naming());
    app.type_name('ы');
    app.key(Action::Save, false);
    app.type_name('\r');
    assert!(!app.naming());
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("world=4242 biome=1 "));
    // Слот уже занят, даже пока игрок ничего не построил.
    let file = dir.join("worlds/s_Мастерская_2.mgw");
    let saved = decode(&fs::read(&file).unwrap()).unwrap().summary();
    assert!(saved.creative);
    assert_eq!(saved.title, "Мастерская 2");
    assert_eq!(saved.seed, 4242);
    assert_eq!(saved.biome, "snow");
    assert!(world_pack(&file).is_empty());
    assert!(app.editing());
    // В редакторе уже день. Ночь, часы пошли, утро.
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    check_clock(&file, 1, 0.10);
    drop(app);

    // На другой карте выбрали ровный холст. У занятого слота остались рельеф, снег и утро.
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Place);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Up);
    press(&mut app, Action::Up);
    enter_seed(&mut app, "Клубок");
    press(&mut app, Action::Use);
    tap(&mut app, 320, 166);
    assert!(app.summary().starts_with("world=4242 biome=1 "));
    assert!(app.editing());
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    check_clock(&file, 2, 0.42);
    assert!(world_pack(&file).is_empty());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn flat_canvas_survives_restart_and_a_different_choice_for_new_worlds() {
    let dir = std::env::temp_dir().join(format!("mur-flat-keys-{}", std::process::id()));
    let worlds = dir.join("worlds");
    fs::create_dir_all(&worlds).unwrap();
    fs::write(
        worlds.join("settings.cfg"),
        "[access]\nkeys={\"use\": 88, \"take\": 69}\n",
    )
    .unwrap();
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    assert_eq!(app.logical(b'X'), Some(b'E'));
    let meadow = frame(&app);
    for _ in Biome::ALL {
        press(&mut app, Action::Up);
    }
    assert!(frame(&app) == meadow);
    press(&mut app, Action::Up);
    enter_seed(&mut app, "123456789012");
    let ordinary = frame(&app);
    app.key(Action::Use, true);
    app.key(Action::Use, true);
    app.key(Action::Use, false);
    assert!(frame(&app) != ordinary);
    press(&mut app, Action::Use);
    assert!(frame(&app) == ordinary);
    press(&mut app, Action::Use);
    press(&mut app, Action::Enter);
    let file = worlds.join("s_Мастерская_1.mgw");
    let pack = world_pack(&file);
    assert_eq!(
        decode(&fs::read(&file).unwrap()).unwrap().summary().seed,
        123_456_789_012
    );
    assert_eq!(pack, GameWorld::flat_text(Biome::Snow));
    assert!(app.editing());
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    drop(app);

    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("world=123456789012 biome=1 "));
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    check_clock(&file, 2, 0.42);
    assert_eq!(world_pack(&file), pack);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn another_number_is_short_even_after_a_long_one() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-roll-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    enter_seed(&mut app, "123456");
    press(&mut app, Action::Bag);
    press(&mut app, Action::Enter);
    assert!(app.editing());
    let file = dir.join("worlds/s_Мастерская_1.mgw");
    let saved = decode(&fs::read(file).unwrap()).unwrap().summary();
    assert!((1..=99_999).contains(&saved.seed));
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn play_uses_the_selected_workshop_and_the_first_available_map_name() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-play-{}", std::process::id()));
    let worlds = dir.join("worlds");
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Right);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Right);
    let seed = workshop_seed("Клубок").unwrap();
    enter_seed(&mut app, "Клубок");
    press(&mut app, Action::Use);
    press(&mut app, Action::Enter);
    assert!(app.editing());
    press(&mut app, Action::WorkshopClock); // В мастерской оставим ночь.
    press(&mut app, Action::Atlas);

    let original = worlds.join("s_Мастерская_2.mgw");
    let first = worlds.join("s_Моя_карта.mgw");
    let second = worlds.join("save_s_Моя_карта_2.sav");
    let third = worlds.join("s_Моя_карта_3.mgw");
    fs::write(&first, b"other").unwrap();
    fs::write(&second, b"old").unwrap();
    let page = app.summary();
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Place); // В первом слоте играть пока не на чем.
    assert_eq!(app.summary(), page);
    assert!(!worlds.join("s_Мастерская_1.mgw").exists());
    assert!(!third.exists());
    press(&mut app, Action::Right);
    press(&mut app, Action::Place);
    assert!(app.summary().starts_with(&format!("world={seed} biome=1 ")));
    assert!(!app.editing());
    let saved = decode(&fs::read(&third).unwrap()).unwrap();
    assert!(!saved.summary().creative);
    assert_eq!(saved.summary().seed, seed);
    assert_eq!(saved.summary().title, "Моя карта 3");
    let game = saved.data.get("game").unwrap();
    assert!(game.flag("handmade", false));
    assert_eq!(game.int("day_number", 0), 1);
    assert_eq!(game.int("clock_mode", -1), 0);
    assert_eq!(world_pack(&third), GameWorld::flat_text(Biome::Snow));

    let before = fs::read(&original).unwrap();
    app.quick_save();
    assert!(fs::read(&original).unwrap() == before);
    assert!(decode(&before).unwrap().summary().creative);
    check_clock(&original, 3, 0.85);
    assert_eq!(world_pack(&original), world_pack(&third));

    // Пока выбирали слот, кончились имена для проб. Godot оставляет открытым редактор.
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Right);
    let copy = fs::read(&third).unwrap();
    for n in 4..=99 {
        fs::write(worlds.join(format!("s_Моя_карта_{n}.mgw")), b"other").unwrap();
    }
    press(&mut app, Action::Place);
    assert!(app.editing());
    assert!(fs::read(&third).unwrap() == copy);
    assert_eq!(fs::read(first).unwrap(), b"other");
    assert_eq!(fs::read(second).unwrap(), b"old");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn full_card_hides_the_canvas_button() {
    let dir = std::env::temp_dir().join(format!("mur-flat-full-{}", std::process::id()));
    let worlds = dir.join("worlds");
    fs::create_dir_all(&worlds).unwrap();
    for i in 1..=3 {
        fs::write(worlds.join(format!("s_Мастерская_{i}.mgw")), b"MGRW").unwrap();
    }
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    let atlas = frame(&app);
    press(&mut app, Action::WorkshopClock);
    let full = frame(&app);
    press(&mut app, Action::Up);
    press(&mut app, Action::Down);
    press(&mut app, Action::Bag);
    assert!(!app.naming());
    assert!(full != atlas);
    press(&mut app, Action::Use);
    tap(&mut app, 410, 287);
    assert!(frame(&app) == full);
    tap(&mut app, 320, 287);
    assert!(frame(&app) == atlas);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn gamepad_moves_between_slots_without_turning_atlas_pages() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-pad-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    let page = app.summary();
    let push = |app: &mut App, button: Button| {
        let pad = Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        };
        app.gamepad(pad);
        app.gamepad(pad);
        app.gamepad(Gamepad::default());
    };
    push(&mut app, Button::LeftStick);
    push(&mut app, Button::Right);
    push(&mut app, Button::B);
    assert_eq!(app.summary(), page);
    assert!(!dir.join("worlds/s_Мастерская_2.mgw").exists());
    push(&mut app, Button::LeftStick);
    push(&mut app, Button::Right);
    push(&mut app, Button::Left);
    push(&mut app, Button::Up);
    push(&mut app, Button::RightStick);
    push(&mut app, Button::Down);
    assert!(app.naming());
    push(&mut app, Button::A); // Первая кнопка — цифра 1.
    push(&mut app, Button::Right);
    push(&mut app, Button::A);
    push(&mut app, Button::Start);
    assert!(!app.naming());
    push(&mut app, Button::X);
    push(&mut app, Button::A);
    assert!(app.summary().starts_with("world=12 biome=1 "));
    assert!(app.editing());
    let file = dir.join("worlds/s_Мастерская_1.mgw");
    assert_eq!(world_pack(&file), GameWorld::flat_text(Biome::Snow));
    press(&mut app, Action::Atlas);
    push(&mut app, Button::LeftStick);
    push(&mut app, Button::Y);
    assert!(!app.editing());
    assert!(app.summary().starts_with("world=12 biome=1 "));
    assert_eq!(
        world_pack(&dir.join("worlds/s_Моя_карта.mgw")),
        world_pack(&file)
    );
    assert!(!dir.join("worlds/s_Моя_карта_2.mgw").exists());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn phone_requires_a_new_touch_and_keeps_the_map_and_buttons_behind_the_card() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-touch-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap().with_device(Device::Touch);
    let size = app.fit(Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    });
    assert_eq!(size, (800, 360));
    // На широком телефоне атлас начинается на 80 пикселей правее края кадра.
    let left = 80;
    tap(&mut app, left + 545, 29);
    let page = app.summary();
    for (x, y) in [(47, 40), (47, 40), (140, 166)] {
        app.pointer(0, left + x, y, true);
    }
    app.pointer(0, left + 140, 166, false);
    assert_eq!(app.summary(), page);
    // Карта, знаки цвета и кнопка выбора файла.
    for (x, y) in [(14, 150), (359, 58), (606, 240)] {
        tap(&mut app, left + x, y);
    }
    assert!(!app.asks_file());
    assert!(app.back());
    assert_eq!(app.summary(), page);
    assert!(!dir.join("worlds/s_Мастерская_1.mgw").exists());

    tap(&mut app, left + 47, 40);
    tap(&mut app, left + 140, 287);
    assert_eq!(app.summary(), page);
    tap(&mut app, left + 47, 40);
    tap(&mut app, left + 140, 84);
    tap(&mut app, left + 534, 84);
    tap(&mut app, left + 336, 84);
    assert!(app.naming());
    tap(&mut app, left + 41, 114);
    tap(&mut app, left + 555, 321);
    assert!(!app.naming());
    app.pointer(0, left + 410, 287, true);
    app.pointer(0, left + 410, 287, true);
    app.pointer(0, left + 410, 287, false);
    tap(&mut app, left + 500, 166);
    assert!(app.summary().starts_with("world=1 biome=1 "));
    assert!(app.editing());
    let file = dir.join("worlds/s_Мастерская_3.mgw");
    assert_eq!(world_pack(&file), GameWorld::flat_text(Biome::Snow));
    press(&mut app, Action::Atlas);
    let page = app.summary();
    app.pointer(0, left + 47, 40, true);
    app.pointer(0, left + 500, 199, true);
    app.pointer(0, left + 500, 199, false);
    assert_eq!(app.summary(), page);
    tap(&mut app, left + 500, 199);
    assert!(app.summary().starts_with("world=1 biome=1 "));
    assert!(!app.editing());
    assert_eq!(
        world_pack(&dir.join("worlds/s_Моя_карта.mgw")),
        world_pack(&file)
    );
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn damaged_ordinary_and_newly_occupied_slots_are_left_alone() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-old-{}", std::process::id()));
    let worlds = dir.join("worlds");
    let godot = dir.join("app_userdata");
    let folder = godot.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    fs::create_dir_all(&worlds).unwrap();
    let old = folder.join("save_s_Мастерская_1.sav");
    let ordinary = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");
    fs::write(&old, ordinary).unwrap();
    let damaged = worlds.join("s_Мастерская_2.mgw");
    fs::write(&damaged, b"MGRW").unwrap();

    let mut app = App::open(&dir).unwrap().with_saves(godot);
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Place);
    let page = app.summary();
    press(&mut app, Action::WorkshopClock);
    for y in [166, 199] {
        for x in [140, 320] {
            let before = frame(&app);
            tap(&mut app, x, y);
            assert_eq!(app.summary(), page);
            assert!(frame(&app) != before, "игрок видит причину отказа");
        }
    }
    assert!(!worlds.join("s_Моя_карта.mgw").exists());
    assert!(fs::read(&old).unwrap() == ordinary);
    assert!(!worlds.join("s_Мастерская_1.mgw").exists());
    assert_eq!(fs::read(&damaged).unwrap(), b"MGRW");
    // Удалённый файл показывали как «Продолжить». Новую игру это нажатие не создаёт.
    fs::remove_file(&damaged).unwrap();
    tap(&mut app, 320, 166);
    assert_eq!(app.summary(), page);
    assert!(!damaged.exists());

    // Третий слот показывали свободным, но другое окно успело его занять.
    let mut other = App::open(&dir).unwrap();
    press(&mut other, Action::Atlas);
    press(&mut other, Action::Place);
    press(&mut other, Action::WorkshopClock);
    tap(&mut other, 500, 166);
    press(&mut other, Action::WorkshopClock);
    press(&mut other, Action::Atlas);
    let third = worlds.join("s_Мастерская_3.mgw");
    check_clock(&third, 3, 0.85);
    let before = fs::read(&third).unwrap();
    tap(&mut app, 500, 166);
    assert_eq!(app.summary(), page);
    assert!(fs::read(&third).unwrap() == before);
    assert!(app.back());
    assert_eq!(app.summary(), page);
    fs::remove_dir_all(dir).unwrap();
}
