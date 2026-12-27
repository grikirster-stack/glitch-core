//! Канатка мастерской: у одной опоры кисть вешает, а рука зовёт.
use super::*;
use crate::{Button, Gamepad};
use mur_glitch_core::{
    catalog::Item, editor::palette::Brush, inventory::Stack, world::Lift, worldgen::Cell,
};

fn scene(app: &App) -> &Scene {
    app.scene.as_ref().unwrap()
}

fn pick(app: &mut App, item: Item) {
    let e = app.scene.as_mut().unwrap().editor.as_mut().unwrap();
    e.panel.pick(Brush::Item(item));
    assert_eq!(e.panel.tools.brush(), Some(Brush::Item(item)));
    e.dirty = false;
}

fn cell(app: &App, x: i32, y: i32) -> Cell {
    let (x, y) = camera(app).cell_at(screen((x, y)));
    Cell { x, y }
}

fn said(app: &App, lift: Lift) {
    let expected = words::cable::lift(lift, false);
    assert!(
        scene(app)
            .notes
            .notes()
            .iter()
            .any(|n| n.original() == expected),
        "{expected}"
    );
}

#[test]
fn a_gondola_brush_hangs_the_cabin_while_the_hand_or_e_calls_it() {
    for (device, name) in [(Device::Keys, "cable-pc"), (Device::Touch, "cable-touch")] {
        let (mut app, dir) = workshop(name, device);
        let (a, b) = (cell(&app, 320, 150), cell(&app, 400, 150));
        let w = &mut app.scene.as_mut().unwrap().world;
        w.bag.slots.fill(Stack::EMPTY);
        for x in a.x..=b.x {
            w.set_tile(x, a.y + 1, Tile::STONE.0);
        }
        pick(&mut app, Item::PYLON);
        for x in [320, 400] {
            app.pointer(0, x, 150, true);
            app.pointer(0, x, 150, false);
        }
        assert_eq!(scene(&app).world.cable.tied(a), &[b]);
        said(&app, Lift::Roped(b.x - a.x, false));
        assert_eq!(panel_value(&app, "undo"), 2);

        pick(&mut app, Item::GONDOLA);
        app.scene.as_mut().unwrap().cues.clear();
        app.pointer(0, 320, 150, true);
        assert_eq!(
            scene(&app).world.cable.cabins.is_empty(),
            device == Device::Touch
        );
        app.pointer(0, 320, 150, false);
        said(&app, Lift::Hung(false));
        assert!(scene(&app)
            .cues
            .iter()
            .any(|cue| cue.sound == mur_glitch_core::sound::Sound::PlaceMachine));
        assert!(scene(&app).world.cable.cabins[0].stands_at(a));
        assert!(scene(&app).editor.as_ref().unwrap().dirty);
        assert_eq!(panel_value(&app, "undo"), 3);
        tap(&mut app, "undo");
        assert!(scene(&app).world.cable.cabins.is_empty());
        assert_eq!(scene(&app).world.cable.tied(a), &[b]);
        tap(&mut app, "redo");

        // Занятая линия: вторая попытка кистью не вызывает первую гондолу.
        app.pointer(0, 400, 150, true);
        app.pointer(0, 400, 150, false);
        said(&app, Lift::Taken);
        let w = &scene(&app).world;
        assert_eq!(w.cable.cabins.len(), 1);
        assert!(w.cable.cabins[0].stands_at(a));
        assert!(w.bag.slots.iter().all(|slot| slot.is_empty()));
        assert_eq!(panel_value(&app, "undo"), 3);

        if device == Device::Keys {
            app.hover(400, 150);
            assert!(app.editor_key(b'E', true));
            app.editor_key(b'E', false);
        } else {
            tap(&mut app, "hand");
            app.pointer(0, 400, 150, true);
            assert!(!scene(&app).world.cable.cabins[0].is_moving);
            app.pointer(0, 400, 150, false);
        }
        said(&app, Lift::Called);
        assert!(scene(&app).world.cable.cabins[0].is_moving);
        assert_eq!(panel_value(&app, "undo"), 3);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

fn press(app: &mut App, triggers: [f32; 2], buttons: u16) {
    app.gamepad(Gamepad {
        triggers,
        buttons,
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
}

#[test]
fn moving_the_stick_with_rt_held_places_one_pylon_and_dpad_restores_the_line() {
    let (mut app, dir) = workshop("cable-pad", Device::Gamepad);
    let w = &mut app.scene.as_mut().unwrap().world;
    w.bag.slots[0] = Stack::new(Item::CABLE, 3);
    let bag = w.bag.slots;
    pick(&mut app, Item::PYLON);
    let a = cell(&app, 320, 180);
    app.gamepad(Gamepad {
        left: [1., 0.],
        triggers: [0., 1.],
        ..Gamepad::default()
    });
    app.advance(200);
    app.gamepad(Gamepad::default());
    let b = cell(&app, 320, 180);
    assert!(b.x > a.x + 1);
    let w = &scene(&app).world;
    assert!(w.building_at(a).is_some());
    assert!((a.x + 1..=b.x).all(|x| w.building_at(Cell { x, ..a }).is_none()));
    press(&mut app, [0., 1.], 0);
    assert_eq!(scene(&app).world.cable.tied(a), &[b]);
    pick(&mut app, Item::GONDOLA);
    press(&mut app, [0., 1.], 0);
    assert!(scene(&app).world.cable.cabins[0].stands_at(b));
    press(&mut app, [1., 0.], 0);
    assert!(scene(&app).world.building_at(b).is_none());
    assert!(scene(&app).world.cable.cabins.is_empty());
    press(&mut app, [0., 0.], Button::Up.bit());
    assert_eq!(scene(&app).world.cable.tied(a), &[b]);
    assert!(scene(&app).world.cable.cabins[0].stands_at(b));
    press(&mut app, [0., 0.], Button::Down.bit());
    let w = &scene(&app).world;
    assert!(w.cable.tied(a).is_empty() && w.cable.cabins.is_empty());
    assert_eq!(w.bag.slots, bag);
    assert!(w.drops.list.is_empty());
    std::fs::remove_dir_all(dir).unwrap();
}
