//! Интервал сеятеля меряем шагами игры. Движение мыши не ускоряет посев.
use super::*;
use mur_glitch_core::{
    catalog::Item,
    editor::palette::{Brush, Tool},
    worldgen::Cell,
};

const A: i32 = 260;
const B: i32 = 380;
const Y: i32 = 125;

fn key(app: &mut App, vk: u8) {
    assert!(app.editor_key(vk, true));
    app.editor_key(vk, false);
}

fn editor(app: &App) -> &Editor {
    app.scene.as_ref().unwrap().editor.as_ref().unwrap()
}

fn state(app: &App) -> (i64, u64) {
    let h = &editor(app).history;
    (h.sow_state(), h.seeded)
}

fn tiles(app: &App) -> &[u8] {
    app.scene.as_ref().unwrap().world.cells.tiles()
}

fn ore(name: &str, device: Device) -> (App, PathBuf) {
    let (mut app, dir) = workshop(name, device);
    let (left, row) = camera(&app).cell_at(screen((A, Y)));
    let (right, _) = camera(&app).cell_at(screen((B, Y)));
    let s = app.scene.as_mut().unwrap();
    for y in row - 3..=row + 3 {
        for x in left - 3..=right + 3 {
            s.world.set_tile(x, y, Tile::STONE.0);
        }
    }
    s.editor
        .as_mut()
        .unwrap()
        .panel
        .pick(Brush::Tile(Tile::COAL_ORE));
    for density in [1, 2] {
        if device == Device::Touch {
            tap(&mut app, "seed");
        } else {
            key(&mut app, b'V');
        }
        let tools = &editor(&app).panel.tools;
        assert_eq!(tools.tool(), Tool::Seed);
        assert_eq!(tools.density(), density);
    }
    (app, dir)
}

#[test]
fn v_sows_immediately_and_every_eight_ticks_in_one_undo_step() {
    let (mut app, dir) = ore("seed-hold", Device::Keys);
    let before = tiles(&app).to_vec();
    // Контрольные проходы без событий окна, по одному на каждую нужную точку.
    let s = app.scene.as_mut().unwrap();
    let e = s.editor.as_ref().unwrap();
    let mut h = History::default();
    let expected = [A, B, B].map(|px| {
        let (x, y) = e.camera.cell_at(screen((px, Y)));
        assert_eq!(
            h.sow(&mut s.world, &e.panel.tools, Cell { x, y }, false).1,
            None
        );
        (h.sow_state(), h.seeded)
    });
    let after = s.world.cells.tiles().to_vec();
    h.cancel(&mut s.world);
    assert!(tiles(&app) == before);

    app.pointer(0, A, Y, true);
    assert!(state(&app).1 > 0);
    for &prior in &expected[..2] {
        assert_eq!(state(&app), prior);
        for x in [A + 30, B, B] {
            app.pointer(0, x, Y, true);
        }
        for _ in 0..7 {
            app.advance(17);
        }
        assert_eq!(state(&app), prior);
        app.advance(17);
    }
    assert_eq!(state(&app), expected[2]);
    app.pointer(0, A, Y, false);
    app.advance(150);
    assert_eq!(state(&app), expected[2]);
    assert!(tiles(&app) == after);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert!(tiles(&app) == before);
    tap(&mut app, "redo");
    assert!(tiles(&app) == after);
    assert_eq!(state(&app), expected[2]);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn right_button_returns_ore_to_stone_without_rerolling_or_digging() {
    let (mut app, dir) = ore("seed-stone", Device::Keys);
    let rock = tiles(&app).to_vec();
    for down in [true, false] {
        app.pointer(0, A, Y, down);
    }
    let coal = tiles(&app).to_vec();
    let (rng, n) = state(&app);
    assert!(n > 0 && coal != rock);
    for down in [true, false] {
        app.pointer(SECOND, A, Y, down);
    }
    assert_eq!(state(&app), (rng, 2 * n));
    assert!(tiles(&app) == rock);
    tap(&mut app, "undo");
    assert!(tiles(&app) == coal);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn right_button_with_apple_seeds_erases_both_trees_and_soil() {
    let (mut app, dir) = workshop("seed-apple", Device::Keys);
    let (x, y) = camera(&app).cell_at(screen((A, Y)));
    let s = app.scene.as_mut().unwrap();
    for col in x - 3..=x + 3 {
        s.world.set_tile(col, y + 1, Tile::GRASS.0);
    }
    let first = s.world.plants.len();
    s.editor
        .as_mut()
        .unwrap()
        .panel
        .pick(Brush::Item(Item::SEED_APPLE));
    key(&mut app, b'V');
    key(&mut app, b'V');
    let alive = |a: &App| {
        a.scene.as_ref().unwrap().world.plants[first..]
            .iter()
            .filter(|p| p.alive)
            .count()
    };
    for down in [true, false] {
        app.pointer(0, A, Y, down);
    }
    let count = alive(&app);
    assert!(count > 0);
    assert_eq!(state(&app).1, count as u64);
    let soil = tiles(&app).to_vec();
    for down in [true, false] {
        app.pointer(SECOND, A, Y, down);
    }
    assert_eq!(alive(&app), 0);
    assert_eq!(
        app.scene.as_ref().unwrap().world.cells.tile(x, y + 1),
        Tile::AIR.0
    );
    tap(&mut app, "undo");
    assert_eq!(alive(&app), count);
    assert!(tiles(&app) == soil);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn touch_waits_three_ticks_and_a_pinch_cancels_the_fresh_pass() {
    let (mut app, dir) = ore("seed-touch", Device::Touch);
    let before = tiles(&app).to_vec();
    let initial = state(&app);
    app.pointer(1, A, Y, true);
    app.advance(34);
    assert_eq!(state(&app), initial);
    app.pointer(2, B, Y, true);
    app.pointer(2, B, Y, false);
    app.pointer(1, A, Y, false);
    assert_eq!(state(&app), initial);
    app.pointer(1, A, Y, true);
    app.advance(51);
    let first = state(&app);
    assert!(first.1 > 0 && tiles(&app) != before);
    app.pointer(2, B, Y, true);
    app.pointer(2, B, Y, false);
    app.pointer(1, A, Y, false);
    assert!(tiles(&app) == before);
    assert_eq!(panel_value(&app, "undo"), 0);
    assert_eq!(state(&app), first);

    // Короткое касание сеет в точке отрыва, без следа от первой точки.
    app.pointer(1, A, Y, true);
    app.advance(34);
    assert_eq!(state(&app), first);
    app.pointer(1, B, Y, false);
    assert!(state(&app).1 > first.1);
    assert_eq!(panel_value(&app, "undo"), 1);
    let cells = &app.scene.as_ref().unwrap().world.cells;
    let coal = |px| {
        let (x, y) = camera(&app).cell_at(screen((px, Y)));
        (y - 3..=y + 3).any(|j| (x - 3..=x + 3).any(|i| cells.tile(i, j) == Tile::COAL_ORE.0))
    };
    assert!(!coal(A) && coal(B));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn pad_sows_and_returns_ore_to_stone_before_switching_back_to_a_brush() {
    use crate::{Button, Gamepad};
    let (mut app, dir) = workshop("seed-pad", Device::Gamepad);
    let (x, y) = camera(&app).cell_at(camera(&app).size() * 0.5);
    let s = app.scene.as_mut().unwrap();
    for row in y - 3..=y + 3 {
        for col in x - 3..=x + 3 {
            s.world.set_tile(col, row, Tile::STONE.0);
        }
    }
    s.editor
        .as_mut()
        .unwrap()
        .panel
        .pick(Brush::Tile(Tile::COAL_ORE));
    let before = tiles(&app).to_vec();
    let mut press = |button: Button| {
        app.gamepad(Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        });
        app.gamepad(Gamepad::default());
    };
    press(Button::B);
    press(Button::B);
    assert_eq!(editor(&app).panel.tools.density(), 2);
    app.gamepad(Gamepad {
        triggers: [0., 1.],
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    let (rng, n) = state(&app);
    assert!(n > 0 && tiles(&app) != before);
    app.gamepad(Gamepad {
        triggers: [1., 0.],
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    assert_eq!(state(&app), (rng, 2 * n));
    assert!(tiles(&app) == before);
    assert_eq!(editor(&app).panel.tools.tool(), Tool::Seed);
    app.gamepad(Gamepad {
        buttons: Button::RightStick.bit(),
        ..Gamepad::default()
    });
    assert_eq!(editor(&app).panel.tools.tool(), Tool::Brush);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn changing_density_mid_stroke_keeps_the_interval_and_one_undo() {
    let (mut app, dir) = ore("seed-change", Device::Keys);
    let before = tiles(&app).to_vec();
    app.pointer(0, A, Y, true);
    let first = state(&app);
    app.advance(67);
    key(&mut app, b'V');
    assert_eq!(editor(&app).panel.tools.density(), 0);
    app.pointer(0, B, Y, true);
    app.advance(50);
    assert_eq!(state(&app), first);
    assert_eq!(panel_value(&app, "undo"), 0);
    app.advance(17);
    assert_ne!(state(&app).0, first.0);
    app.pointer(0, B, Y, false);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    assert!(tiles(&app) == before);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn erasing_the_start_with_a_seed_announces_the_camp_and_undo_restores_the_flag() {
    let (mut app, dir) = workshop("seed-flag", Device::Keys);
    let (x, y) = camera(&app).cell_at(screen((A, Y)));
    let s = app.scene.as_mut().unwrap();
    s.world.set_tile(x, y + 1, Tile::STONE.0);
    s.editor.as_mut().unwrap().panel.pick(Brush::Start);
    for down in [true, false] {
        app.pointer(0, A, Y, down);
    }
    let s = app.scene.as_mut().unwrap();
    assert_eq!(s.world.start_cell(), Some(Cell { x, y }));
    s.editor
        .as_mut()
        .unwrap()
        .panel
        .pick(Brush::Item(Item::SEED_APPLE));
    key(&mut app, b'V');
    for down in [true, false] {
        app.pointer(SECOND, A, Y, down);
    }
    let s = app.scene.as_ref().unwrap();
    assert!(s.world.start_cell().is_none());
    assert!(s
        .notes
        .notes()
        .iter()
        .any(|n| n.original() == "Старт убран: котик начнёт игру у лагеря."));
    tap(&mut app, "undo");
    assert_eq!(
        app.scene.as_ref().unwrap().world.start_cell(),
        Some(Cell { x, y })
    );
    std::fs::remove_dir_all(dir).unwrap();
}
