//! История одиночного мира при входе из атласа и на рассвете.
use mur_episode::{Action, App};
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    legacy_save::LegacySave,
    world::save::{decode, encode},
};
use std::{
    fs::{self, File},
    path::{Path, PathBuf},
    time::{Duration, UNIX_EPOCH},
};

const RELEASE: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");
const SLOT: &str = "worlds/s_Имя.mgw";
const HISTORY: &str = "worlds/history/s_Имя.mgw";

fn home(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("mur-history-{}-{name}", std::process::id()));
    fs::create_dir_all(dir.join("worlds")).unwrap();
    dir
}

fn before_dawn(dir: &Path) -> Vec<u8> {
    let mut save = LegacySave::read(RELEASE).unwrap();
    let game = save.data.get_mut("game").unwrap();
    game.set("time_of_day", NIGHT_END - 0.00001);
    let bytes = encode(&save.data);
    fs::write(dir.join(SLOT), &bytes).unwrap();
    bytes
}

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

fn atlas(dir: &Path) -> App {
    let app = App::open(dir)
        .unwrap()
        .with_saves(dir.join("app_userdata"))
        .at_last_world();
    assert!(
        app.summary().starts_with("own=0 day=1 "),
        "{}",
        app.summary()
    );
    app
}

/// Рассвело, и мир уже на диске.
fn greet_dawn(app: &mut App) {
    app.advance(100);
    app.settle();
}

fn enter(app: &mut App) {
    press(app, Action::Enter);
    assert!(app.summary().starts_with("world="), "{}", app.summary());
}

#[test]
fn entry_keeps_original_bytes_and_dawn_keeps_the_successful_save() {
    let dir = home("entry");
    let original = before_dawn(&dir);
    let history = dir.join(HISTORY);
    let entry = history.join("e1.mgw");
    let mut app = atlas(&dir);
    press(&mut app, Action::Right);
    assert!(!history.exists(), "просмотр карты не считается входом");
    enter(&mut app);
    assert!(fs::read(&entry).unwrap() == original);
    drop(app);

    // При повторном входе в тот же файл запись остаётся с прежним временем.
    let earlier = UNIX_EPOCH + Duration::from_secs(1_600_000_000);
    File::options()
        .write(true)
        .open(&entry)
        .unwrap()
        .set_modified(earlier)
        .unwrap();
    let mut app = atlas(&dir);
    enter(&mut app);
    assert_eq!(fs::metadata(&entry).unwrap().modified().unwrap(), earlier);
    greet_dawn(&mut app);
    let dawn = fs::read(dir.join(SLOT)).unwrap();
    assert_eq!(decode(&dawn).unwrap().summary().day, 2);
    assert!(fs::read(history.join("d2.mgw")).unwrap() == dawn);
    assert!(fs::read(&entry).unwrap() == original);
    drop(app);

    // На диске ровно то, что уже есть в истории рассветов.
    let mut app = App::open(&dir).unwrap().at_last_world();
    enter(&mut app);
    assert!(!entry.exists() && !history.join("e2.mgw").exists());
    assert!(fs::read(history.join("d2.mgw")).unwrap() == dawn);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn only_the_first_window_can_save_the_new_day() {
    let dir = home("two-windows");
    before_dawn(&dir);
    let mut first = atlas(&dir);
    let mut second = atlas(&dir);
    enter(&mut first);
    enter(&mut second);
    greet_dawn(&mut first);
    let dawn = fs::read(dir.join(SLOT)).unwrap();
    assert_eq!(decode(&dawn).unwrap().summary().day, 2);
    first.advance(200);
    first.pause().unwrap();
    let current = fs::read(dir.join(SLOT)).unwrap();
    assert!(current != dawn);
    greet_dawn(&mut second);
    assert!(second.pause().is_err());
    assert!(fs::read(dir.join(SLOT)).unwrap() == current);
    assert!(fs::read(dir.join(HISTORY).join("d2.mgw")).unwrap() == dawn);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn an_interrupted_save_cannot_block_a_new_dawn_or_be_overwritten() {
    let dir = home("interrupted");
    before_dawn(&dir);
    let mut app = atlas(&dir);
    enter(&mut app);
    let old_temp = dir.join(SLOT).with_extension("tmp");
    fs::write(&old_temp, b"unfinished").unwrap();
    greet_dawn(&mut app);
    let dawn = fs::read(dir.join(SLOT)).unwrap();
    assert_eq!(decode(&dawn).unwrap().summary().day, 2);
    assert!(fs::read(dir.join(HISTORY).join("d2.mgw")).unwrap() == dawn);
    assert_eq!(fs::read(&old_temp).unwrap(), b"unfinished");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn failed_dawn_does_not_publish_a_snapshot() {
    let dir = home("failed-dawn");
    let original = before_dawn(&dir);
    let mut app = atlas(&dir);
    enter(&mut app);
    // Вместо временного файла лежит каталог. Подменить основной файл не выйдет.
    let temp = dir.join(SLOT).with_extension("tmp");
    fs::create_dir(&temp).unwrap();
    greet_dawn(&mut app);
    assert!(fs::read(dir.join(SLOT)).unwrap() == original);
    assert!(!dir.join(HISTORY).join("d2.mgw").exists());
    fs::remove_dir(temp).unwrap();
    app.pause().unwrap();
    let saved = fs::read(dir.join(SLOT)).unwrap();
    assert_eq!(decode(&saved).unwrap().summary().day, 2);
    assert!(!dir.join(HISTORY).join("d2.mgw").exists());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn broken_slot_and_godot_original_do_not_get_entry_copies() {
    let dir = home("source");
    before_dawn(&dir);
    let mut app = atlas(&dir);
    // Между просмотром и входом содержимое слота изменилось.
    fs::write(dir.join(SLOT), b"MGRW").unwrap();
    press(&mut app, Action::Enter);
    assert!(app.summary().starts_with("own="));
    assert!(!dir.join(HISTORY).exists());
    fs::remove_file(dir.join(SLOT)).unwrap();

    let godot = dir.join("app_userdata/Мур-Глитч");
    fs::create_dir_all(&godot).unwrap();
    let source = godot.join("save_s_Имя.sav");
    fs::write(&source, RELEASE).unwrap();
    enter(&mut atlas(&dir));
    assert!(fs::read(source).unwrap() == RELEASE);
    assert_eq!(fs::read_dir(godot).unwrap().count(), 1);
    assert!(!dir.join(SLOT).exists() && !dir.join(HISTORY).exists());
    fs::remove_dir_all(dir).unwrap();
}
