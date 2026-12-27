use super::*;
use std::fs;

fn editor(app: &mut App) -> &mut Editor {
    app.scene.as_mut().unwrap().editor.as_mut().unwrap()
}

fn fresh(name: &str) -> (App, PathBuf) {
    let dir = std::env::temp_dir().join(format!("mur-auto-{name}-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap().with_device(Device::Keys);
    for action in [
        Action::Atlas,
        Action::WorkshopClock,
        Action::Use,
        Action::Enter,
    ] {
        app.key(action, true);
        app.key(action, false);
    }
    assert!(!editor(&mut app).dirty);
    assert_eq!(tile_under(&app, 320, 150), Tile::AIR);
    (app, dir)
}

fn paint(app: &mut App) {
    app.pointer(0, 320, 150, true);
    app.pointer(0, 320, 150, false);
    assert_eq!(tile_under(app, 320, 150), Tile::STONE);
    assert!(editor(app).dirty);
}

fn saved_note(app: &App) -> bool {
    app.scene
        .as_ref()
        .unwrap()
        .notes
        .notes()
        .iter()
        .any(|n| n.original() == "Запись легла.")
}

#[test]
fn losing_capture_after_f5_retracts_the_written_part_of_the_stroke() {
    let (mut app, dir) = fresh("capture");
    // Потеря захвата сама по себе не правка.
    app.pointer(0, 320, 150, true);
    app.cancel_pointer(0);
    assert!(!editor(&mut app).dirty);
    app.pointer(0, 320, 150, true);
    assert_eq!(tile_under(&app, 320, 150), Tile::STONE);
    app.quick_save();
    let midway = fs::read(&app.file).unwrap();
    app.cancel_pointer(0);
    assert_eq!(tile_under(&app, 320, 150), Tile::AIR);
    editor(&mut app).elapsed = AUTOSAVE_SEC - STEP;
    app.advance(17);
    assert!(saved_note(&app));
    assert!(fs::read(&app.file).unwrap() != midway);
    drop(app);
    let mut app = App::open(&dir).unwrap().at_last_world();
    app.key(Action::Enter, true);
    app.key(Action::Enter, false);
    assert_eq!(tile_under(&app, 320, 150), Tile::AIR);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn two_minutes_save_a_finished_edit_once_and_pause_stops_the_timer() {
    let (mut app, dir) = fresh("interval");
    let before = fs::read(&app.file).unwrap();
    paint(&mut app);
    editor(&mut app).elapsed = AUTOSAVE_SEC - 2. * STEP;
    assert!(app.back());
    app.advance(17);
    assert_eq!(editor(&mut app).elapsed, AUTOSAVE_SEC - 2. * STEP);
    assert!(app.back());
    app.advance(17);
    assert!(fs::read(&app.file).unwrap() == before);
    assert!(!saved_note(&app));
    app.advance(17);
    assert!(saved_note(&app));
    assert_eq!(editor(&mut app).elapsed, 0.);
    assert!(!editor(&mut app).dirty);
    let saved = fs::read(&app.file).unwrap();
    assert!(saved != before);
    // Сдвиг камеры сам по себе не повод переписывать файл.
    editor(&mut app).elapsed = AUTOSAVE_SEC - STEP;
    app.key(Action::Right, true);
    app.advance(17);
    app.key(Action::Right, false);
    assert_eq!(editor(&mut app).elapsed, 0.);
    assert!(fs::read(&app.file).unwrap() == saved);
    drop(app);
    let mut app = App::open(&dir).unwrap().at_last_world();
    app.key(Action::Enter, true);
    app.key(Action::Enter, false);
    assert_eq!(tile_under(&app, 320, 150), Tile::STONE);
    assert!(!editor(&mut app).dirty);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_due_save_waits_for_release_and_for_the_bag_to_close() {
    let (mut app, dir) = fresh("blocked");
    let before = fs::read(&app.file).unwrap();
    paint(&mut app);
    app.pointer(0, 350, 150, true);
    editor(&mut app).elapsed = AUTOSAVE_SEC - STEP;
    app.advance(17);
    assert!(editor(&mut app).elapsed >= AUTOSAVE_SEC);
    assert!(fs::read(&app.file).unwrap() == before);
    app.pointer(0, 350, 150, false);
    app.key(Action::Bag, true);
    app.key(Action::Bag, false);
    app.advance(17);
    assert!(!app.editing());
    assert!(editor(&mut app).dirty);
    assert!(fs::read(&app.file).unwrap() == before);
    assert!(app.back());
    app.advance(17);
    assert!(!editor(&mut app).dirty);
    assert!(fs::read(&app.file).unwrap() != before);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn failed_write_keeps_the_edit_until_the_next_interval() {
    let (mut app, dir) = fresh("retry");
    paint(&mut app);
    let file = app.file.clone();
    let before = fs::read(&file).unwrap();
    // Обычный файл нельзя использовать как каталог даже с правами администратора.
    app.file = file.join("world.mgw");
    editor(&mut app).elapsed = AUTOSAVE_SEC - STEP;
    app.advance(17);
    assert!(!saved_note(&app));
    assert!(editor(&mut app).dirty);
    assert_eq!(editor(&mut app).elapsed, 0.);
    app.file = file;
    app.advance(17);
    assert!(fs::read(&app.file).unwrap() == before);
    editor(&mut app).elapsed = AUTOSAVE_SEC - STEP;
    app.advance(17);
    assert!(!editor(&mut app).dirty);
    assert!(fs::read(&app.file).unwrap() != before);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn manual_saves_keep_the_interval_and_history_and_walking_count_as_edits() {
    let (mut app, dir) = fresh("manual");
    paint(&mut app);
    editor(&mut app).elapsed = 73.;
    app.quick_save();
    assert!(!editor(&mut app).dirty);
    assert_eq!(editor(&mut app).elapsed, 73.);
    app.key(Action::Control, true);
    for (key, tile) in [(b'Z', Tile::AIR), (b'Y', Tile::STONE)] {
        assert!(app.editor_key(key, true));
        app.editor_key(key, false);
        assert_eq!(tile_under(&app, 320, 150), tile);
        assert!(editor(&mut app).dirty);
        app.key(Action::Save, true);
        app.key(Action::Save, false);
        assert!(!editor(&mut app).dirty);
        assert_eq!(editor(&mut app).elapsed, 73.);
    }
    app.key(Action::Control, false);
    toggle(&mut app);
    app.advance(17);
    toggle(&mut app);
    assert!(editor(&mut app).dirty);
    assert_eq!(editor(&mut app).elapsed, 0.);
    fs::remove_dir_all(dir).unwrap();
}
