//! Звёздочки влияют на порядок страниц, но не на время записи и «Продолжить».
use mur_episode::{Action, App, Button, Device, Gamepad, Screen};
use mur_glitch_core::{legacy_save::LegacySave, world::save::encode};
use std::{
    fs::{self, File},
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

const RELEASE: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");

struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-favorites-{name}-{}", std::process::id()));
        fs::create_dir_all(dir.join("worlds")).unwrap();
        let mut save = LegacySave::read(RELEASE).unwrap();
        for (slot, seed, age) in [("Луг", 9001_i64, 1), ("Замок", 9002, 2), ("Лес", 9003, 3)]
        {
            save.data.set("seed", seed);
            let path = dir.join(format!("worlds/s_{slot}.mgw"));
            write(&path, &encode(&save.data), age);
        }
        Self(dir)
    }

    fn app(&self) -> App {
        App::open(&self.0)
            .unwrap()
            .with_saves(self.0.join("app_userdata"))
    }

    fn atlas(&self) -> App {
        let mut app = self.app();
        press(&mut app, Action::Atlas);
        app
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn write(path: &Path, bytes: &[u8], age: u64) {
    fs::write(path, bytes).unwrap();
    let file = File::options().write(true).open(path).unwrap();
    file.set_modified(UNIX_EPOCH + Duration::from_secs(1_700_000_000 - age * 60))
        .unwrap();
}

fn modified(path: &Path) -> SystemTime {
    fs::metadata(path).unwrap().modified().unwrap()
}

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

fn tap(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

fn page(app: &App, number: usize, seed: i64) {
    let state = app.summary();
    assert!(
        state.starts_with(&format!("own={number} day=1 seed={seed} ")),
        "{state}"
    );
}

#[test]
fn stars_keep_the_selected_world_and_sort_each_group_by_date() {
    let home = Home::new("order");
    let path = home.0.join("worlds/s_Лес.mgw");
    let time = modified(&path);
    let mut app = home.atlas();
    press(&mut app, Action::Left);
    page(&app, 2, 9003);
    app.key(Action::Journal, true);
    app.key(Action::Journal, true);
    app.key(Action::Journal, false);
    page(&app, 0, 9003);
    assert_eq!(modified(&path), time);

    // У «Замка» запись свежее, чем у «Леса», но старше, чем у «Луга».
    press(&mut app, Action::Left);
    page(&app, 2, 9002);
    press(&mut app, Action::Journal);
    page(&app, 0, 9002);
    let mut next = home.atlas();
    page(&next, 0, 9002);
    press(&mut next, Action::Right);
    page(&next, 1, 9003);
    press(&mut next, Action::Journal);
    page(&next, 2, 9003);
    assert_eq!(modified(&path), time);
    press(&mut next, Action::Left);
    page(&next, 1, 9001);
}

#[test]
fn choose_world_starts_on_a_star_but_continue_uses_the_newest_playable_file() {
    let home = Home::new("title");
    let mut app = home.atlas();
    press(&mut app, Action::Left);
    tap(&mut app, 467, 319);
    page(&app, 0, 9003);
    write(&home.0.join("worlds/broken.mgw"), b"GCSV", 0);
    let mut title = home.app().at_menu();
    tap(&mut title, 568, 300); // Выбрать мир.
    page(&title, 0, 9003);
    press(&mut title, Action::Close);
    tap(&mut title, 372, 300); // Продолжить.
    let state = title.summary();
    assert!(state.starts_with("world=9001 "), "{state}");
}

#[test]
fn a_finger_can_only_toggle_once_and_back_on_a_new_map_still_controls_the_fair() {
    let home = Home::new("touch");
    let mut app = home.app().with_device(Device::Touch);
    let size = app.fit(Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    });
    assert_eq!(size, (800, 360));
    tap(&mut app, 80 + 545, 29);
    press(&mut app, Action::Right);
    page(&app, 1, 9002);
    let x = 80 + 467;
    app.pointer(0, x, 319, true);
    app.pointer(0, x, 319, true);
    page(&app, 0, 9002);
    app.pointer(1, x, 319, true);
    app.pointer(1, x, 319, false);
    app.pointer(0, x, 319, false);
    page(&app, 0, 9002);

    let back = |app: &mut App| {
        let held = Gamepad {
            buttons: Button::Back.bit(),
            ..Gamepad::default()
        };
        app.gamepad(held);
        app.gamepad(held);
        app.gamepad(Gamepad::default());
    };
    press(&mut app, Action::Place);
    let new = app.summary();
    assert!(new.starts_with("seed="));
    back(&mut app);
    let mut before = vec![0; size.0 * size.1];
    app.render(&mut before);
    back(&mut app);
    let mut after = vec![0; before.len()];
    app.render(&mut after);
    // На новом мире та же кнопка меняет выбор ярмарки.
    assert!((297..341).any(|y| {
        let start = y * size.0 + 80 + 418;
        before[start..start + 98] != after[start..start + 98]
    }));
    assert_eq!(app.summary(), new);
    let mut next = home.atlas();
    page(&next, 0, 9002);
    back(&mut next);
    page(&next, 1, 9002);
    page(&home.atlas(), 0, 9001);
}

#[test]
fn a_godot_star_can_be_removed_locally_without_marking_the_same_rust_slot() {
    let home = Home::new("godot");
    let folder = home.0.join("app_userdata/Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let file = folder.join("save_s_Замок.sav");
    let marks = folder.join("saves.cfg");
    let config = "[saves]\nfav=PackedStringArray(\"s_Замок\")\n";
    write(&file, RELEASE, 4);
    write(&marks, config.as_bytes(), 5);
    let times = (modified(&file), modified(&marks));
    let seed = LegacySave::read(RELEASE).unwrap().summary().seed;
    let mut app = home.atlas();
    page(&app, 0, seed);
    press(&mut app, Action::Journal);
    page(&app, 3, seed);
    let mut next = home.atlas();
    page(&next, 0, 9001);
    press(&mut next, Action::Left);
    page(&next, 3, seed);
    press(&mut next, Action::Journal);
    page(&home.atlas(), 0, seed);
    assert!(fs::read(&file).unwrap() == RELEASE);
    assert_eq!(fs::read_to_string(&marks).unwrap(), config);
    assert_eq!((modified(&file), modified(&marks)), times);
}
