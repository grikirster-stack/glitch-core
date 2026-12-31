use super::*;
use crate::{scene::tests::terrace, Action, App, Device, Screen};
use mur_glitch_core::{body::TILE, catalog::Tile, terrain, world::Pace};
use std::path::PathBuf;

mod album;
mod area;
mod autosave;
mod cable;
mod furniture;
mod hover;
mod minimap;
mod paste;
mod seed;
mod switch_ui;
mod use_ui;
mod worker;

fn toggle(app: &mut App) {
    app.key(Action::Editor, true);
    app.key(Action::Editor, false);
}

fn workshop(name: &str, device: Device) -> (App, PathBuf) {
    let dir = std::env::temp_dir().join(format!("mur-view-{name}-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap().with_device(device);
    let mut scene = terrace();
    scene.world.clock.pace = Pace::Workshop;
    scene.world.hero.safe = true;
    scene.play_with(device);
    app.scene = Some(Box::new(scene));
    toggle(&mut app);
    assert!(app.editing());
    (app, dir)
}

fn camera(app: &App) -> &Camera {
    app.scene.as_ref().unwrap().editor_camera().unwrap()
}

// Те же координаты и видимый выбор, что получает проверка телефона.
fn panel_value(app: &App, key: &str) -> i32 {
    app.summary()
        .split_whitespace()
        .filter_map(|s| s.split_once('='))
        .find(|&(name, _)| name == key)
        .expect(key)
        .1
        .parse()
        .unwrap()
}

fn point(app: &App, name: &str) -> (i32, i32) {
    let axis = |suffix| panel_value(app, &format!("{name}_{suffix}"));
    (axis('x'), axis('y'))
}

fn tap(app: &mut App, name: &str) {
    let (x, y) = point(app, name);
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

#[test]
fn keyboard_and_mouse_pick_a_brush_and_f5_keeps_it_after_restart() {
    use mur_glitch_core::{editor::palette::Brush, world::save};
    let dir = std::env::temp_dir().join(format!("mur-palette-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap().with_device(Device::Keys);
    for action in [Action::Atlas, Action::WorkshopClock, Action::Enter] {
        app.key(action, true);
        app.key(action, false);
    }
    let key = |app: &mut App, vk| {
        assert!(app.editor_key(vk, true));
        app.editor_key(vk, false);
    };
    let slot = app.scene.as_ref().unwrap().world.bag.selected;
    key(&mut app, b'P');
    assert_eq!(panel_value(&app, "palette"), 0);
    key(&mut app, b'P');
    tap(&mut app, "ore");
    tap(&mut app, "brush");
    // Уголь уже есть в пятой ячейке. Медь займёт вторую.
    assert_eq!(panel_value(&app, "quick"), 4);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::COAL_ORE.0));
    key(&mut app, b'2');
    let (x, y) = point(&app, "brush");
    app.pointer(0, x + 34, y, true);
    app.pointer(0, x + 34, y, false);
    key(&mut app, 0xdd); // ] — следующий размер кисти.
    key(&mut app, b'1');
    tap(&mut app, "slot");
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::COPPER_ORE.0));
    assert_eq!(app.scene.as_ref().unwrap().world.bag.selected, slot);
    app.quick_save();
    let saved = save::decode(&std::fs::read(&app.file).unwrap()).unwrap();
    let state = saved.data.get("game").unwrap().get("editor").unwrap();
    assert_eq!(state.int("sel", -1), 1);
    assert_eq!(state.list("sizes")[0].as_int(), Some(3));
    assert_eq!(state.list("quick")[1], Brush::Tile(Tile::COPPER_ORE).pair());
    drop(app);
    let mut app = App::open(&dir).unwrap().at_last_world();
    app.key(Action::Enter, true);
    app.key(Action::Enter, false);
    assert!(app.editing());
    assert_eq!(panel_value(&app, "quick"), 1);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::COPPER_ORE.0));
    std::fs::remove_dir_all(dir).unwrap();
}

/// Издалека и вблизи мир рисуют в своём масштабе, а у обзора камера своя: небо успевает за обоими.
#[test]
fn the_sky_fits_the_overview_opened_from_afar_and_from_nearby() {
    let (mut app, dir) = workshop("sky", Device::Keys);
    toggle(&mut app);
    for (zoom, canvas) in [
        (Action::ZoomOut, (1280, 720)),
        (Action::ZoomIn, (640, 360)),
        (Action::ZoomIn, (1280, 720)),
        (Action::ZoomIn, (640, 360)),
    ] {
        app.key(zoom, true);
        app.key(zoom, false);
        for _ in 0..60 {
            app.advance(16);
        }
        assert_eq!(app.canvas(), canvas);
        for is_open in [true, false] {
            toggle(&mut app);
            assert_eq!(app.editing(), is_open);
            let (wide, tall) = app.canvas();
            let mut dots = vec![0; wide * tall];
            app.render(&mut dots);
            assert!(dots.iter().all(|dot| dot >> 24 == 0xff));
        }
    }
    std::fs::remove_dir_all(dir).unwrap();
}

/// Кнопки панели отзываются на палец, а недоступные молчат.
#[test]
fn a_tool_shines_under_a_finger_unless_it_has_nothing_to_do() {
    let (mut app, dir) = workshop("shine", Device::Touch);
    let shines = |app: &App| app.scene.as_ref().unwrap().pressed.is_some();
    tap(&mut app, "undo");
    assert!(!shines(&app), "отменять ещё нечего");
    tap(&mut app, "hand");
    assert!(shines(&app));
    for _ in 0..2 {
        app.advance(250);
    }
    assert!(!shines(&app));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn swiping_scrolls_the_palette_and_only_a_tap_picks_and_folds_it() {
    let (mut app, dir) = workshop("swipe", Device::Touch);
    let view = |app: &App| (camera(app).center(), camera(app).target());
    let before = view(&app);
    assert_eq!(panel_value(&app, "palette"), 0);
    tap(&mut app, "palette");
    let (x, y) = point(&app, "brush");
    app.pointer(7, x, y, true);
    app.pointer(7, x, y - 44, true);
    app.advance(17);
    app.pointer(7, x, y - 44, false);
    assert_eq!(panel_value(&app, "palette"), 1);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::STONE.0));
    // После прокрутки на одну строку верхняя левая кисть — песок.
    tap(&mut app, "brush");
    app.advance(17);
    assert_eq!(panel_value(&app, "palette"), 0);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::SAND.0));
    assert_eq!(view(&app), before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn cancelling_and_lifting_far_from_the_button_do_not_pick_a_brush() {
    let (mut app, dir) = workshop("cancel", Device::Touch);
    tap(&mut app, "palette");
    tap(&mut app, "ore");
    let (x, y) = point(&app, "brush");
    app.pointer(7, x, y, true);
    app.cancel_pointer(7);
    app.pointer(7, x, y, false);
    assert_eq!(panel_value(&app, "palette"), 1);
    app.pointer(7, x, y, true);
    app.pointer(7, x + 24, y, false);
    assert_eq!(panel_value(&app, "palette"), 1);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::STONE.0));
    tap(&mut app, "brush");
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::COAL_ORE.0));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn middle_click_samples_the_release_cell_but_a_drag_or_cancel_never_samples() {
    let (mut app, dir) = workshop("middle", Device::Keys);
    let cell = |app: &App, x| camera(app).cell_at(screen((x, 180)));
    let x = (310..350)
        .find(|&x| cell(&app, x) != cell(&app, x + 1))
        .unwrap();
    let (tx, ty) = cell(&app, x + 1);
    let world = &mut app.scene.as_mut().unwrap().world;
    world.set_tile(tx - 1, ty, Tile::GRASS.0);
    world.set_tile(tx, ty, Tile::DIRT.0);
    app.pointer(MIDDLE, x, 180, true);
    app.pointer(MIDDLE, x + 1, 180, false);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::DIRT.0));
    app.pointer(MIDDLE, x, 180, true);
    app.cancel_pointer(MIDDLE);
    app.pointer(MIDDLE, x, 180, true);
    app.pointer(MIDDLE, x - 10, 180, true);
    // Возвращаем камеру к прежнему месту. Это всё ещё перетаскивание.
    app.pointer(MIDDLE, x, 180, true);
    app.pointer(MIDDLE, x, 180, false);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::DIRT.0));
    assert_eq!(cell(&app, x), (tx - 1, ty));
    app.hover(x, 180);
    assert!(app.editor_key(b'Q', true));
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::GRASS.0));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn controller_browses_ore_without_zooming_then_switches_quick_slots() {
    use crate::{Button, Gamepad};
    let (mut app, dir) = workshop("pad-palette", Device::Touch);
    let before = (camera(&app).center(), camera(&app).target());
    let press = |app: &mut App, button: Button| {
        app.gamepad(Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        });
        app.advance(17);
        app.gamepad(Gamepad::default());
    };
    press(&mut app, Button::A);
    assert_eq!(panel_value(&app, "palette"), 1);
    press(&mut app, Button::RightShoulder);
    assert_eq!(panel_value(&app, "tab"), 1);
    press(&mut app, Button::Right);
    press(&mut app, Button::A);
    assert_eq!(panel_value(&app, "palette"), 0);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::COPPER_ORE.0));
    press(&mut app, Button::Right);
    assert_eq!(panel_value(&app, "quick"), 1);
    assert_eq!(panel_value(&app, "tile"), i32::from(Tile::DIRT.0));
    assert_eq!((camera(&app).center(), camera(&app).target()), before);
    assert!(app.editor_key(b'1', true));
    assert_eq!(app.device, Device::Touch);
    std::fs::remove_dir_all(dir).unwrap();
}

fn tile_under(app: &App, x: i32, y: i32) -> Tile {
    let (tx, ty) = camera(app).cell_at(screen((x, y)));
    Tile(app.scene.as_ref().unwrap().world.cells.tile(tx, ty))
}

#[test]
fn a_walk_keeps_the_undo_stack_and_apples_picked_from_a_painted_tree() {
    use mur_glitch_core::{
        catalog::Item,
        editor::palette::{Brush, Palette},
    };
    let (mut app, dir) = workshop("plants", Device::Keys);
    let (x, y) = camera(&app).cell_at(screen((320, 150)));
    let scene = app.scene.as_mut().unwrap();
    scene.world.set_tile(x, y + 1, Tile::GRASS.0);
    let n = scene.world.plants.len();
    let palette = Palette::new(&scene.world.catalog, vec![]);
    let tools = &mut scene.editor.as_mut().unwrap().panel.tools;
    tools.pick(&palette, Brush::Item(Item::SEED_APPLE));
    for down in [true, false] {
        app.pointer(0, 320, 150, down);
    }
    assert_eq!(panel_value(&app, "undo"), 1);
    toggle(&mut app);
    assert!(!app.editing());
    let world = &mut app.scene.as_mut().unwrap().world;
    assert_eq!(world.plants[n].fruit, 4);
    world.pick_plant(n);
    assert_eq!(world.plants[n].fruit, 2);
    toggle(&mut app);
    tap(&mut app, "undo");
    assert!(!app.scene.as_ref().unwrap().world.plants[n].alive);
    toggle(&mut app);
    toggle(&mut app);
    assert_eq!(panel_value(&app, "redo"), 1);
    tap(&mut app, "redo");
    let tree = &app.scene.as_ref().unwrap().world.plants[n];
    assert!(tree.alive);
    assert_eq!(tree.fruit, 2);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_fast_drag_is_one_step_and_the_right_button_erases_without_loot() {
    let (mut app, dir) = workshop("ink", Device::Keys);
    let at = |app: &App| tile_under(app, 320, 150);
    let key = |a: &mut App, k| {
        assert!(a.editor_key(k, true));
        a.editor_key(k, false);
    };
    let start = camera(&app).center();
    assert_eq!(at(&app), Tile::AIR);
    app.pointer(0, 245, 150, true);
    app.pointer(0, 410, 150, true);
    app.pointer(0, 410, 150, false);
    assert_eq!(camera(&app).center(), start);
    assert_eq!(panel_value(&app, "undo"), 1);
    for x in 245..=410 {
        assert_eq!(tile_under(&app, x, 150), Tile::STONE);
    }
    app.key(Action::Control, true);
    key(&mut app, b'Z');
    assert_eq!(at(&app), Tile::AIR);
    key(&mut app, b'Y');
    assert_eq!(at(&app), Tile::STONE);
    app.key(Action::Control, false);
    for down in [true, false] {
        app.pointer(SECOND, 320, 150, down);
    }
    assert_eq!(at(&app), Tile::AIR);
    assert_eq!(panel_value(&app, "undo"), 2);
    app.key(Action::Control, true);
    key(&mut app, b'Z');
    assert_eq!(at(&app), Tile::STONE);
    app.key(Action::Shift, true);
    key(&mut app, b'Z');
    assert_eq!(at(&app), Tile::AIR);
    assert_eq!(panel_value(&app, "redo"), 0);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_pinch_only_removes_a_fresh_stroke_and_the_os_can_cancel_a_touch() {
    let (mut app, dir) = workshop("pinch-ink", Device::Touch);
    let start = app.scene.as_ref().unwrap().world.cells.tiles().to_vec();
    let same = |a: &App| a.scene.as_ref().unwrap().world.cells.tiles() == start;
    for age in [0, 2, 3, 18, 19] {
        app.pointer(1, 320, 150, true);
        for _ in 0..age {
            app.advance(17);
        }
        assert_eq!(same(&app), age < 3);
        app.pointer(2, 420, 150, true);
        app.pointer(2, 420, 150, false);
        app.pointer(1, 320, 150, false);
        assert_eq!(same(&app), age <= 18);
        assert_eq!(panel_value(&app, "undo"), i32::from(age > 18));
    }
    tap(&mut app, "undo");
    assert!(same(&app));
    app.pointer(1, 320, 150, true);
    app.advance(70);
    assert!(!same(&app));
    app.cancel_pointer(1);
    assert!(same(&app));
    tap(&mut app, "redo");
    assert!(!same(&app));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn short_tap_places_only_at_release_and_a_map_jump_does_not_connect_the_two_places() {
    let (mut app, dir) = workshop("tap-jump", Device::Touch);
    app.pointer(0, 260, 150, true);
    app.pointer(0, 280, 150, true);
    app.pointer(0, 320, 150, false);
    assert_eq!(tile_under(&app, 260, 150), Tile::AIR);
    assert_eq!(tile_under(&app, 280, 150), Tile::AIR);
    assert_eq!(tile_under(&app, 320, 150), Tile::STONE);
    let [x, y, w, h] = app.scene.as_ref().unwrap().map_area();
    app.pointer(1, 310, 135, true);
    app.advance(70);
    assert_eq!(tile_under(&app, 310, 135), Tile::STONE);
    let before = app.scene.as_ref().unwrap().world.cells.tiles().to_vec();
    for down in [true, false] {
        app.pointer(2, x + w / 2, y + h / 3, down);
    }
    app.advance(17);
    app.pointer(1, 310, 135, false);
    assert!(app.scene.as_ref().unwrap().world.cells.tiles() == before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn triggers_paint_and_erase_at_the_center_and_dpad_moves_through_history() {
    use crate::{Button, Gamepad};
    let (mut app, dir) = workshop("triggers", Device::Gamepad);
    let press = |a: &mut App, triggers, buttons| {
        a.gamepad(Gamepad {
            triggers,
            buttons,
            ..Gamepad::default()
        });
        a.gamepad(Gamepad::default());
        tile_under(a, 320, 180)
    };
    assert_eq!(press(&mut app, [0., 1.], 0), Tile::STONE);
    assert_eq!(press(&mut app, [1., 0.], 0), Tile::AIR);
    assert_eq!(press(&mut app, [0., 0.], Button::Up.bit()), Tile::STONE);
    assert_eq!(press(&mut app, [0., 0.], Button::Down.bit()), Tile::AIR);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn arrows_and_shift_move_the_view_and_control_stops_it() {
    let (mut app, dir) = workshop("keys", Device::Keys);
    let hero = app.scene.as_ref().unwrap().world.hero.position;
    let start = camera(&app).center();
    app.key(Action::Right, true);
    app.advance(17);
    let walked = camera(&app).center();
    assert!(walked.x > start.x);
    app.key(Action::Shift, true);
    app.advance(17);
    let ran = camera(&app).center();
    assert!(ran.x - walked.x > walked.x - start.x);
    app.key(Action::Control, true);
    app.advance(17);
    assert_eq!(camera(&app).center(), ran);
    assert_eq!(app.scene.as_ref().unwrap().world.hero.position, hero);
    for action in [Action::Control, Action::Shift, Action::Right] {
        app.key(action, false);
    }
    assert!(app.editor_key(b'A', true));
    app.advance(17);
    let before_pause = camera(&app).center();
    assert!(before_pause.x < ran.x);
    assert!(app.back());
    app.editor_key(b'A', false);
    assert!(app.back());
    app.advance(17);
    assert_eq!(camera(&app).center(), before_pause);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn wheel_keeps_the_cursor_fixed_and_the_view_survives_a_walk() {
    let (mut app, dir) = workshop("wheel", Device::Keys);
    let slot = app.scene.as_ref().unwrap().world.bag.selected;
    // Указатель приходит в точках кадра, а камера считает в размере окна Godot.
    let cursor = Vec2::new(420., 120.) * (camera(&app).size().x() / crate::WIDTH as f64);
    let before = camera(&app).screen_to_world(cursor);
    let zoom = camera(&app).zoom();
    app.hover(420, 120);
    app.scroll(-1);
    app.advance(17);
    let view = camera(&app);
    assert!(view.zoom() > zoom);
    assert!(view.screen_to_world(cursor).distance_to(before) < 0.001);
    assert_eq!(app.scene.as_ref().unwrap().world.bag.selected, slot);
    // Уходим во время доводки. При новом входе сразу виден заказанный масштаб.
    let (center, target) = (view.center(), view.target());
    toggle(&mut app);
    assert!(!app.editing());
    app.advance(17);
    toggle(&mut app);
    assert_eq!(camera(&app).center(), center);
    assert_eq!(camera(&app).zoom(), target);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn drag_and_pinch_never_dig_or_reach_through_pause() {
    let (mut app, dir) = workshop("touch", Device::Touch);
    tap(&mut app, "hand");
    let world = &app.scene.as_ref().unwrap().world;
    let (hero, tiles) = (world.hero.position, world.cells.tiles().to_vec());
    let start = camera(&app).center();
    app.pointer(7, 320, 180, true);
    app.pointer(7, 280, 180, true);
    app.advance(17);
    assert!(camera(&app).center().x > start.x);
    let zoom = camera(&app).zoom();
    app.pointer(3, 360, 180, true);
    app.pointer(3, 420, 180, true);
    app.advance(17);
    assert!(camera(&app).zoom() > zoom);
    app.pointer(3, 420, 180, false);
    app.pointer(7, 280, 180, false);
    let view = |app: &App| (camera(app).center(), camera(app).target());
    let before = view(&app);
    // Пауза прерывает жест, даже если палец остался на экране.
    app.pointer(4, 310, 170, true);
    assert!(app.back());
    assert!(!app.editing());
    app.pointer(4, 360, 170, true);
    app.pointer(4, 360, 170, false);
    app.scroll(-1);
    app.advance(17);
    assert!(app.back());
    assert!(app.editing());
    app.advance(17);
    assert_eq!(view(&app), before);
    let world = &app.scene.as_ref().unwrap().world;
    assert_eq!(world.hero.position, hero);
    assert!(world.cells.tiles() == tiles, "Жест изменил клетки мира");
    assert_eq!(app.taps, [0; 2]);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn render_both_zoom_limits_with_most_of_the_frame_outside_the_map() {
    let (mut app, dir) = workshop("edges", Device::Keys);
    let (w, h) = app.fit(Screen::default());
    let end = Vec2::new(terrain::WIDTH as f64, terrain::HEIGHT as f64) * TILE;
    for (outside, edge) in [
        (Vec2::new(-200., -100.), Vec2::default()),
        (end.offset(200., 100.), end),
    ] {
        for (steps, zoom) in [(-12., 0.55), (12., 4.4)] {
            let scene = app.scene.as_mut().unwrap();
            let view = &mut scene.editor.as_mut().unwrap().camera;
            view.jump_to(outside);
            view.zoom_by(steps, None);
            for _ in 0..32 {
                app.advance(17);
            }
            assert_eq!(camera(&app).center(), edge);
            assert_eq!(camera(&app).zoom(), zoom);
            let mut pixels = vec![0; w * h];
            app.render(&mut pixels);
            assert!(pixels.iter().any(|&p| p != pixels[0]));
        }
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn start_flag_from_a_tap_or_drag_sets_the_trial_spawn_and_survives_reload() {
    use mur_glitch_core::{
        body::{cell_of, center},
        world::save,
        worldgen::Cell,
    };
    for device in [Device::Keys, Device::Touch] {
        let dir = std::env::temp_dir().join(format!("mur-start-{device:?}-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap().with_device(device);
        for action in [
            Action::Atlas,
            Action::WorkshopClock,
            Action::Use,
            Action::Enter,
        ] {
            app.key(action, true);
            app.key(action, false);
        }
        let source = app.file.clone();
        let camp = app.scene.as_ref().unwrap().world.spawn;
        let (x, y) = camera(&app).cell_at(screen((321, 157)));
        let at = Cell { x, y };
        let scene = app.scene.as_mut().unwrap();
        for col in x..=x + 6 {
            for row in [y - 1, y] {
                scene.world.set_tile(col, row, Tile::AIR.0);
            }
            scene.world.set_tile(col, y + 1, Tile::STONE.0);
        }
        assert!(scene.world.start_fits(at));
        // На первом экране палитры флаг последний. На телефоне долистаем вниз.
        if device == Device::Touch {
            tap(&mut app, "palette");
        }
        let (bx, by) = point(&app, "brush");
        let (side, row) = if device == Device::Touch {
            app.pointer(7, bx, by, true);
            app.pointer(7, bx, by - 132, true);
            app.pointer(7, bx, by - 132, false);
            (44, 1)
        } else {
            (34, 4)
        };
        for down in [true, false] {
            app.pointer(7, bx + side, by + side * row, down);
        }
        app.pointer(4, 321, 157, true);
        if device == Device::Keys {
            app.pointer(4, 374, 157, true);
            app.pointer(4, 374, 157, false);
        } else {
            // Короткое касание завершается до TOUCH_WAIT.
            app.pointer(4, 321, 157, false);
        }
        let expected = center((x, y)).offset(0., -4.);
        let w = &app.scene.as_ref().unwrap().world;
        assert_eq!(w.start_cell(), Some(at));
        assert_eq!(w.spawn, expected);
        assert_eq!(w.camp_spawn(), camp);
        app.quick_save();
        drop(app);
        let mut app = App::open(&dir).unwrap().with_device(device).at_last_world();
        app.key(Action::Enter, true);
        app.key(Action::Enter, false);
        assert!(app.editing());
        assert_ne!(
            cell_of(app.scene.as_ref().unwrap().world.hero.position),
            (x, y)
        );
        let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
        app.render(&mut pixels);
        assert!(app.back());
        app.play_map().unwrap();
        assert_eq!(
            cell_of(app.scene.as_ref().unwrap().world.hero.position),
            (x, y)
        );
        app.return_to_workshop().unwrap();
        assert_eq!(app.scene.as_ref().unwrap().world.start_cell(), Some(at));
        let disk = save::decode(&std::fs::read(&source).unwrap()).unwrap();
        let world = disk.data.get("world").unwrap();
        assert_eq!(world.get("camp_spawn"), Some(&camp.into()));
        assert_eq!(world.get("spawn_point"), Some(&expected.into()));
        // Стирание поверх записанного старта возвращает именно прежний лагерь.
        app.editor_key(b'X', true);
        app.editor_key(b'X', false);
        app.editor_key(0xdb, true);
        app.editor_key(0xdb, false);
        for down in [true, false] {
            app.pointer(5, 321, 157, down);
        }
        let w = &app.scene.as_ref().unwrap().world;
        assert_eq!(w.start_cell(), None);
        assert_eq!(w.spawn, camp);
        tap(&mut app, "undo");
        assert_eq!(app.scene.as_ref().unwrap().world.spawn, expected);
        // Если выбрали прогулку, запускаем с места котика, даже при флаге.
        toggle(&mut app);
        let here = app.scene.as_ref().unwrap().world.hero.position;
        assert_ne!(here, expected);
        assert!(app.back());
        app.play_map().unwrap();
        assert_eq!(app.scene.as_ref().unwrap().world.hero.position, here);
        app.return_to_workshop().unwrap();
        assert!(app.editing());
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn editor_survives_saving_and_a_trip_to_the_trial_map() {
    use mur_glitch_core::world::save;
    let (mut app, dir) = workshop("trial-editor", Device::Keys);
    app.scene = None;
    for action in [
        Action::Atlas,
        Action::WorkshopClock,
        Action::Use,
        Action::Enter,
    ] {
        app.key(action, true);
        app.key(action, false);
    }
    let source = app.file.clone();
    let hero = app.scene.as_ref().unwrap().world.hero.position;
    app.pointer(MIDDLE, 340, 185, true);
    app.pointer(MIDDLE, 195, 198, true);
    app.pointer(MIDDLE, 0, 0, false);
    app.scroll(-2);
    app.advance(17);
    let at = camera(&app).center();
    let target = camera(&app).target();
    assert!(at.distance_to(hero) > 100.);
    app.key(Action::Control, true);
    app.key(Action::Save, true);
    app.key(Action::Save, false);
    app.key(Action::Control, false);
    let load = || save::decode(&std::fs::read(&source).unwrap()).unwrap();
    let saved = load();
    let view = saved.data.get("game").unwrap().get("editor").unwrap();
    assert_eq!(view.float("x", 0.), at.x());
    assert_eq!(view.float("zoom", 0.), target);
    assert_eq!(app.scene.as_ref().unwrap().world.hero.position, hero);
    let camp = {
        let w = &app.scene.as_ref().unwrap().world;
        w.stand_near(w.spawn)
    };
    assert!(app.back());
    app.play_map().unwrap();
    assert_eq!(app.scene.as_ref().unwrap().world.hero.position, camp);
    let copy = app.file.clone();
    assert!(!app.editing() && copy.is_file());
    app.return_to_workshop().unwrap();
    assert!(app.editing() && !copy.exists());
    assert_eq!(camera(&app).center(), at);
    assert_eq!(camera(&app).zoom(), target);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn mini_map_and_controller_move_the_camera_only_in_a_workshop() {
    use crate::{Button, Gamepad};
    let (mut app, dir) = workshop("controller", Device::Touch);
    let [x, y, w, h] = app.scene.as_ref().unwrap().map_area();
    for down in [true, false] {
        app.pointer(1, x + w / 2, y + h / 2, down);
    }
    assert_eq!(camera(&app).center(), Vec2::new(5120., 1440.));
    let press = |app: &mut App, key: Button| {
        app.gamepad(Gamepad {
            buttons: key.bit(),
            ..Gamepad::default()
        });
        app.gamepad(Gamepad::default());
    };
    let zoom = camera(&app).target();
    press(&mut app, Button::RightShoulder);
    assert!(camera(&app).target() > zoom);
    press(&mut app, Button::Back);
    assert!(!app.editing());
    press(&mut app, Button::Back);
    assert!(app.editing());
    toggle(&mut app);
    app.scene.as_mut().unwrap().world.voyage.flight = Some(2.99);
    toggle(&mut app);
    assert!(!app.editing());
    app.scene.as_mut().unwrap().world.voyage.flight = None;
    app.scene.as_mut().unwrap().world.clock.pace = Pace::Game;
    toggle(&mut app);
    assert!(!app.editing());
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_workshop_from_godot_keeps_its_view_when_leaving_without_a_walk() {
    use mur_glitch_core::world::save;
    let (mut app, dir) = workshop("copy", Device::Keys);
    app.first_write = true;
    app.file = dir.join("worlds").join("import.mgw");
    let original = app.file.clone();
    std::fs::create_dir_all(&app.worlds).unwrap();
    std::fs::write(&original, b"original").unwrap();
    app.key(Action::Right, true);
    app.advance(100);
    let expected = camera(&app).center();
    app.store().unwrap();
    assert_ne!(app.file, original);
    assert_eq!(std::fs::read(original).unwrap(), b"original");
    let data = save::decode(&std::fs::read(&app.file).unwrap())
        .unwrap()
        .data;
    let view = data.get("game").unwrap().get("editor").unwrap();
    assert_eq!(view.float("x", 0.), expected.x());
    std::fs::remove_dir_all(dir).unwrap();
}
