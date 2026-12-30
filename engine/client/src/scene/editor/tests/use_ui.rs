//! Настройка из обзора (Player.edit_use). Котик остался в другом конце площадки.
use super::*;
use mur_glitch_core::{body::center, catalog::Machine, worldgen::Cell};

const AT: Cell = Cell { x: 123, y: 10 };

fn far(name: &str, device: Device) -> (App, PathBuf) {
    let (mut app, dir) = workshop(name, device);
    let scene = app.scene.as_mut().unwrap();
    let aim = center((AT.x, AT.y));
    assert!(aim.distance_to(scene.world.hero.position) > 90.);
    let e = scene.editor.as_mut().unwrap();
    e.camera.jump_to(aim);
    e.dirty = false;
    (app, dir)
}

fn scene(app: &App) -> &Scene {
    app.scene.as_ref().unwrap()
}

fn press_e(app: &mut App) {
    app.hover(320, 180);
    assert!(app.editor_key(b'E', true));
    app.editor_key(b'E', false);
}

fn click(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

fn open_with_hand(app: &mut App) {
    tap(app, "hand");
    // Ведём камеру за саму постройку. Она остаётся под пальцем при отпускании.
    let before = camera(app).center();
    app.pointer(1, 320, 180, true);
    app.pointer(1, 370, 180, true);
    app.pointer(1, 370, 180, false);
    assert_ne!(camera(app).center(), before);
    assert_eq!(camera(app).cell_at(screen((370, 180))), (AT.x, AT.y));
    assert!(!scene(app).has_window());
    app.pointer(1, 370, 180, true);
    assert!(!scene(app).has_window());
    app.pointer(1, 370, 180, false);
}

#[test]
fn distant_panels_survive_editor_ticks_and_accept_input_without_a_stroke() {
    for (device, kind, name) in [
        (Device::Keys, Machine::Screen, "screen-e"),
        (Device::Touch, Machine::Screen, "screen-hand"),
        (Device::Keys, Machine::Neuron, "neuron-e"),
        (Device::Touch, Machine::Neuron, "neuron-hand"),
    ] {
        let (mut app, dir) = far(name, device);
        app.scene.as_mut().unwrap().world.build(kind, AT).unwrap();
        if device == Device::Keys {
            press_e(&mut app);
        } else {
            open_with_hand(&mut app);
        }
        assert!(scene(&app).has_window(), "{name}");
        for _ in 0..10 {
            app.advance(100);
        }
        if kind == Machine::Screen {
            assert!(app.writing_sign());
            app.type_sign('М');
            assert_eq!(scene(&app).world.display(AT).unwrap().letter(), Some('М'));
        } else {
            assert!(scene(&app).neuron.is_some());
            // Середина кнопки положительного урока в окне 640 × 360.
            click(&mut app, 476, 189);
            assert_eq!(scene(&app).world.neuron(AT).unwrap().lessons, 1);
        }
        app.advance(100);
        assert!(scene(&app).has_window());
        assert!(app.back());
        assert!(app.editing() && !scene(&app).has_window());
        let e = scene(&app).editor.as_ref().unwrap();
        assert!(e.dirty);
        assert_eq!((e.history.undo_len(), e.history.redo_len()), (0, 0));
        std::fs::remove_dir_all(dir).unwrap();
    }
}

/// Запись окон не закрывает: набирать надпись можно и дальше.
#[test]
fn f5_leaves_the_panel_open_and_the_new_letter_survives_restarting_the_workshop() {
    let dir = std::env::temp_dir().join(format!("mur-sign-editor-{}", std::process::id()));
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
    let s = app.scene.as_mut().unwrap();
    s.editor
        .as_mut()
        .unwrap()
        .camera
        .jump_to(center((AT.x, AT.y)));
    s.world.build(Machine::Screen, AT).unwrap();
    press_e(&mut app);
    assert!(app.writing_sign());
    app.type_sign('М');
    app.quick_save();
    assert!(app.writing_sign());
    assert!(!scene(&app).editor.as_ref().unwrap().dirty);
    drop(app);
    let mut app = App::open(&dir).unwrap().at_last_world();
    app.key(Action::Enter, true);
    app.key(Action::Enter, false);
    assert!(app.editing());
    assert_eq!(scene(&app).world.display(AT).unwrap().letter(), Some('М'));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_brush_opens_a_screen_but_turns_a_neuron() {
    let (mut app, dir) = far("logic-brush", Device::Keys);
    let (x, y) = camera(&app).cell_at(screen((400, 180)));
    let neuron = Cell { x, y };
    let world = &mut app.scene.as_mut().unwrap().world;
    world.build(Machine::Screen, AT).unwrap();
    world.build(Machine::Neuron, neuron).unwrap();
    let before = world.neuron(neuron).unwrap().dir;
    click(&mut app, 320, 180);
    assert!(app.writing_sign());
    assert!(app.back());
    assert_eq!(panel_value(&app, "undo"), 0);
    click(&mut app, 400, 180);
    assert!(!scene(&app).has_window());
    assert_ne!(scene(&app).world.neuron(neuron).unwrap().dir, before);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert_eq!(scene(&app).world.neuron(neuron).unwrap().dir, before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_hand_and_e_switch_the_door_but_only_painting_it_enters_history() {
    let (mut app, dir) = far("door-use", Device::Keys);
    let s = app.scene.as_mut().unwrap();
    s.world.set_tile(AT.x, AT.y, Tile::DOOR.0);
    press_e(&mut app);
    assert_eq!(tile_under(&app, 320, 180), Tile::DOOR_OPEN);
    assert!(scene(&app).editor.as_ref().unwrap().dirty);
    tap(&mut app, "hand");
    click(&mut app, 320, 180);
    assert_eq!(tile_under(&app, 320, 180), Tile::DOOR);
    assert_eq!(panel_value(&app, "undo"), 0);
    tap(&mut app, "paint");
    click(&mut app, 320, 180);
    assert_eq!(tile_under(&app, 320, 180), Tile::STONE);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert_eq!(tile_under(&app, 320, 180), Tile::DOOR);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_editor_ignores_distance_only_while_the_machine_is_still_there() {
    for (name, kind) in [
        ("storage-gone", Machine::Storage),
        ("screen-gone", Machine::Screen),
        ("neuron-gone", Machine::Neuron),
    ] {
        let (mut app, dir) = far(name, Device::Keys);
        app.scene.as_mut().unwrap().world.build(kind, AT).unwrap();
        press_e(&mut app);
        app.advance(100);
        assert!(scene(&app).has_window());
        let w = &mut app.scene.as_mut().unwrap().world;
        w.pick_up(w.building_at(AT).unwrap()).unwrap();
        app.advance(100);
        assert!(app.editing() && !scene(&app).has_window());
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn the_storage_panel_uses_the_clicked_board_while_the_hero_stays_home() {
    use mur_glitch_core::{catalog::Item, inventory::Stack, world::Answer};
    for (device, name, button) in [
        (Device::Keys, "storage-e", (460, 284)),
        (Device::Touch, "storage-hand", (480, 321)),
    ] {
        let (mut app, dir) = far(name, device);
        let s = app.scene.as_mut().unwrap();
        s.fit(crate::screen::STAGE, device);
        let world = &mut s.world;
        let home = world.hero.position;
        assert!(home.distance_to(center((AT.x, AT.y))) > 130.);
        let chest = Cell { x: AT.x + 2, ..AT };
        world.build(Machine::Storage, AT).unwrap();
        world.build(Machine::Chest, chest).unwrap();
        world.bag.slots.fill(Stack::EMPTY);
        world.bag.slots[2] = Stack::new(Item::LOG, 31);
        world.bag.selected = 2;
        if device == Device::Keys {
            press_e(&mut app);
        } else {
            open_with_hand(&mut app);
        }
        let s = scene(&app);
        assert!(s.board.is_some());
        assert_eq!(s.world.voyage.board, Some(AT));
        assert_eq!(s.world.bag.slots[2].count, 31);
        app.advance(100);
        assert!(scene(&app).board.is_some());
        click(&mut app, button.0, button.1);
        let s = scene(&app);
        assert_eq!(s.world.bag.slots[2], Stack::new(Item::LOG, 1), "{name}");
        assert_eq!(s.world.bag.selected, 2);
        assert_eq!(s.world.hero.position, home);
        let cargo = s.world.buildings[s.world.building_at(chest).unwrap()]
            .chest
            .as_ref()
            .unwrap();
        assert_eq!(cargo.slots[0], Stack::new(Item::LOG, 30));
        assert_eq!(s.editor.as_ref().unwrap().history.undo_len(), 0);
        assert!(app.back());
        assert!(app.editing() && !scene(&app).has_window());
        let w = &mut app.scene.as_mut().unwrap().world;
        assert!(matches!(w.store_cargo(false), Some(Answer::Far)));
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn opening_a_second_distant_board_does_not_move_the_store() {
    let (mut app, dir) = far("storage-other", Device::Keys);
    let primary = Cell { x: AT.x - 12, ..AT };
    let w = &mut app.scene.as_mut().unwrap().world;
    w.build(Machine::Storage, primary).unwrap();
    w.build(Machine::Storage, AT).unwrap();
    press_e(&mut app);
    assert!(scene(&app).board.is_some());
    app.advance(100);
    assert_eq!(scene(&app).world.voyage.board, Some(primary));
    assert!(!scene(&app).has_window());
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_storage_button_waits_before_building_the_rocket_in_the_editor() {
    use mur_glitch_core::inventory::Stack;
    let (mut app, dir) = far("storage-rocket", Device::Keys);
    let world = &mut app.scene.as_mut().unwrap().world;
    let home = world.hero.position;
    world.build(Machine::Storage, AT).unwrap();
    world
        .build(Machine::Chest, Cell { x: AT.x - 1, ..AT })
        .unwrap();
    world.count_cargo();
    world.bag.slots.fill(Stack::EMPTY);
    for line in &world.voyage.cargo {
        let stack = Stack::new(line.item, line.need);
        assert!(world.bag.add(&world.catalog, stack).is_empty());
    }
    press_e(&mut app);
    click(&mut app, 460, 284);
    assert!(scene(&app).world.voyage.ready);
    click(&mut app, 460, 284);
    assert!(scene(&app).board.is_some());
    assert!(scene(&app).world.voyage.rocket.is_none());
    for _ in 0..42 {
        app.scene.as_mut().unwrap().step_board();
    }
    click(&mut app, 460, 284);
    assert!(!scene(&app).has_window());
    assert!(scene(&app).world.is_loaded());
    assert_eq!(scene(&app).world.hero.position, home);
    std::fs::remove_dir_all(dir).unwrap();
}
