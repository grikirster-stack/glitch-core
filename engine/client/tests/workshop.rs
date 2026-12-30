//! Мастерские глазами игрока в атласе. Состояние мира проверяем по файлу между входами.
use mur_episode::{Action, App, Button, Device, Gamepad, Screen, HEIGHT, WIDTH};
use mur_glitch_core::{
    editor::workshop_seed,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Player,
    },
};
use std::{
    fs,
    path::{Path, PathBuf},
};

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
fn workshop_marks_and_keyboard_use_the_same_menu_surface() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-ui-{}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Bag);
    let marks = frame(&app);
    press(&mut app, Action::Close);
    press(&mut app, Action::WorkshopClock);
    let workshop = frame(&app);
    press(&mut app, Action::Down);
    let keyboard = frame(&app);
    assert!(app.naming());
    // Угол страницы, заливка кнопки и однопиксельный край.
    for (x, y, dx, dy) in [(0, 0, 0, 0), (64, 118, 121, 249), (64, 114, 121, 245)] {
        assert_eq!(workshop[y * WIDTH + x], marks[dy * WIDTH + dx]);
    }
    assert_eq!(keyboard[0], workshop[0]);
    // «Готово» — та же главная команда, что «Играть» в атласе.
    assert!(app.back());
    assert!(app.back());
    let atlas = frame(&app);
    assert_eq!(keyboard[302 * WIDTH + 505], atlas[301 * WIDTH + 234]);
    assert_ne!(keyboard[302 * WIDTH + 505], keyboard[302 * WIDTH + 27]);
    assert_ne!(workshop[0], workshop[118 * WIDTH + 64]);
    assert_ne!(workshop[114 * WIDTH + 64], workshop[118 * WIDTH + 64]);
    fs::remove_dir_all(dir).unwrap();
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
    tap(&mut app, 155, 136);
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
    tap(&mut app, 200, 290);
    assert!(frame(&app) == full);
    tap(&mut app, 320, 290);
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
    for (x, y) in [(47, 40), (47, 40), (155, 86)] {
        app.pointer(0, left + x, y, true);
    }
    app.pointer(0, left + 155, 86, false);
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
    tap(&mut app, left + 495, 290);
    assert_eq!(app.summary(), page);
    tap(&mut app, left + 47, 40);
    tap(&mut app, left + 145, 240);
    tap(&mut app, left + 520, 240);
    tap(&mut app, left + 335, 240);
    assert!(app.naming());
    tap(&mut app, left + 41, 114);
    tap(&mut app, left + 555, 321);
    assert!(!app.naming());
    app.pointer(0, left + 200, 290, true);
    app.pointer(0, left + 200, 290, true);
    app.pointer(0, left + 200, 290, false);
    tap(&mut app, left + 155, 186);
    assert!(app.summary().starts_with("world=1 biome=1 "));
    assert!(app.editing());
    let file = dir.join("worlds/s_Мастерская_3.mgw");
    assert_eq!(world_pack(&file), GameWorld::flat_text(Biome::Snow));
    press(&mut app, Action::Atlas);
    let page = app.summary();
    app.pointer(0, left + 47, 40, true);
    app.pointer(0, left + 400, 186, true);
    app.pointer(0, left + 400, 186, false);
    assert_eq!(app.summary(), page);
    tap(&mut app, left + 400, 186);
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
    for x in [155, 400] {
        for y in [86, 136] {
            let before = frame(&app);
            tap(&mut app, x, y);
            assert_eq!(app.summary(), page);
            assert!(frame(&app) != before, "игрок видит причину отказа");
        }
    }
    assert!(!worlds.join("s_Моя_карта.mgw").exists());
    // «Заново» не трогает ни старую игру, ни повреждённый файл.
    for y in [86, 136] {
        tap(&mut app, 520, y);
        tap(&mut app, 520, y);
    }
    assert!(fs::read(&old).unwrap() == ordinary);
    assert!(!worlds.join("s_Мастерская_1.mgw").exists());
    assert_eq!(fs::read(&damaged).unwrap(), b"MGRW");
    // Удалённый файл показывали как «Продолжить». Новую игру это нажатие не создаёт.
    fs::remove_file(&damaged).unwrap();
    tap(&mut app, 155, 136);
    assert_eq!(app.summary(), page);
    assert!(!damaged.exists());

    // Третий слот показывали свободным, но другое окно успело его занять.
    let mut other = App::open(&dir).unwrap();
    press(&mut other, Action::Atlas);
    press(&mut other, Action::Place);
    press(&mut other, Action::WorkshopClock);
    tap(&mut other, 155, 186);
    press(&mut other, Action::WorkshopClock);
    press(&mut other, Action::Atlas);
    let third = worlds.join("s_Мастерская_3.mgw");
    check_clock(&third, 3, 0.85);
    let before = fs::read(&third).unwrap();
    tap(&mut app, 155, 186);
    assert_eq!(app.summary(), page);
    assert!(fs::read(&third).unwrap() == before);
    assert!(app.back());
    assert_eq!(app.summary(), page);
    fs::remove_dir_all(dir).unwrap();
}

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn reset_slot(case: &str, number: usize) -> (PathBuf, PathBuf, GameWorld) {
    let dir = std::env::temp_dir().join(format!("mur-reset-{case}-{}", std::process::id()));
    let worlds = dir.join("worlds");
    fs::create_dir_all(&worlds).unwrap();
    let file = worlds.join(format!("s_Мастерская_{number}.mgw"));
    let world = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, number);
    fs::write(&file, encode(&world.save())).unwrap();
    (dir, file, world)
}

#[test]
fn reset_needs_two_presses_on_the_same_slot_and_keeps_a_backup() {
    let (dir, file, world) = reset_slot("keys", 1);
    let worlds = dir.join("worlds");
    let relative = Path::new("history").join(file.file_name().unwrap());
    let history = worlds.join(&relative);
    fs::create_dir_all(&history).unwrap();
    fs::write(history.join("d5.mgw"), b"day 5").unwrap();
    let original = fs::read(&file).unwrap();
    let map = worlds.join("s_Моя_карта.mgw");
    let mut game = world.play_map(PLAYER).unwrap();
    game.title = "Моя карта".into();
    let bytes = encode(&game.save());
    fs::write(&map, &bytes).unwrap();

    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    app.key(Action::Take, true);
    app.key(Action::Take, true);
    app.key(Action::Take, false);
    assert!(file.exists(), "удержание не подтверждает сброс");
    press(&mut app, Action::Right);
    press(&mut app, Action::Left);
    press(&mut app, Action::Take);
    assert!(file.exists(), "выбор другого места снимает подтверждение");
    let asking = frame(&app);
    assert!(app.back());
    let idle = frame(&app);
    assert_ne!(asking[68 * WIDTH + 470], idle[68 * WIDTH + 470]);
    press(&mut app, Action::Take);
    assert!(file.exists());
    assert!(frame(&app) == asking);
    tap(&mut app, 490, 290);
    app.hover(0, 0);
    app.advance(400); // Нажатая кнопка ещё светится.
    assert!(frame(&app) == idle);
    assert!(app.back());
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Take);
    assert!(file.exists(), "после закрытия нужно спросить снова");
    press(&mut app, Action::Take);
    assert!(!file.exists());
    assert!(fs::read_dir(&worlds).unwrap().any(|entry| {
        let folder = entry.unwrap().path();
        let backup = folder.join(file.file_name().unwrap());
        fs::read(backup).is_ok_and(|data| data == original)
            && fs::read(folder.join(&relative).join("d5.mgw")).is_ok_and(|data| data == b"day 5")
    }));
    enter_seed(&mut app, "9876");
    press(&mut app, Action::Enter);
    assert!(app.editing());
    assert_eq!(
        decode(&fs::read(file).unwrap()).unwrap().summary().seed,
        9876
    );
    assert!(fs::read(map).unwrap() == bytes);
    assert!(
        !history.exists(),
        "у нового слота нет истории прежнего мира"
    );
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn visiting_the_editor_keeps_a_copy_but_a_trial_does_not() {
    let (dir, file, _) = reset_slot("enter-history", 1);
    let history = dir.join("worlds/history").join(file.file_name().unwrap());
    let mut trial = App::open(&dir).unwrap();
    press(&mut trial, Action::Atlas);
    press(&mut trial, Action::WorkshopClock);
    press(&mut trial, Action::Place);
    assert!(!trial.editing() && !history.exists());
    drop(trial);
    let before = fs::read(&file).unwrap();
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Enter);
    assert!(app.editing());
    assert!(fs::read(history.join("e1.mgw")).unwrap() == before);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn old_editor_cannot_replace_the_new_workshop_after_reset() {
    let (dir, file, _) = reset_slot("two-windows", 1);
    let mut old = App::open(&dir).unwrap();
    press(&mut old, Action::Atlas);
    press(&mut old, Action::WorkshopClock);
    press(&mut old, Action::Enter);
    assert!(old.editing());
    press(&mut old, Action::WorkshopClock);
    old.pause().unwrap();
    let before = fs::read(&file).unwrap();

    let mut new = App::open(&dir).unwrap();
    press(&mut new, Action::Atlas);
    press(&mut new, Action::WorkshopClock);
    press(&mut new, Action::Take);
    press(&mut new, Action::Take);
    assert!(!file.exists());
    enter_seed(&mut new, "9876");
    press(&mut new, Action::Enter);
    assert!(new.editing());
    let after = fs::read(&file).unwrap();
    assert_eq!(decode(&after).unwrap().summary().seed, 9876);

    press(&mut old, Action::WorkshopClock);
    press(&mut old, Action::Save);
    assert!(old.pause().is_err());
    assert!(fs::read(&file).unwrap() == after);
    assert!(!dir
        .join("worlds/history")
        .join(file.file_name().unwrap())
        .exists());
    assert!(fs::read_dir(dir.join("worlds")).unwrap().any(|entry| {
        let path = entry.unwrap().path().join(file.file_name().unwrap());
        fs::read(path).is_ok_and(|bytes| bytes == before)
    }));
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn invalid_history_path_keeps_the_workshop_in_place() {
    let (dir, file, _) = reset_slot("blocked-history", 1);
    let before = fs::read(&file).unwrap();
    let history = dir.join("worlds/history");
    fs::write(&history, b"other").unwrap();
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Take);
    press(&mut app, Action::Take);
    assert!(fs::read(file).unwrap() == before);
    assert_eq!(fs::read(history).unwrap(), b"other");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn back_returns_to_the_menu_that_opened_the_workshop() {
    let dir = std::env::temp_dir().join(format!("mur-workshop-back-{}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    let mut app = App::game(&dir).unwrap().at_menu();
    let menu = app.summary();
    tap(&mut app, 469, 332);
    assert_ne!(app.summary(), menu);
    press(&mut app, Action::Down);
    assert!(app.naming());
    assert!(app.back());
    assert!(!app.naming());
    assert_ne!(app.summary(), menu);
    assert!(app.back());
    assert_eq!(app.summary(), menu);
    tap(&mut app, 469, 332);
    tap(&mut app, 495, 290);
    assert_eq!(app.summary(), menu);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn navigation_with_back_cannot_confirm_a_reset_for_the_previous_slot() {
    let (dir, file, _) = reset_slot("chord", 1);
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    for (buttons, left) in [(Button::Right.bit(), [0., 0.]), (0, [1., 0.])] {
        press(&mut app, Action::Take);
        app.gamepad(Gamepad {
            buttons: Button::Back.bit() | buttons,
            left,
            ..Gamepad::default()
        });
        app.gamepad(Gamepad::default());
        assert!(file.exists());
        press(&mut app, Action::Left);
    }
    // Назначенный на Shift сброс получает и сам модификатор, и действие.
    for expected in [true, false] {
        app.key(Action::Shift, true);
        press(&mut app, Action::Take);
        app.key(Action::Shift, false);
        assert_eq!(file.exists(), expected);
    }
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn reset_by_touch_does_not_accept_a_replacement_between_taps() {
    let (dir, file, mut world) = reset_slot("touch", 3);
    let mut app = App::open(&dir).unwrap().with_device(Device::Touch);
    press(&mut app, Action::Atlas);
    tap(&mut app, 47, 40);
    app.pointer(0, 520, 186, true);
    app.pointer(0, 520, 186, true);
    press(&mut app, Action::Take);
    app.gamepad(Gamepad {
        buttons: Button::Back.bit(),
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    app.pointer(1, 520, 186, true);
    app.pointer(0, 520, 186, false);
    app.pointer(1, 520, 186, true);
    app.pointer(1, 520, 186, false);
    assert!(file.exists());
    world.clock.cycle_clock();
    let changed = encode(&world.save());
    fs::write(&file, &changed).unwrap();
    tap(&mut app, 520, 186);
    assert!(fs::read(&file).unwrap() == changed);
    assert!(app.back());
    tap(&mut app, 47, 40);
    tap(&mut app, 520, 186);
    assert!(file.exists());
    tap(&mut app, 520, 186);
    assert!(!file.exists());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn reset_refuses_an_import_an_ordinary_world_and_a_second_source() {
    let (dir, file, mut world) = reset_slot("origins", 1);
    let worlds = dir.join("worlds");
    let godot = dir.join("app_userdata");
    let folder = godot.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let old = folder.join("save_s_Мастерская_1.sav");
    fs::write(&old, b"old").unwrap();
    let ordinary = worlds.join("s_Мастерская_2.mgw");
    let mut game = world.play_map(PLAYER).unwrap();
    game.title = "Мастерская 2".into();
    fs::write(&ordinary, encode(&game.save())).unwrap();
    let other = folder.join("s_Мастерская_3.mgw");
    world.title = "Мастерская 3".into();
    fs::write(&other, encode(&world.save())).unwrap();
    let paths = [file, old, ordinary, other];
    let before = paths.each_ref().map(|p| fs::read(p).unwrap());
    let mut app = App::open(&dir).unwrap().with_saves(godot);
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    for y in [86, 136, 186] {
        tap(&mut app, 520, y);
        tap(&mut app, 520, y);
    }
    assert!(paths.map(|p| fs::read(p).unwrap()) == before);
    fs::remove_dir_all(dir).unwrap();
}

#[cfg(unix)]
#[test]
fn reset_never_moves_a_link_or_its_target() {
    let (dir, file, _) = reset_slot("link", 2);
    let target = dir.join("other.mgw");
    fs::rename(&file, &target).unwrap();
    std::os::unix::fs::symlink(&target, &file).unwrap();
    let before = fs::read(&target).unwrap();
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::WorkshopClock);
    press(&mut app, Action::Right);
    press(&mut app, Action::Take);
    press(&mut app, Action::Take);
    assert_eq!(fs::read_link(file).unwrap(), target);
    assert!(fs::read(target).unwrap() == before);
    fs::remove_dir_all(dir).unwrap();
}
