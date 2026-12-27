//! Кисть «Котик-работник» из tools/scenarios/editor_tryout.gd.
use super::*;
use mur_glitch_core::{
    catalog::Machine,
    editor::palette::{Brush, Palette, Tool},
    world::{work::Duty, GameWorld},
    worldgen::Cell,
};

fn world(app: &App) -> &GameWorld {
    &app.scene.as_ref().unwrap().world
}

fn editor(app: &App) -> &Editor {
    app.scene.as_ref().unwrap().editor.as_ref().unwrap()
}

fn cell(app: &App, x: i32) -> Cell {
    let (x, y) = camera(app).cell_at(screen((x, 150)));
    Cell { x, y }
}

fn click(app: &mut App, x: i32, y: i32) {
    for down in [true, false] {
        app.pointer(0, x, y, down);
    }
}

fn key(app: &mut App, vk: u8) {
    assert!(app.editor_key(vk, true));
    app.editor_key(vk, false);
}

#[test]
fn one_press_hires_only_at_the_first_basket_and_another_releases_the_worker() {
    let (mut app, dir) = workshop("worker-brush", Device::Keys);
    let first = cell(&app, 320);
    let last = cell(&app, 380);
    for c in [first, last] {
        app.scene
            .as_mut()
            .unwrap()
            .world
            .build(Machine::Basket, c)
            .unwrap();
    }
    let i = world(&app).building_at(first).unwrap();
    let dir_before = world(&app).beams.placed()[i].dir;
    // Отменённый мазок можно повторить после найма и увольнения.
    click(&mut app, 250, 150);
    tap(&mut app, "undo");
    assert_eq!(tile_under(&app, 250, 150), Tile::AIR);
    assert_eq!(editor(&app).history.redo_len(), 1);
    let painted = editor(&app).history.painted;

    // На ПК вкладки идут по шесть в ряд с шагом 22, кисти — по четыре с шагом 34.
    key(&mut app, b'X');
    assert_eq!(editor(&app).panel.tools.tool(), Tool::Eraser);
    let palette = Palette::new(&world(&app).catalog, vec![]);
    let (tab, farm) = palette
        .tabs()
        .iter()
        .enumerate()
        .find(|(_, t)| t.name == "Хозяйство")
        .unwrap();
    assert_eq!(farm.brushes.last(), Some(&Brush::Worker));
    let (x, y) = point(&app, "ore");
    let tab = tab as i32;
    click(&mut app, x + (tab % 6 - 1) * 22, y + tab / 6 * 22);
    assert_eq!(panel_value(&app, "tab"), tab);
    let k = farm.brushes.len() as i32 - 1;
    let (x, y) = point(&app, "brush");
    click(&mut app, x + k % 4 * 34, y + k / 4 * 34);
    assert_eq!(editor(&app).panel.tools.brush(), Some(Brush::Worker));
    assert_eq!(editor(&app).panel.tools.tool(), Tool::Brush);
    key(&mut app, 0xdd); // ] — широкая кисть тоже сажает одного.
    assert_eq!(world(&app).worker_click_word(first), "посадить работника");

    app.scene.as_mut().unwrap().editor.as_mut().unwrap().dirty = false;
    let meows = |app: &App| {
        app.scene
            .as_ref()
            .unwrap()
            .cues
            .iter()
            .filter(|cue| cue.sound == mur_glitch_core::sound::Sound::CatMeow)
            .count()
    };
    let before = meows(&app);
    app.pointer(0, 320, 150, true);
    app.pointer(0, 380, 150, true);
    assert_eq!(meows(&app), before + 1);
    app.advance(70);
    app.pointer(0, 380, 150, false);
    let place = world(&app).workplace(i).unwrap();
    assert!(place.worker.is_some());
    assert_eq!(place.owner, Some(world(&app).uid));
    assert_ne!(place.duty, Duty::Vacant);
    assert_eq!(world(&app).worker_click_word(first), "отпустить работника");
    assert_eq!(world(&app).worker_click_word(last), "посадить работника");
    assert_eq!(world(&app).beams.placed()[i].dir, dir_before);
    assert!(editor(&app).dirty);
    assert_eq!(editor(&app).history.painted, painted + 1);

    key(&mut app, b'H');
    click(&mut app, 320, 150);
    assert!(world(&app).workplace(i).unwrap().worker.is_some());
    key(&mut app, b'1');
    assert_eq!(editor(&app).panel.tools.tool(), Tool::Brush);
    app.scene.as_mut().unwrap().editor.as_mut().unwrap().dirty = false;
    click(&mut app, 320, 150);
    assert_eq!(world(&app).building_at(first), Some(i));
    assert_eq!(world(&app).beams.placed()[i].dir, dir_before);
    let place = world(&app).workplace(i).unwrap();
    assert!(place.worker.is_none());
    assert_eq!(place.duty, Duty::Vacant);
    assert!(editor(&app).dirty);
    let history = &editor(&app).history;
    assert_eq!(history.painted, painted + 2);
    assert_eq!((history.undo_len(), history.redo_len()), (0, 1));
    tap(&mut app, "redo");
    assert_eq!(tile_under(&app, 250, 150), Tile::STONE);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_tap_hires_on_release_but_a_pinch_or_a_refusal_leaves_the_map_clean() {
    let (mut app, dir) = workshop("worker-touch", Device::Touch);
    let basket = cell(&app, 320);
    let chest = cell(&app, 380);
    let orders = cell(&app, 290);
    let scene = app.scene.as_mut().unwrap();
    scene.world.build(Machine::Basket, basket).unwrap();
    scene.world.build(Machine::Chest, chest).unwrap();
    scene.world.build(Machine::OrderBox, orders).unwrap();
    let palette = Palette::new(&scene.world.catalog, vec![]);
    let e = scene.editor.as_mut().unwrap();
    e.panel.tools.pick(&palette, Brush::Worker);
    e.dirty = false;

    for (x, why) in [
        (250, "Котика-работника сажают на рабочее место"),
        (380, "Котика-работника сажают на рабочее место"),
        (290, "Котика-работника сажают на рабочее место"),
    ] {
        assert!(!app.scene.as_ref().unwrap().covered((x, 150)));
        app.scene.as_mut().unwrap().notes.clear();
        click(&mut app, x, 150);
        let scene = app.scene.as_ref().unwrap();
        assert!(!scene.has_window(), "кисть не открывает сундук");
        assert!(
            scene
                .notes
                .notes()
                .iter()
                .any(|n| n.original().starts_with(why)),
            "{x}"
        );
        assert!(!editor(&app).dirty);
    }
    assert_eq!(tile_under(&app, 250, 150), Tile::AIR);
    assert_eq!(world(&app).worker_click_word(chest), "");
    app.pointer(1, 320, 150, true);
    app.pointer(2, 420, 150, true);
    app.pointer(2, 420, 150, false);
    app.pointer(1, 320, 150, false);
    assert!(!editor(&app).dirty);
    assert_eq!(editor(&app).history.painted, 0);
    app.pointer(1, 320, 150, true);
    assert_eq!(world(&app).worker_click_word(basket), "посадить работника");
    app.pointer(1, 320, 150, false);
    assert_eq!(world(&app).worker_click_word(basket), "отпустить работника");
    assert!(editor(&app).dirty);
    assert_eq!(editor(&app).history.undo_len(), 0);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn holding_the_right_trigger_does_not_send_the_worker_away_again() {
    use crate::Gamepad;

    let (mut app, dir) = workshop("worker-pad", Device::Gamepad);
    let (x, y) = camera(&app).cell_at(screen((320, 180)));
    let c = Cell { x, y };
    let scene = app.scene.as_mut().unwrap();
    scene.world.build(Machine::Basket, c).unwrap();
    let palette = Palette::new(&scene.world.catalog, vec![]);
    let e = scene.editor.as_mut().unwrap();
    e.panel.tools.pick(&palette, Brush::Worker);
    e.dirty = false;
    for hired in [true, false] {
        for _ in 0..10 {
            app.gamepad(Gamepad {
                triggers: [0., 1.],
                ..Gamepad::default()
            });
            app.advance(17);
        }
        app.gamepad(Gamepad::default());
        let w = world(&app);
        let i = w.building_at(c).unwrap();
        assert_eq!(w.workplace(i).unwrap().worker.is_some(), hired);
        assert!(editor(&app).dirty);
    }
    assert_eq!(editor(&app).history.painted, 2);
    std::fs::remove_dir_all(dir).unwrap();
}
