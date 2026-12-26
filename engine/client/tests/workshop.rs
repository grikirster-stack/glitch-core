//! Мастерские глазами игрока в атласе. Состояние мира проверяем по файлу между входами.
use mur_episode::{Action, App, Button, Device, Gamepad, Screen, HEIGHT, WIDTH};
use mur_glitch_core::world::save::decode;
use std::{fs, path::Path};

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

fn tap(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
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
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("world=4242 biome=1 "));
    // Слот уже занят, даже пока игрок ничего не построил.
    let file = dir.join("worlds/s_Мастерская_2.mgw");
    let saved = decode(&fs::read(&file).unwrap()).unwrap().summary();
    assert!(saved.creative);
    assert_eq!(saved.title, "Мастерская 2");
    assert_eq!(saved.seed, 4242);
    assert_eq!(saved.biome, "snow");
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    check_clock(&file, 1, 0.10);
    drop(app);

    // С другой карты открыли занятый слот. Остались и снег, и утро.
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Place);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    press(&mut app, Action::WorkshopClock);
    tap(&mut app, 320, 166);
    assert!(app.summary().starts_with("world=4242 biome=1 "));
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Atlas);
    check_clock(&file, 2, 0.42);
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
    push(&mut app, Button::A);
    assert!(app.summary().starts_with("world=31337 biome=0 "));
    assert!(dir.join("worlds/s_Мастерская_1.mgw").is_file());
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
    tap(&mut app, left + 500, 166);
    assert!(app.summary().starts_with("world=31337 biome=0 "));
    assert!(dir.join("worlds/s_Мастерская_3.mgw").is_file());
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
    for x in [140, 320] {
        let before = frame(&app);
        tap(&mut app, x, 166);
        assert_eq!(app.summary(), page);
        assert!(frame(&app) != before, "игрок видит причину отказа");
    }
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
    check_clock(&third, 1, 0.10);
    let before = fs::read(&third).unwrap();
    tap(&mut app, 500, 166);
    assert_eq!(app.summary(), page);
    assert!(fs::read(&third).unwrap() == before);
    assert!(app.back());
    assert_eq!(app.summary(), page);
    fs::remove_dir_all(dir).unwrap();
}
