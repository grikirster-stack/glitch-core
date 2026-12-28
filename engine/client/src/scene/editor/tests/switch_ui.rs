//! В обзоре E и «Рука» настраивают постройку пустой лапой (Player.edit_use).
use super::*;
use mur_glitch_core::{
    beams::{Device as Beam, Placed, BLUE, GREEN},
    body::center,
    catalog::{Item, Machine},
    inventory::Stack,
    worldgen::Cell,
};

fn scene(app: &App) -> &Scene {
    app.scene.as_ref().unwrap()
}

fn place(app: &mut App, kind: Machine, x: i32) -> usize {
    let s = app.scene.as_mut().unwrap();
    let at = Cell { x, y: 10 };
    if kind == Machine::LightBud {
        s.world
            .set_tile(x, at.y + 1, mur_glitch_core::catalog::Tile::DIRT.0);
    }
    s.world.build(kind, at).unwrap();
    let aim = center((x, at.y));
    assert!(aim.distance_to(s.world.hero.position) > 90.);
    let e = s.editor.as_mut().unwrap();
    e.camera.jump_to(aim);
    e.dirty = false;
    s.world.building_at(at).unwrap()
}

fn placed(app: &App, i: usize) -> Placed {
    scene(app).world.beams.placed()[i]
}

fn press_e(app: &mut App) {
    app.hover(320, 180);
    assert!(app.editor_key(b'E', true));
    app.editor_key(b'E', false);
}

fn click(app: &mut App) {
    app.pointer(0, 320, 180, true);
    app.pointer(0, 320, 180, false);
}

#[test]
fn distant_switches_ignore_the_selected_stack_and_do_not_turn_or_add_undo_steps() {
    for (device, name) in [(Device::Keys, "switch-e"), (Device::Touch, "switch-hand")] {
        let (mut app, dir) = workshop(name, device);
        if device == Device::Touch {
            tap(&mut app, "hand");
        }
        // На прогулке E с углём топит огонёк. В обзоре оно меняет цвет.
        let bag = &mut app.scene.as_mut().unwrap().world.bag;
        bag.slots[bag.selected] = Stack::new(Item::COAL, 17);
        let slots = bag.slots;
        for (x, kind) in (116..).zip([
            Machine::Mirror,
            Machine::Shutter,
            Machine::Accumulator,
            Machine::Ember,
            Machine::ColorGlass,
            Machine::Latch,
            Machine::Counter,
        ]) {
            let i = place(&mut app, kind, x);
            if kind == Machine::Counter {
                let cell = placed(&app, i).cell;
                let beams = &mut app.scene.as_mut().unwrap().world.beams;
                let Beam::Counter { value, carry, .. } = &mut beams.at_mut(cell).unwrap().device
                else {
                    unreachable!()
                };
                *value = 1;
                *carry = Some(8);
            }
            let before = placed(&app, i);
            if device == Device::Touch {
                click(&mut app);
            } else {
                press_e(&mut app);
            }
            let after = placed(&app, i);
            assert_ne!(after.device, before.device, "{name} {kind:?}");
            assert_eq!(after.dir, before.dir);
            match after.device {
                Beam::Mirror { split: true }
                | Beam::Shutter { yes: true, .. }
                | Beam::Ember { color: GREEN, .. }
                | Beam::Glass { filter: GREEN, .. }
                | Beam::Latch { on: true, .. }
                | Beam::Counter {
                    value: 0,
                    carry: None,
                    ..
                } => (),
                Beam::Accumulator(store) if store.giving => (),
                other => panic!("{name} {kind:?}: {other:?}"),
            }
            let s = scene(&app);
            assert!(!s.has_window());
            assert_eq!(s.world.bag.slots, slots);
            let e = s.editor.as_ref().unwrap();
            assert!(e.dirty);
            assert_eq!((e.history.undo_len(), e.history.redo_len()), (0, 0));
        }
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn brush_turns_a_mirror_but_switches_glass_and_latch_like_e() {
    let (mut app, dir) = workshop("switch-brush", Device::Keys);
    let mirror = place(&mut app, Machine::Mirror, 120);
    let before = placed(&app, mirror);
    click(&mut app);
    let turned = placed(&app, mirror);
    assert_eq!(turned.dir, (before.dir + 1) % 8);
    assert_eq!(turned.device, before.device);
    press_e(&mut app);
    assert_eq!(panel_value(&app, "undo"), 1);
    tap(&mut app, "undo");
    // Возвращаем наклон, выбранный после него режим раздвоителя остаётся.
    assert_eq!(placed(&app, mirror).dir, before.dir);
    assert_eq!(placed(&app, mirror).device, Beam::Mirror { split: true });

    let glass = place(&mut app, Machine::ColorGlass, 123);
    click(&mut app);
    assert!(matches!(
        placed(&app, glass).device,
        Beam::Glass { filter: GREEN, .. }
    ));
    press_e(&mut app);
    assert!(matches!(
        placed(&app, glass).device,
        Beam::Glass { filter: BLUE, .. }
    ));
    let latch = place(&mut app, Machine::Latch, 126);
    click(&mut app);
    assert!(matches!(
        placed(&app, latch).device,
        Beam::Latch { on: true, .. }
    ));
    press_e(&mut app);
    assert!(matches!(
        placed(&app, latch).device,
        Beam::Latch { on: false, .. }
    ));
    let history = &scene(&app).editor.as_ref().unwrap().history;
    assert_eq!((history.undo_len(), history.redo_len()), (0, 1));
    tap(&mut app, "redo");
    assert_eq!(placed(&app, mirror).dir, turned.dir);
    assert_eq!(placed(&app, mirror).device, Beam::Mirror { split: true });
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_flower_in_the_selected_slot_does_not_turn_the_dispenser_into_a_gift() {
    let (mut app, dir) = workshop("dispenser-hand", Device::Touch);
    tap(&mut app, "hand");
    let i = place(&mut app, Machine::Dispenser, 121);
    let s = app.scene.as_mut().unwrap();
    s.world.bag.slots[0] = Stack::new(Item::FLOWER, 3);
    s.world.bag.selected = 0;
    let before = placed(&app, i);
    click(&mut app);
    assert_eq!(placed(&app, i).dir, (before.dir + 1) % 4);
    let s = scene(&app);
    assert_eq!(s.world.bag.slots[0], Stack::new(Item::FLOWER, 3));
    assert_eq!(s.editor.as_ref().unwrap().history.undo_len(), 0);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_workshop_sensor_can_turn_to_race_with_both_tools() {
    let (mut app, dir) = workshop("sensor-race", Device::Keys);
    let i = place(&mut app, Machine::Sensor, 120);
    for mode in [1, 2, 3, 4, 5, 6, 0] {
        press_e(&mut app);
        assert_eq!(placed(&app, i).dir, mode);
    }
    assert_eq!(panel_value(&app, "undo"), 0);
    for mode in 1..=6 {
        click(&mut app);
        assert_eq!(placed(&app, i).dir, mode);
    }
    tap(&mut app, "undo");
    assert_eq!(placed(&app, i).dir, 5);
    tap(&mut app, "redo");
    assert_eq!(placed(&app, i).dir, 6);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_hand_takes_finished_panels_but_does_not_feed_the_press() {
    use mur_glitch_core::world::Work;
    for (device, name) in [(Device::Keys, "take-panels"), (Device::Touch, "take-touch")] {
        let (mut app, dir) = workshop(name, device);
        if device == Device::Touch {
            tap(&mut app, "hand");
        }
        let i = place(&mut app, Machine::Press, 121);
        let s = app.scene.as_mut().unwrap();
        let w = &mut s.world;
        let home = w.hero.position;
        let Work::Press(press) = &mut w.buildings[i].work else {
            panic!()
        };
        press.batch = 2;
        press.queued = 1;
        press.job = 0.75;
        press.panels = 4;
        w.bag.slots.fill(Stack::new(Item::STONE, 1));
        w.bag.selected = 0;
        w.bag.slots[0] = Stack::new(Item::SPORE_FIBER, 8);
        let before = w.bag.slots.clone();
        let drops = w.drops.list.len();
        let take = |app: &mut App| {
            if device == Device::Keys {
                press_e(app)
            } else {
                click(app)
            }
        };
        take(&mut app);
        take(&mut app);
        let s = scene(&app);
        let w = &s.world;
        assert_eq!(w.bag.slots, before);
        assert_eq!(w.hero.position, home);
        let Work::Press(press) = &w.buildings[i].work else {
            panic!()
        };
        assert_eq!(
            (press.batch, press.queued, press.job, press.panels),
            (2, 1, 0.75, 0)
        );
        assert_eq!(w.drops.list.len(), drops + 1);
        let drop = &w.drops.list[drops];
        assert_eq!(drop.stack, Stack::new(Item::PANEL, 4));
        assert_eq!(drop.position, center((121, 10)));
        assert_eq!(s.editor.as_ref().unwrap().history.undo_len(), 0);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn a_brush_turns_the_bed_and_undo_does_not_restock_collected_fiber() {
    use mur_glitch_core::world::Work;
    let (mut app, dir) = workshop("take-fiber", Device::Keys);
    let i = place(&mut app, Machine::SporeBed, 121);
    let w = &mut app.scene.as_mut().unwrap().world;
    let Work::SporeBed(bed) = &mut w.buildings[i].work else {
        panic!()
    };
    bed.tray = 3;
    w.bag.slots.fill(Stack::EMPTY);
    let before = placed(&app, i).dir;
    click(&mut app);
    assert_ne!(placed(&app, i).dir, before);
    assert_eq!(scene(&app).world.bag.count_of(Item::SPORE_FIBER), 0);
    press_e(&mut app);
    assert_eq!(scene(&app).world.bag.count_of(Item::SPORE_FIBER), 3);
    tap(&mut app, "undo");
    assert_eq!(placed(&app, i).dir, before);
    press_e(&mut app);
    assert_eq!(scene(&app).world.bag.count_of(Item::SPORE_FIBER), 3);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_brush_turns_a_goal_and_the_hand_clears_its_score_without_turning_it() {
    use mur_glitch_core::world::Work;
    for (device, name, kind) in [
        (Device::Keys, "goal-score", Machine::Goal),
        (Device::Touch, "hoop-score", Machine::Hoop),
    ] {
        let (mut app, dir) = workshop(name, device);
        let i = place(&mut app, kind, 121);
        let w = &mut app.scene.as_mut().unwrap().world;
        let (Work::Goal(score) | Work::Hoop(score)) = &mut w.buildings[i].work else {
            panic!()
        };
        score.count = 17;
        let count = |app: &App| scene(app).world.buildings[i].work.score().unwrap().count;
        let before = placed(&app, i).dir;
        click(&mut app);
        let turned = placed(&app, i).dir;
        assert_ne!(before, turned);
        assert_eq!(count(&app), 17);
        if device == Device::Touch {
            tap(&mut app, "hand");
            click(&mut app);
        } else {
            press_e(&mut app);
        }
        assert_eq!(count(&app), 0);
        assert_eq!(placed(&app, i).dir, turned);
        let s = scene(&app);
        assert!(s
            .notes
            .notes()
            .iter()
            .any(|n| n.original().contains("обнулён")));
        assert!(s.world.said.is_empty());
        assert_eq!(s.editor.as_ref().unwrap().history.undo_len(), 1);
        tap(&mut app, "undo");
        assert_eq!(placed(&app, i).dir, before);
        assert_eq!(count(&app), 0);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn a_full_herbarium_pays_once_and_the_fireworks_fall_beside_the_bud() {
    use mur_glitch_core::world::{petal, Work, RAINBOW};
    let (mut app, dir) = workshop("garden-gift", Device::Keys);
    let i = place(&mut app, Machine::LightBud, 121);
    let w = &mut app.scene.as_mut().unwrap().world;
    let home = w.hero.position;
    let Work::Bud(bud) = &mut w.buildings[i].work else {
        panic!()
    };
    bud.bloom = RAINBOW;
    bud.grow = 1.;
    for color in 1..RAINBOW {
        w.bag.seen.insert(petal(color));
    }
    w.bag.slots.fill(Stack::new(Item::STONE, 1));
    w.bag.slots[0] = Stack::EMPTY;
    let drops = w.drops.list.len();
    press_e(&mut app);
    press_e(&mut app);
    let w = &scene(&app).world;
    assert_eq!(w.bag.count_of(Item::PETAL_RAINBOW), 3);
    assert_eq!(w.drops.list.len(), drops + 1);
    let gift = &w.drops.list[drops];
    assert_eq!(gift.stack, Stack::new(Item::FIREWORK, 7));
    assert_eq!(gift.position, center((121, 10)));
    assert_eq!(w.hero.position, home);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_eighth_flower_introduces_the_first_rocket_before_the_gift() {
    use mur_glitch_core::world::{petal, Work, RAINBOW};
    let (mut app, dir) = workshop("garden-rocket", Device::Touch);
    let i = place(&mut app, Machine::LightBud, 121);
    let w = &mut app.scene.as_mut().unwrap().world;
    let Work::Bud(bud) = &mut w.buildings[i].work else {
        panic!()
    };
    bud.bloom = RAINBOW;
    bud.grow = 1.;
    for color in 1..RAINBOW {
        w.bag.seen.insert(petal(color));
    }
    w.bag.slots.fill(Stack::EMPTY);
    tap(&mut app, "hand");
    click(&mut app);
    let s = scene(&app);
    let mut lines = s.notes.notes().iter().map(|n| n.original());
    assert!(lines.any(|l| l.starts_with("Радужный лепесток")));
    assert!(lines.any(|l| l.starts_with("Сорвано:")));
    assert!(lines.any(|l| l.starts_with("Фейерверк!") && l.contains("Кнопка")));
    assert!(lines.any(|l| l.starts_with("Гербарий света собран")));
    assert_eq!(s.world.bag.count_of(Item::FIREWORK), 7);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn touching_a_flower_lamp_in_the_workshop_never_spends_the_selected_petal() {
    use mur_glitch_core::world::Work;
    let (mut app, dir) = workshop("lamp-hand", Device::Touch);
    let i = place(&mut app, Machine::FlowerLamp, 121);
    let w = &mut app.scene.as_mut().unwrap().world;
    w.bag.slots[w.bag.selected] = Stack::new(Item::PETAL_R, 4);
    let before = w.bag.slots;
    tap(&mut app, "hand");
    click(&mut app);
    let w = &scene(&app).world;
    let Work::FlowerLamp(lamp) = &w.buildings[i].work else {
        panic!()
    };
    assert_eq!(lamp.petal, 0);
    assert_eq!(w.bag.slots, before);
    std::fs::remove_dir_all(dir).unwrap();
}
