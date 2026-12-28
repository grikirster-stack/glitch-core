//! Действия над выбранным наброском не рисуют на карте.
use super::*;
use crate::{worlds, Button, Gamepad};
use mur_glitch_core::editor::palette::{Brush, Palette};
use std::time::{Duration, Instant};

fn sample(name: &str, device: Device) -> (App, PathBuf) {
    let (mut app, dir) = workshop(name, device);
    let s = app.scene.as_mut().unwrap();
    for (x, tile, id) in [(12, Tile::STONE, 77), (13, Tile::COAL_ORE, 88)] {
        s.world.set_tile(x, 3, tile.0);
        let piece = s.world.capture_sketch([x, 3, 1, 1]).unwrap();
        assert!(s.sketches.add(piece, id, x.into()));
    }
    worlds::write_album(&app.worlds, &Default::default(), &s.sketches).unwrap();
    s.sketches = worlds::read_album(&app.worlds, None);
    let palette = Palette::new(&s.world.catalog, s.sketches.sketches());
    let icons = icons::Icons::new(s, &s.sketches);
    let p = &mut s.editor.as_mut().unwrap().panel;
    p.update_album(palette, icons);
    p.pick(Brush::Sketch(88));
    assert_eq!(panel_value(&app, "palette"), 1);
    (app, dir)
}

fn editor(app: &App) -> &Editor {
    app.scene.as_ref().unwrap().editor.as_ref().unwrap()
}

fn check(app: &App, selected: Option<Brush>, before: u64) {
    let s = app.scene.as_ref().unwrap();
    let disk = worlds::read_album(&app.worlds, None);
    assert_eq!(disk.entries(), s.sketches.entries());
    assert_eq!(editor(app).panel.tools.brush(), selected);
    assert_eq!(s.world.digest(), before);
    assert_eq!(panel_value(app, "undo"), 0);
}

#[test]
fn escape_keeps_the_old_name_and_enter_changes_only_the_title() {
    let (mut app, dir) = sample("album-name", Device::Keys);
    let before = app.scene.as_ref().unwrap().world.digest();
    let mut expected = worlds::read_album(&app.worlds, None).entries().to_vec();
    tap(&mut app, "rename");
    assert!(app.naming());
    app.type_name('Я');
    app.key(Action::Close, true);
    app.key(Action::Close, false);
    assert!(app.editing());
    assert_eq!(app.scene.as_ref().unwrap().sketches.entries(), expected);
    check(&app, Some(Brush::Sketch(88)), before);

    tap(&mut app, "rename");
    for ch in " Мой  дом \r".chars() {
        app.type_name(ch);
    }
    assert!(app.editing());
    expected[1].set("title", "Мой дом");
    assert_eq!(app.scene.as_ref().unwrap().sketches.entries(), expected);
    check(&app, Some(Brush::Sketch(88)), before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_late_second_tap_only_restarts_confirmation_then_delete_frees_the_slot() {
    let (mut app, dir) = sample("album-touch", Device::Touch);
    let before = app.scene.as_ref().unwrap().world.digest();
    let mut quick = *editor(&app).panel.tools.quick();
    quick[editor(&app).panel.tools.selected()] = None;
    let original = worlds::read_album(&app.worlds, None);
    tap(&mut app, "delete");
    let p = &mut app.scene.as_mut().unwrap().editor.as_mut().unwrap().panel;
    assert_eq!(p.delete.map(|(id, _)| id), Some(88));
    p.delete = Some((88, Instant::now() - Duration::from_secs(4)));
    tap(&mut app, "delete");
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(88)), before);
    tap(&mut app, "delete");
    assert_eq!(editor(&app).panel.tools.quick(), &quick);
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        &original.entries()[..1]
    );
    check(&app, None, before);
    std::fs::remove_dir_all(dir).unwrap();
}

fn push(app: &mut App, b: Button) {
    app.gamepad(Gamepad {
        buttons: b.bit(),
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
}

#[test]
fn pad_targets_the_selected_brush_and_cannot_confirm_another_sketch() {
    let (mut app, dir) = sample("album-pad", Device::Gamepad);
    let before = app.scene.as_ref().unwrap().world.digest();
    let original = worlds::read_album(&app.worlds, None);
    // В сетке первым стоит свежий 88. Переводим курсор на 77 без выбора.
    push(&mut app, Button::Right);
    push(&mut app, Button::Y);
    assert!(app.naming());
    assert_eq!(editor(&app).name.as_ref().unwrap().id, 88);
    push(&mut app, Button::A);
    push(&mut app, Button::B);
    assert!(app.editing());
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    push(&mut app, Button::X);
    assert_eq!(editor(&app).panel.delete.map(|(id, _)| id), Some(88));
    push(&mut app, Button::A);
    assert_eq!(panel_value(&app, "palette"), 0);
    push(&mut app, Button::A);
    assert_eq!(panel_value(&app, "palette"), 1);
    push(&mut app, Button::Left);
    push(&mut app, Button::X);
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(77)), before);
    push(&mut app, Button::X);
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        &original.entries()[1..]
    );
    check(&app, None, before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn closing_the_palette_or_moving_the_cursor_cancels_delete_on_pad() {
    let (mut app, dir) = sample("album-pad-exit", Device::Gamepad);
    let before = app.scene.as_ref().unwrap().world.digest();
    let original = worlds::read_album(&app.worlds, None);
    for button in [
        Button::X,
        Button::B,
        Button::A,
        Button::X,
        Button::Right,
        Button::X,
    ] {
        push(&mut app, button);
        let armed = editor(&app).panel.delete.map(|(id, _)| id);
        assert_eq!(armed, (button == Button::X).then_some(88));
    }
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(88)), before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn simultaneous_fingers_do_not_confirm_deletion() {
    let (mut app, dir) = sample("album-two-fingers", Device::Touch);
    let before = app.scene.as_ref().unwrap().world.digest();
    let (x, y) = point(&app, "delete");
    let original = worlds::read_album(&app.worlds, None);
    for id in [1, 2, 1, 2] {
        app.pointer(id, x, y, true);
    }
    for id in [1, 2] {
        app.pointer(id, x, y, false);
    }
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(88)), before);
    tap(&mut app, "delete");
    check(&app, None, before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_failed_write_preserves_the_album_and_the_selected_brush() {
    let (mut app, dir) = sample("album-blocked", Device::Keys);
    let before = app.scene.as_ref().unwrap().world.digest();
    let original = worlds::read_album(&app.worlds, None);
    std::fs::create_dir(app.worlds.join("sketches.cfg.new")).unwrap();
    tap(&mut app, "rename");
    assert!(app.naming());
    app.type_name('Я');
    app.type_name('\r');
    assert!(app.editing());
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(88)), before);
    tap(&mut app, "delete");
    tap(&mut app, "delete");
    assert_eq!(
        app.scene.as_ref().unwrap().sketches.entries(),
        original.entries()
    );
    check(&app, Some(Brush::Sketch(88)), before);
    std::fs::remove_dir_all(dir).unwrap();
}
