//! Канатка мастерской: у одной опоры кисть вешает, а рука зовёт.
use super::*;
use crate::{Button, Gamepad};
use mur_glitch_core::{
    catalog::{Item, Machine},
    editor::palette::Brush,
    inventory::Stack,
    world::Lift,
    worldgen::Cell,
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

#[test]
fn cancelling_a_gesture_after_loading_freight_keeps_the_stroke_for_autosave() {
    let (mut app, dir) = workshop("cable-cancel", Device::Touch);
    let (a, b) = (cell(&app, 320, 150), cell(&app, 400, 150));
    let world = &mut app.scene.as_mut().unwrap().world;
    let stock = Cell { x: a.x - 3, ..a };
    let order = Cell { x: b.x + 3, ..b };
    for x in stock.x..=order.x {
        world.set_tile(x, a.y + 1, Tile::STONE.0);
    }
    world.build(Machine::Chest, stock).unwrap();
    world.build(Machine::OrderBox, order).unwrap();
    let chest = world.building_at(stock).unwrap();
    world.buildings[chest].chest.as_mut().unwrap().slots[0] = Stack::new(Item::COAL, 40);
    world.choose_order(world.building_at(order).unwrap(), 0, Item::COAL);
    pick(&mut app, Item::PYLON);
    for x in [320, 400] {
        app.pointer(0, x, 150, true);
        app.pointer(0, x, 150, false);
    }
    pick(&mut app, Item::GONDOLA);
    assert_eq!(scene(&app).world.cable.tied(a), &[b]);
    // В первом жесте кабина пока пуста, её можно снять без следа.
    for loaded in [false, true] {
        app.pointer(1, 320, 150, true);
        app.advance(100);
        let world = &mut app.scene.as_mut().unwrap().world;
        assert_eq!(world.cable.cabins.len(), 1, "{a:?} {b:?} {loaded}");
        assert!(world.cable.cabins[0].stands_at(a));
        if loaded {
            assert_eq!(world.editor_call_pylon(b), Some(Lift::Called));
            assert_eq!(world.cable.cabins[0].load(), 10);
        }
        assert!(!scene(&app).editor.as_ref().unwrap().dirty);
        app.cancel_pointer(1);
        let e = scene(&app).editor.as_ref().unwrap();
        assert_eq!(e.dirty, loaded);
        assert_eq!(e.history.strokes, if loaded { 3 } else { 2 });
        assert_eq!(e.history.undo_len(), e.history.strokes as usize);
        assert_eq!(scene(&app).world.cable.cabins.len(), usize::from(loaded));
    }
    let world = &scene(&app).world;
    assert!(world.cable.cabins[0]
        .cargo()
        .eq([Stack::new(Item::COAL, 10)]));
    assert_eq!(
        world.buildings[chest].chest.as_ref().unwrap().slots[0],
        Stack::new(Item::COAL, 30)
    );
    std::fs::remove_dir_all(dir).unwrap();
}
