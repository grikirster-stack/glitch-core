use super::*;
use mur_glitch_core::{catalog::Machine, worldgen::Cell};

fn cell(app: &App, x: i32, y: i32) -> Cell {
    let (x, y) = camera(app).cell_at(screen((x, y)));
    Cell { x, y }
}

fn chest(app: &App, at: Cell) -> bool {
    let world = &app.scene.as_ref().unwrap().world;
    world
        .building_at(at)
        .is_some_and(|i| world.buildings[i].kind == Machine::Chest)
}

fn key(app: &mut App, vk: u8) {
    assert!(app.editor_key(vk, true));
    app.editor_key(vk, false);
}

// Даже у широкой кисти обводка постройки занимает ровно одну клетку.
fn outline(app: &App, at: Cell, color: u32) {
    let scene = app.scene.as_ref().unwrap();
    let (w, h) = scene.shape.size;
    let mut dots = vec![0; (w * h) as usize];
    scene.draw_brush_outline(&mut Canvas::new(&mut dots, (w, h)));
    let corner = |n: i32| {
        let p = Vec2::new(f64::from(at.x + n), f64::from(at.y + n)) * TILE;
        (camera(app).world_to_screen(p) * 0.5).rounded()
    };
    let (a, b) = (corner(0), corner(1));
    assert_eq!(dots[(a.y as i32 * w + a.x as i32) as usize], color);
    let sides = b - a;
    assert_eq!(
        // Над сундуком есть подпись того же цвета. Измеряем всю полосу
        // высотой в одну клетку, включая оба края рамки.
        dots[(a.y as i32 * w) as usize..(b.y as i32 * w) as usize]
            .iter()
            .filter(|&&c| c == color)
            .count(),
        2 * (sides.x + sides.y) as usize - 4
    );
}

#[test]
fn a_wide_brush_lays_one_straight_row_of_chests_in_one_step() {
    let (mut app, dir) = workshop("chest-row", Device::Keys);
    key(&mut app, b'9');
    key(&mut app, 0xdd); // ] — размер 3
    let y = (135..160)
        .find(|&y| cell(&app, 320, y) != cell(&app, 320, y + 1))
        .unwrap();
    let first = cell(&app, 320, y);
    let last = cell(&app, 380, y);
    app.hover(320, y);
    app.advance(17);
    let world = &mut app.scene.as_mut().unwrap().world;
    let before = world.buildings.len();
    world.set_tile(first.x, first.y, Tile::WATER.0);
    outline(&app, first, 0xffff7366);
    app.scene
        .as_mut()
        .unwrap()
        .world
        .set_tile(first.x, first.y, Tile::AIR.0);
    outline(&app, first, 0xff73ff99);

    app.pointer(0, 320, y, true);
    assert!(chest(&app, first));
    // Дрожание на границе клеток, затем движение вправо и уход в сторону.
    app.pointer(0, 320, y + 1, true);
    app.pointer(0, 380, y + 20, true);
    app.pointer(0, 380, y - 70, true);
    outline(&app, last, 0xff73ff99);
    app.pointer(0, 380, y - 70, false);
    app.hover(380, y);
    app.advance(17);
    outline(&app, last, 0xffff7366);
    let row = |app: &App| {
        assert_eq!(
            app.scene.as_ref().unwrap().world.buildings.len(),
            before + (last.x - first.x + 1) as usize
        );
        for x in first.x..=last.x {
            assert!(chest(app, Cell { x, ..first }));
        }
    };
    row(&app);
    assert_eq!(panel_value(&app, "undo"), 1);
    app.key(Action::Control, true);
    key(&mut app, b'Z');
    assert_eq!(app.scene.as_ref().unwrap().world.buildings.len(), before);
    key(&mut app, b'Y');
    app.key(Action::Control, false);
    row(&app);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn tapping_places_a_chest_on_release_and_the_toolbar_brings_it_back() {
    let (mut app, dir) = workshop("chest-touch", Device::Touch);
    // Вторая ячейка на три места левее центра ряда, девятая на четыре правее.
    let (x, y) = point(&app, "slot");
    let mid = app.scene.as_ref().unwrap().shape.size.0 / 2;
    for down in [true, false] {
        app.pointer(0, mid + (mid - x) * 4 / 3, y, down);
    }
    assert_eq!(panel_value(&app, "quick"), 8);
    let at = cell(&app, 320, 150);
    app.pointer(1, 320, 150, true);
    assert!(!chest(&app, at));
    app.pointer(1, 320, 150, false);
    assert!(chest(&app, at));
    tap(&mut app, "undo");
    assert!(!chest(&app, at));
    tap(&mut app, "redo");
    assert!(chest(&app, at));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn turning_a_mirror_takes_the_whole_press_even_with_a_stone_brush() {
    let (mut app, dir) = workshop("turn-mirror", Device::Keys);
    let at = cell(&app, 320, 150);
    app.scene
        .as_mut()
        .unwrap()
        .world
        .build(Machine::Mirror, at)
        .unwrap();
    let direction = |app: &App| {
        let world = &app.scene.as_ref().unwrap().world;
        world.beams.placed()[world.building_at(at).unwrap()].dir
    };
    let before = direction(&app);
    app.pointer(0, 320, 150, true);
    let after = direction(&app);
    assert_ne!(before, after);
    app.pointer(0, 380, 150, true);
    app.pointer(0, 380, 150, false);
    assert_eq!(direction(&app), after);
    assert_eq!(tile_under(&app, 380, 150), Tile::AIR);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert_eq!(direction(&app), before);
    tap(&mut app, "redo");
    assert_eq!(direction(&app), after);
    key(&mut app, b'H');
    for down in [true, false] {
        app.pointer(SECOND, 320, 150, down);
    }
    assert_eq!(direction(&app), after + 1);
    tap(&mut app, "undo");
    assert_eq!(direction(&app), after);
    app.hover(320, 150);
    key(&mut app, b'R');
    assert_eq!(direction(&app), after + 1);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn keyboard_and_brush_toggle_a_lever_without_painting_over_it() {
    let (mut app, dir) = workshop("use-lever", Device::Keys);
    let at = cell(&app, 320, 150);
    let world = &mut app.scene.as_mut().unwrap().world;
    world.build(Machine::Lever, at).unwrap();
    let i = world.building_at(at).unwrap();
    let open = |app: &App| {
        matches!(
            app.scene.as_ref().unwrap().world.beams.placed()[i].device,
            mur_glitch_core::beams::Device::Gate { open: true, .. }
        )
    };
    let before = open(&app);
    app.hover(320, 150);
    key(&mut app, b'E');
    assert_ne!(open(&app), before);
    app.pointer(0, 320, 150, true);
    app.pointer(0, 380, 150, true);
    app.pointer(0, 380, 150, false);
    assert_eq!(open(&app), before);
    assert_eq!(tile_under(&app, 380, 150), Tile::AIR);
    assert_eq!(panel_value(&app, "undo"), 0);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_brush_and_a_stationary_hand_open_the_existing_chest() {
    for (device, hand, name) in [
        (Device::Keys, false, "click-chest"),
        (Device::Touch, false, "tap-chest"),
        (Device::Keys, true, "hand-chest"),
    ] {
        let (mut app, dir) = workshop(name, device);
        let at = cell(&app, 320, 150);
        app.scene
            .as_mut()
            .unwrap()
            .world
            .build(Machine::Chest, at)
            .unwrap();
        if hand {
            key(&mut app, b'H');
        }
        for down in [true, false] {
            app.pointer(0, 320, 150, down);
        }
        app.advance(100);
        let scene = app.scene.as_ref().unwrap();
        assert!(scene.has_window(), "{name}");
        assert_eq!(scene.world.opened(), scene.world.building_at(at));
        assert_eq!(scene.editor.as_ref().unwrap().history.undo_len(), 0);
        assert!(app.back());
        assert!(app.editing());
        assert!(app.scene.as_ref().unwrap().world.opened().is_none());
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn a_click_lights_the_charge_and_undo_brings_the_map_back() {
    let (mut app, dir) = workshop("charge", Device::Keys);
    let at = cell(&app, 320, 150);
    let world = &mut app.scene.as_mut().unwrap().world;
    for x in at.x - 5..=at.x + 5 {
        world.set_tile(x, at.y + 1, Tile::STONE.0);
        world.set_tile(x, at.y + 2, Tile::STONE.0);
    }
    world.build(Machine::Dynamite, at).unwrap();
    let click = |app: &mut App, words: &str| {
        for down in [true, false] {
            app.pointer(0, 320, 150, down);
        }
        let notes = app.scene.as_ref().unwrap().notes.notes();
        assert!(notes.iter().any(|note| note.original() == words), "{words}");
    };
    let burns = |app: &App| {
        let world = &app.scene.as_ref().unwrap().world;
        world.building_at(at).map(|i| world.is_fused(i))
    };
    let rock = |app: &App| {
        let cells = &app.scene.as_ref().unwrap().world.cells;
        (at.x - 5..=at.x + 5)
            .filter(|&x| cells.solid(cells.tile(x, at.y + 2)))
            .count()
    };
    click(&mut app, "Фитиль горит! Взрыв через 3 с");
    assert_eq!(burns(&app), Some(true));
    click(&mut app, "Фитиль потушен");
    assert_eq!(burns(&app), Some(false));
    click(&mut app, "Фитиль горит! Взрыв через 3 с");
    assert_eq!(panel_value(&app, "undo"), 0);
    app.scene.as_mut().unwrap().editor.as_mut().unwrap().dirty = false;
    for _ in 0..190 {
        app.advance(17);
    }
    assert_eq!(burns(&app), None);
    assert!(rock(&app) < 11);
    assert!(app.scene.as_ref().unwrap().editor.as_ref().unwrap().dirty);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert_eq!(burns(&app), Some(false));
    assert_eq!(rock(&app), 11);
    std::fs::remove_dir_all(dir).unwrap();
}
