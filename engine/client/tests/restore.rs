//! Путь из атласа к копии мира, откат и отмена отката.
use mur_episode::{Action, App, Button, Device, Gamepad, Screen, HEIGHT, WIDTH};
use mur_glitch_core::{
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Player},
};
use std::{fs, path::PathBuf};

struct Sample {
    dir: PathBuf,
    slot: PathBuf,
    history: PathBuf,
    now: Vec<u8>,
    old: Vec<u8>,
}

impl Sample {
    fn new(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-copies-{name}-{}", std::process::id()));
        let slot = dir.join("worlds/s_Сад.mgw");
        let history = dir.join("worlds/history/s_Сад.mgw");
        fs::create_dir_all(&history).unwrap();
        let player = Player {
            hotbar: 10,
            skills: Skills(0),
            auto_step: false,
        };
        let mut world = GameWorld::new(31337, Biome::Meadow, player);
        world.title = "Сад".into();
        world.clock.day = 2;
        let old = save::encode(&world.save());
        fs::write(history.join("d2.mgw"), &old).unwrap();
        world.clock.day = 7;
        let now = save::encode(&world.save());
        fs::write(&slot, &now).unwrap();
        Self {
            dir,
            slot,
            history,
            now,
            old,
        }
    }

    fn app(&self) -> App {
        App::open(&self.dir)
            .unwrap()
            .with_saves(self.dir.join("godot"))
            .at_last_world()
    }
}

impl Drop for Sample {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.dir);
    }
}

fn press(app: &mut App, key: Action) {
    app.key(key, true);
    app.key(key, false);
}

fn frame(app: &App) -> Vec<u32> {
    let mut image = vec![0; WIDTH * HEIGHT];
    app.render(&mut image);
    image
}

#[test]
fn the_copy_list_uses_the_same_buttons_and_page_as_map_marks() {
    let save = Sample::new("style");
    let mut app = save.app();
    let atlas = frame(&app);
    app.hover(454, 60);
    let highlighted = frame(&app);
    assert_ne!(highlighted[40 * WIDTH + 415], atlas[40 * WIDTH + 415]);
    app.hover(0, 0);
    assert!(frame(&app) == atlas);
    press(&mut app, Action::Bag);
    let marks = frame(&app);
    press(&mut app, Action::Close);
    press(&mut app, Action::Use);
    let copies = frame(&app);
    // Фон, рамка и заливка кнопки «Назад» на обеих страницах.
    assert_eq!(copies[0], marks[0]);
    for offset in [0, 4] {
        assert_eq!(
            copies[(268 + offset) * WIDTH + 56],
            marks[(245 + offset) * WIDTH + 121]
        );
    }
    for close in [Action::Close, Action::Atlas, Action::Use] {
        press(&mut app, Action::Take);
        let asking = frame(&app);
        assert_ne!(asking[272 * WIDTH + 417], copies[272 * WIDTH + 417]);
        press(&mut app, close);
        assert!(frame(&app) == copies);
        assert!(save.history.join("d2.mgw").is_file());
    }
    assert_ne!(copies[0], copies[272 * WIDTH + 56]);
    assert_ne!(copies[268 * WIDTH + 56], copies[272 * WIDTH + 56]);
}

#[test]
fn restore_keeps_a_way_back_even_if_the_previous_state_was_the_entry() {
    let save = Sample::new("undo");
    let entry = save.history.join("e7.mgw");
    fs::write(&entry, &save.now).unwrap();
    // По времени впереди вход. Возвращаемся ко второй записи, на рассвет.
    let time = std::time::UNIX_EPOCH + std::time::Duration::from_secs(10);
    fs::File::options()
        .write(true)
        .open(save.history.join("d2.mgw"))
        .unwrap()
        .set_modified(time)
        .unwrap();
    let mut app = save.app();
    let world = frame(&app);
    press(&mut app, Action::Use);
    let list = frame(&app);
    assert!(list != world);
    press(&mut app, Action::Down);
    assert!(frame(&app) != list);
    assert!(fs::read(&save.slot).unwrap() == save.now);
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("world=31337"));
    assert!(fs::read(&save.slot).unwrap() == save.old);
    assert!(fs::read(save.history.join("u7.mgw")).unwrap() == save.now);
    drop(app);
    let mut app = save.app();
    press(&mut app, Action::Use);
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("world=31337"));
    assert!(fs::read(&save.slot).unwrap() == save.now);
}

#[test]
fn failed_import_reloads_the_atlas_after_another_window_removes_a_world() {
    let save = Sample::new("gone");
    let mut app = save.app();
    assert!(app.summary().starts_with("own="));
    fs::remove_file(&save.slot).unwrap();
    app.receive(b"broken", "Проба");
    assert!(!app.summary().starts_with("own="));
    press(&mut app, Action::Use);
    press(&mut app, Action::Right);
    assert!(save.history.join("d2.mgw").is_file());
}

#[test]
fn changing_pages_cancels_delete_and_removing_the_last_row_moves_back() {
    let save = Sample::new("pages");
    let mut world = save::decode(&save.old).unwrap().data;
    for day in 3..=6 {
        world.get_mut("game").unwrap().set("day_number", day as i64);
        fs::write(
            save.history.join(format!("d{day}.mgw")),
            save::encode(&world),
        )
        .unwrap();
    }
    let mut app = save.app();
    press(&mut app, Action::Use);
    for _ in 0..3 {
        press(&mut app, Action::Down);
    }
    press(&mut app, Action::Take);
    press(&mut app, Action::Save);
    press(&mut app, Action::Take);
    assert!(save.history.join("d2.mgw").is_file());
    assert!(save.history.join("d3.mgw").is_file());
    press(&mut app, Action::Take);
    assert!(!save.history.join("d2.mgw").exists());
    assert!(save.history.join("d3.mgw").is_file());
    let _ = frame(&app);
    press(&mut app, Action::Enter);
    assert!(fs::read(&save.slot).unwrap() == fs::read(save.history.join("d3.mgw")).unwrap());
}

#[test]
fn changing_the_world_behind_the_card_stops_restore_and_delete() {
    let save = Sample::new("conflict");
    let mut app = save.app();
    press(&mut app, Action::Use);
    fs::write(&save.slot, b"other").unwrap();
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("own="));
    press(&mut app, Action::Take);
    press(&mut app, Action::Take);
    assert_eq!(fs::read(&save.slot).unwrap(), b"other");
    assert!(fs::read(save.history.join("d2.mgw")).unwrap() == save.old);
    assert!(app.back());
}

#[test]
fn a_second_finger_cannot_confirm_and_back_does_not_load_the_map() {
    let save = Sample::new("touch");
    for size in [(2400, 1080), (1080, 2400)] {
        let mut app = save.app().with_device(Device::Touch);
        let (w, h) = app.fit(Screen {
            size,
            dpi: 420,
            insets: [0; 4],
        });
        let tap = |a: &mut App, id: i32, x: i32, y: i32, down| {
            a.pointer(id, w as i32 / 2 - 320 + x, h as i32 / 2 - 180 + y, down)
        };
        for down in [true, false] {
            tap(&mut app, 0, 454, 58, down);
        }
        tap(&mut app, 0, 490, 290, true);
        tap(&mut app, 1, 490, 290, true);
        tap(&mut app, 1, 490, 290, false);
        tap(&mut app, 0, 490, 290, false);
        assert!(save.history.join("d2.mgw").is_file());
        assert!(app.back());
        assert!(app.back());
        assert!(app.summary().starts_with("own="));
        for down in [true, false] {
            tap(&mut app, 0, 454, 58, down);
        }
        for down in [true, false] {
            tap(&mut app, 0, 490, 290, down);
        }
        assert!(save.history.join("d2.mgw").is_file());
        assert!(app.back());
        assert!(fs::read(&save.slot).unwrap() == save.now);
    }
}

#[test]
fn deleting_requires_a_release_even_when_switching_input_devices() {
    let save = Sample::new("mixed");
    let mut app = save.app();
    let pad = Gamepad {
        buttons: Button::Y.bit(),
        ..Gamepad::default()
    };
    for first in 0..3 {
        press(&mut app, Action::Use);
        let mut button = |i, down| match i {
            0 => app.pointer(0, 490, 290, down),
            1 => app.gamepad(if down { pad } else { Gamepad::default() }),
            _ => app.key(Action::Take, down),
        };
        button(first, true);
        for other in (0..3).filter(|n| *n != first) {
            button(other, true);
            button(other, false);
        }
        button(first, false);
        assert!(save.history.join("d2.mgw").is_file());
        assert!(app.back());
        assert!(app.back());
    }
    press(&mut app, Action::Use);
    for _ in 0..2 {
        app.key(Action::Shift, true);
        press(&mut app, Action::Take);
        app.key(Action::Shift, false);
    }
    assert!(!save.history.join("d2.mgw").exists());
    assert!(fs::read(&save.slot).unwrap() == save.now);
}

#[test]
fn the_visible_corners_of_the_import_button_never_open_the_map() {
    let save = Sample::new("import");
    let mut app = save.app().with_device(Device::Touch);
    for x in [585, 626] {
        for y in [219, 260] {
            app.pointer(0, x, y, true);
            app.pointer(0, x, y, false);
            assert!(app.asks_file());
            assert!(app.summary().starts_with("own="));
        }
    }
}

#[test]
fn the_gamepad_selects_the_copy_and_never_deletes_the_world() {
    let save = Sample::new("pad");
    let mut app = save.app();
    let push = |app: &mut App, buttons| {
        let pad = Gamepad {
            buttons,
            ..Gamepad::default()
        };
        app.gamepad(pad);
        app.gamepad(pad);
        app.gamepad(Gamepad::default());
    };
    push(&mut app, Button::X.bit());
    push(&mut app, Button::Y.bit());
    push(&mut app, Button::Y.bit() | Button::Down.bit());
    assert!(save.history.join("d2.mgw").is_file());
    push(&mut app, Button::Y.bit());
    assert!(save.history.join("d2.mgw").is_file());
    push(&mut app, Button::Y.bit());
    assert!(!save.history.join("d2.mgw").exists());
    assert!(app.summary().starts_with("own="));
    assert!(fs::read(&save.slot).unwrap() == save.now);
}
