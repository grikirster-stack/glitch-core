//! Рамка редактора через те же события, что приходят от окна и телефона.
use super::super::area::Choice;
use super::*;
use crate::{Button, Gamepad};

const A: (i32, i32) = (276, 125);
const B: (i32, i32) = (364, 156);

fn key(app: &mut App, vk: u8) {
    assert!(app.editor_key(vk, true), "клавиша {vk}");
    app.editor_key(vk, false);
}

fn drag(app: &mut App, id: i32) {
    // Обратное направление, включая обе крайние клетки.
    app.pointer(id, B.0, B.1, true);
    app.advance(66);
    app.pointer(id, A.0, A.1, true);
    app.pointer(id, A.0, A.1, false);
}

fn expect_frame(app: &App, tile: Tile, undo: i32) {
    let (left, top) = camera(app).cell_at(screen(A));
    let (right, bottom) = camera(app).cell_at(screen(B));
    assert!(left < right && top < bottom);
    let cells = &app.scene.as_ref().unwrap().world.cells;
    for y in top..=bottom {
        for x in left..=right {
            assert_eq!(Tile(cells.tile(x, y)), tile, "клетка {x},{y}");
        }
        for x in [left - 1, right + 1] {
            assert_eq!(Tile(cells.tile(x, y)), Tile::AIR, "за рамкой {x},{y}");
        }
    }
    assert_eq!(panel_value(app, "undo"), undo);
}

fn find(app: &App, choice: Choice) -> Option<(i32, i32)> {
    let name = match choice {
        Choice::Fill => "fill",
        Choice::Clear => "clear",
        Choice::Drop => "drop",
        Choice::Copy => "copy",
        Choice::Gap => return None,
    };
    if !app.summary().contains(&format!("{name}_x=")) {
        return None;
    }
    let at = point(app, name);
    assert_eq!(app.scene.as_ref().unwrap().area_button(at), Some(choice));
    Some(at)
}

fn press(app: &mut App, choice: Choice) {
    let (x, y) = find(app, choice).expect("кнопка на рамке");
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

#[test]
fn enter_and_both_delete_keys_reuse_the_selection_and_escape_only_drops_it() {
    let (mut app, dir) = workshop("area-keys", Device::Keys);
    key(&mut app, b'G');
    drag(&mut app, 0);
    expect_frame(&app, Tile::AIR, 0);
    for (n, delete) in [(0, 0x2e), (2, 0x08)] {
        key(&mut app, 0x0d);
        expect_frame(&app, Tile::STONE, n + 1);
        key(&mut app, delete);
        expect_frame(&app, Tile::AIR, n + 2);
    }
    key(&mut app, 0x1b);
    assert!(app.editing() && !app.scene.as_ref().unwrap().has_window());
    assert!(find(&app, Choice::Fill).is_none());
    tap(&mut app, "undo");
    expect_frame(&app, Tile::STONE, 3);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_mouse_click_fills_and_a_right_drag_clears_the_rectangle_in_one_step() {
    let (mut app, dir) = workshop("area-mouse", Device::Keys);
    key(&mut app, b'G');
    drag(&mut app, 0);
    press(&mut app, Choice::Fill);
    expect_frame(&app, Tile::STONE, 1);
    press(&mut app, Choice::Drop);
    assert!(find(&app, Choice::Clear).is_none());
    drag(&mut app, SECOND);
    expect_frame(&app, Tile::AIR, 2);
    tap(&mut app, "undo");
    expect_frame(&app, Tile::STONE, 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_touch_selection_waits_for_release_and_android_back_keeps_the_editor_open() {
    let (mut app, dir) = workshop("area-touch", Device::Touch);
    tap(&mut app, "area");
    app.pointer(1, A.0, A.1, true);
    app.advance(66);
    app.pointer(1, B.0, B.1, true);
    assert!(find(&app, Choice::Fill).is_none());
    app.pointer(1, B.0, B.1, false);
    expect_frame(&app, Tile::AIR, 0);
    press(&mut app, Choice::Fill);
    expect_frame(&app, Tile::STONE, 1);
    press(&mut app, Choice::Clear);
    expect_frame(&app, Tile::AIR, 2);
    assert!(find(&app, Choice::Drop).is_some());
    assert!(app.back());
    assert!(app.editing() && !app.scene.as_ref().unwrap().has_window());
    assert!(find(&app, Choice::Drop).is_none());
    app.pointer(1, A.0, A.1, true);
    app.pointer(2, B.0, B.1, true);
    assert!(find(&app, Choice::Clear).is_none());
    app.pointer(2, B.0, B.1, false);
    app.pointer(1, A.0, A.1, false);
    assert_eq!(panel_value(&app, "undo"), 2);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_quick_touch_selects_only_the_cell_under_the_lifted_finger() {
    let (mut app, dir) = workshop("area-tap", Device::Touch);
    tap(&mut app, "area");
    app.pointer(1, A.0, A.1, true);
    app.advance(17);
    app.pointer(1, B.0, B.1, true);
    app.pointer(1, B.0, B.1, false);
    press(&mut app, Choice::Fill);
    let at = |p| {
        let (x, y) = camera(&app).cell_at(screen(p));
        Tile(app.scene.as_ref().unwrap().world.cells.tile(x, y))
    };
    assert_eq!(at(A), Tile::AIR);
    assert_eq!(at(B), Tile::STONE);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_right_click_in_the_gap_between_buttons_leaves_the_area_intact() {
    let (mut app, dir) = workshop("area-gap", Device::Keys);
    key(&mut app, b'G');
    drag(&mut app, 0);
    let (x, y) = find(&app, Choice::Fill).unwrap();
    let (end, row) = find(&app, Choice::Clear).unwrap();
    assert_eq!(row, y);
    let gap: Vec<_> = (x..end)
        .filter(|&u| app.scene.as_ref().unwrap().area_button((u, y)) == Some(Choice::Gap))
        .collect();
    assert!(!gap.is_empty());
    for u in gap {
        for down in [true, false] {
            app.pointer(SECOND, u, y, down);
        }
    }
    press(&mut app, Choice::Fill);
    expect_frame(&app, Tile::STONE, 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn menu_still_opens_pause_and_a_cancelled_right_drag_cannot_clear_the_world() {
    let (mut app, dir) = workshop("area-menu", Device::Keys);
    key(&mut app, b'G');
    drag(&mut app, 0);
    key(&mut app, 0x0d);
    app.pointer(SECOND, B.0, B.1, true);
    app.pointer(SECOND, A.0, A.1, true);
    app.cancel_pointer(SECOND);
    expect_frame(&app, Tile::STONE, 1);
    assert!(find(&app, Choice::Clear).is_some());
    let [x, y, w, h] = app.scene.as_ref().unwrap().editor_bar()[4].0;
    for down in [true, false] {
        app.pointer(0, x + w / 2, y + h / 2, down);
    }
    assert!(app.scene.as_ref().unwrap().has_window());
    assert!(app.back());
    assert!(find(&app, Choice::Clear).is_some());
    press(&mut app, Choice::Clear);
    expect_frame(&app, Tile::AIR, 2);
    tap(&mut app, "undo");
    expect_frame(&app, Tile::STONE, 1);
    tap(&mut app, "redo");
    expect_frame(&app, Tile::AIR, 2);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn all_actions_stay_reachable_on_both_sides_of_a_rotation() {
    let (mut app, dir) = workshop("area-safe", Device::Touch);
    tap(&mut app, "area");
    drag(&mut app, 0);
    for (size, dpi, insets) in [
        ((2400, 1080), 420, [96, 0, 45, 20]),
        ((1080, 2400), 420, [0, 96, 0, 64]),
        ((1280, 720), 640, [48, 0, 48, 36]),
    ] {
        app.fit(Screen { size, dpi, insets });
        for _ in 0..2 {
            for choice in [Choice::Fill, Choice::Clear, Choice::Copy, Choice::Drop] {
                let p = find(&app, choice).expect("видна кнопка рамки");
                let s = app.scene.as_ref().unwrap();
                assert!(s.toolbar_hit(p).is_none());
                assert!(!inside(s.map_area(), p));
                assert!(s.covered(p));
            }
            tap(&mut app, "palette");
        }
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_right_trigger_selects_along_the_camera_path_and_the_left_one_clears() {
    let (mut app, dir) = workshop("area-pad", Device::Gamepad);
    let push = |app: &mut App, button: Button| {
        app.gamepad(Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        });
        app.gamepad(Gamepad::default());
    };
    push(&mut app, Button::RightStick);
    let center = |a: &App| camera(a).cell_at(screen((320, 180)));
    let (start, row) = center(&app);
    for _ in 0..8 {
        app.gamepad(Gamepad {
            triggers: [0., 1.],
            left: [1., 0.],
            ..Gamepad::default()
        });
        app.advance(17);
    }
    app.gamepad(Gamepad::default());
    let (end, y) = center(&app);
    assert!(end > start && y == row);
    let tile = |a: &App, x| Tile(a.scene.as_ref().unwrap().world.cells.tile(x, row));
    assert_eq!(panel_value(&app, "undo"), 0);
    assert!(find(&app, Choice::Fill).is_none());
    push(&mut app, Button::X);
    for x in start..=end {
        assert_eq!(tile(&app, x), Tile::STONE);
    }
    assert_eq!(panel_value(&app, "undo"), 1);
    push(&mut app, Button::B);
    assert!(app.editing() && !app.scene.as_ref().unwrap().has_window());
    app.gamepad(Gamepad {
        triggers: [1., 0.],
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    assert_eq!(tile(&app, start), Tile::STONE);
    assert_eq!(tile(&app, end), Tile::AIR);
    assert_eq!(panel_value(&app, "undo"), 2);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn copy_then_rename_keeps_the_selection_and_survives_reopening_the_album() {
    let (mut app, dir) = workshop("area-name", Device::Keys);
    key(&mut app, b'G');
    drag(&mut app, 0);
    key(&mut app, 0x0d);
    let before = app.scene.as_ref().unwrap().world.digest();
    app.key(Action::Control, true);
    key(&mut app, b'C');
    app.key(Action::Control, false);
    assert!(app.naming());
    assert!(!app.editing());
    assert_eq!(
        crate::worlds::read_album(&app.worlds, None).entries().len(),
        1
    );
    for c in " Мой  дом ".chars() {
        app.type_name(c);
    }
    app.type_name('\r');
    assert!(!app.naming());
    assert!(app.editing());
    assert_eq!(before, app.scene.as_ref().unwrap().world.digest());
    expect_frame(&app, Tile::STONE, 1);
    let album = crate::worlds::read_album(&app.worlds, None);
    assert_eq!(album.entries()[0].text("title", ""), "Мой дом");
    assert!(album.entries()[0]
        .get("tiles")
        .unwrap()
        .as_bytes()
        .unwrap()
        .iter()
        .all(|&t| t == Tile::STONE.0));
    assert!(find(&app, Choice::Copy).is_some());
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn an_empty_selection_or_failed_save_does_not_change_the_album_or_history() {
    let (mut app, dir) = workshop("copy-touch", Device::Touch);
    tap(&mut app, "area");
    drag(&mut app, 0);
    press(&mut app, Choice::Copy);
    assert!(!app.naming());
    assert!(!app.worlds.join("sketches.cfg").exists());
    press(&mut app, Choice::Fill);
    let blocked = app.worlds.join("sketches.cfg.new");
    std::fs::create_dir_all(&blocked).unwrap();
    press(&mut app, Choice::Copy);
    assert!(!app.naming());
    assert!(app.scene.as_ref().unwrap().sketches.entries().is_empty());
    assert!(!app.worlds.join("sketches.cfg").exists());
    std::fs::remove_dir(&blocked).unwrap();
    press(&mut app, Choice::Copy);
    assert!(app.naming());
    app.type_name('Я');
    assert!(app.back());
    assert!(app.editing());
    let album = crate::worlds::read_album(&app.worlds, None);
    assert_eq!(album.entries()[0].text("title", ""), "Набросок 1");
    expect_frame(&app, Tile::STONE, 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn y_copies_the_pad_selection_and_b_cancels_only_the_rename() {
    let (mut app, dir) = workshop("copy-gamepad", Device::Gamepad);
    let push = |app: &mut App, b: Button| {
        app.gamepad(Gamepad {
            buttons: b.bit(),
            ..Gamepad::default()
        });
        app.gamepad(Gamepad::default());
    };
    push(&mut app, Button::RightStick);
    app.gamepad(Gamepad {
        triggers: [0., 1.],
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    push(&mut app, Button::X);
    push(&mut app, Button::Y);
    assert!(app.naming());
    push(&mut app, Button::A);
    push(&mut app, Button::B);
    assert!(app.editing());
    let album = crate::worlds::read_album(&app.worlds, None);
    assert_eq!(album.entries()[0].text("title", ""), "Набросок 1");
    assert_eq!(panel_value(&app, "undo"), 1);
    std::fs::remove_dir_all(dir).unwrap();
}

/// Набросок на языке игрока: имя, которое альбом даёт сам, окошко имени и все ответы.
#[test]
fn a_sketch_is_named_and_answered_in_every_language() {
    use crate::{
        scene::{
            editor::album::AlbumAction,
            tests::{
                language::LANGUAGES,
                proof::{hush, Proof},
            },
        },
        tr::Lang,
    };
    use mur_glitch_core::editor::palette::Brush;
    let mut proof = Proof::new("sketch");
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for device in [Device::Keys, Device::Touch, Device::Gamepad] {
            let (mut app, dir) = workshop(&format!("sketch-{code}"), Device::Keys);
            let mut look = |app: &mut App, step: &str| {
                proof.read(app.scene.as_mut().unwrap(), step);
            };
            let scene = app.scene.as_mut().unwrap();
            scene.lang = Lang::from_code(code);
            hush(scene);
            app.copy_sketch();
            look(&mut app, "no-frame");
            key(&mut app, b'G');
            drag(&mut app, 0);
            app.copy_sketch();
            look(&mut app, "empty");
            key(&mut app, 0x0d);
            app.scene.as_mut().unwrap().play_with(device);
            app.copy_sketch();
            assert!(app.naming());
            look(&mut app, "fresh");
            app.type_name('\r');
            look(&mut app, "kept");
            let title = |app: &App| {
                let entries = app.scene.as_ref().unwrap().sketches.entries();
                entries[0].text("title", "").to_owned()
            };
            let first = [
                "Набросок 1",
                "Sketch 1",
                "Boceto 1",
                "Esboço 1",
                "Sketsa 1",
                "Eskiz 1",
            ];
            assert!(first.contains(&title(&app).as_str()), "{}", title(&app));
            assert_eq!(title(&app) == first[0], code == "ru", "{code}");
            let scene = app.scene.as_mut().unwrap();
            let id = scene.sketches.entries()[0].int("id", 0);
            let editor = scene.editor.as_mut().unwrap();
            editor.panel.pick(Brush::Sketch(id));
            app.album_action(AlbumAction::Rename);
            look(&mut app, "rename");
            "Casita\r".chars().for_each(|letter| app.type_name(letter));
            assert_eq!(title(&app), "Casita");
            look(&mut app, "renamed");
            app.album_action(AlbumAction::Delete);
            look(&mut app, "sure");
            app.album_action(AlbumAction::Delete);
            look(&mut app, "deleted");
            std::fs::remove_dir_all(dir).unwrap();
        }
    }
    proof.done();
}
