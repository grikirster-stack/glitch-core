//! Через App проверяем точку привязки и момент вставки на разных устройствах.
use super::*;
use crate::{Button, Gamepad};
use mur_glitch_core::editor::palette::Brush;

fn key(app: &mut App, code: u8) {
    assert!(app.editor_key(code, true));
    app.editor_key(code, false);
}

fn latest(app: &mut App) {
    app.key(Action::Control, true);
    key(app, b'V');
    app.key(Action::Control, false);
}

fn sample(name: &str, device: Device) -> (App, PathBuf) {
    let (mut app, dir) = workshop(name, device);
    let s = app.scene.as_mut().unwrap();
    // Два разных камня, пробел и пустая клетка слева.
    for (x, t) in [Tile::AIR, Tile::STONE, Tile::AIR, Tile::COAL_ORE]
        .into_iter()
        .enumerate()
    {
        s.world.set_tile(12 + x as i32, 3, t.0);
    }
    let piece = s.world.capture_sketch([12, 3, 4, 1]).unwrap();
    assert!(s.sketches.add(piece, 77, 1));
    let palette =
        mur_glitch_core::editor::palette::Palette::new(&s.world.catalog, s.sketches.sketches());
    let icons = icons::Icons::new(s, &s.sketches);
    let p = &mut s.editor.as_mut().unwrap().panel;
    p.update_album(palette, icons);
    if device != Device::Keys {
        // Выбор первой ячейки последней вкладки без физической клавиатуры.
        p.pick(Brush::Sketch(77));
        p.open = false;
    }
    (app, dir)
}

fn row(app: &App, at: (i32, i32)) -> [Tile; 4] {
    let (x, y) = camera(app).cell_at(screen(at));
    let cells = &app.scene.as_ref().unwrap().world.cells;
    [-2, -1, 0, 1].map(|dx| Tile(cells.tile(x + dx, y)))
}

const LEFT: [Tile; 4] = [Tile::AIR, Tile::STONE, Tile::AIR, Tile::COAL_ORE];
const RIGHT: [Tile; 4] = [Tile::COAL_ORE, Tile::AIR, Tile::STONE, Tile::AIR];
const A: (i32, i32) = (276, 125);
const B: (i32, i32) = (364, 156);

#[test]
fn ctrl_v_f_and_drag_place_once_then_undo_the_whole_row() {
    let (mut app, dir) = sample("paste-keys", Device::Keys);
    latest(&mut app);
    assert_eq!(row(&app, A), [Tile::AIR; 4]);
    app.pointer(0, A.0, A.1, true);
    assert_eq!(row(&app, A), LEFT);
    app.pointer(0, B.0, B.1, true);
    app.advance(150);
    app.pointer(0, B.0, B.1, false);
    assert_eq!(row(&app, B), [Tile::AIR; 4]);
    assert_eq!(panel_value(&app, "undo"), 1);
    key(&mut app, b'F');
    for down in [true, false] {
        app.pointer(0, B.0, B.1, down);
    }
    assert_eq!(row(&app, B), RIGHT);
    tap(&mut app, "undo");
    assert_eq!(row(&app, A), LEFT);
    assert_eq!(row(&app, B), [Tile::AIR; 4]);
    tap(&mut app, "redo");
    assert_eq!(row(&app, B), RIGHT);
    let s = app.scene.as_ref().unwrap();
    let raw = s
        .sketches
        .find(77)
        .unwrap()
        .get("tiles")
        .unwrap()
        .as_bytes()
        .unwrap();
    assert_eq!(raw, LEFT.map(|t| t.0));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn dragging_moves_only_the_preview_and_a_pinch_never_pastes() {
    let (mut app, dir) = sample("paste-touch", Device::Touch);
    tap(&mut app, "flip");
    app.pointer(0, A.0, A.1, true);
    app.advance(500);
    app.pointer(0, B.0, B.1, true);
    assert_eq!(panel_value(&app, "undo"), 0);
    app.pointer(0, B.0, B.1, false);
    assert_eq!(row(&app, B), RIGHT);
    assert_eq!(row(&app, A), [Tile::AIR; 4]);
    assert_eq!(panel_value(&app, "undo"), 1);
    app.pointer(1, A.0, A.1, true);
    app.advance(500);
    app.pointer(2, B.0, B.1, true);
    app.pointer(2, B.0 + 20, B.1, true);
    app.pointer(2, B.0 + 20, B.1, false);
    app.pointer(1, A.0, A.1, false);
    assert_eq!(panel_value(&app, "undo"), 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn controller_y_flips_and_the_trigger_places_only_once() {
    let (mut app, dir) = sample("paste-pad", Device::Gamepad);
    app.gamepad(Gamepad {
        buttons: Button::Y.bit(),
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    let shot = Gamepad {
        triggers: [0., 1.],
        ..Gamepad::default()
    };
    app.gamepad(shot);
    app.advance(200);
    app.gamepad(Gamepad::default());
    let s = app.scene.as_ref().unwrap();
    let e = s.editor.as_ref().unwrap();
    let (x, y) = e.camera.cell_at(e.camera.size() * 0.5);
    assert_eq!(Tile(s.world.cells.tile(x, y)), Tile::STONE);
    assert_eq!(e.history.sketches_placed, 1);
    std::fs::remove_dir_all(dir).unwrap();
}
