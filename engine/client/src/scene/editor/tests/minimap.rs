use super::*;

#[test]
fn the_map_keeps_the_pointer_outside_its_bounds_without_painting() {
    for (device, name) in [(Device::Keys, "map-mouse"), (Device::Touch, "map-drag")] {
        let (mut app, dir) = workshop(name, device);
        let s = app.scene.as_ref().unwrap();
        let [x, y, w, h] = s.map_area();
        let tiles = s.world.cells.tiles().to_vec();
        let home = s.world.hero.position;
        // Приближение ещё идёт, теперь якорем станет середина нового вида.
        app.scene.as_mut().unwrap().zoom_at(1., Some((360, 100)));
        app.advance(17);
        assert!(camera(&app).target() > camera(&app).zoom());
        app.pointer(0, x + w / 2, y + h / 2, true);
        assert_eq!(camera(&app).center(), Vec2::new(5120., 1440.));
        app.pointer(0, x + w + 4, y + h + 50, true);
        assert_eq!(camera(&app).center(), Vec2::new(10240., 2880.));
        app.pointer(0, x - 40, y - 3, true);
        assert_eq!(camera(&app).center(), Vec2::default());
        app.pointer(0, x + w / 2, y + h / 2, true);
        // Мышь отпустили уже вне карты. Координаты отпускания не заменяют drag_at.
        app.pointer(0, 320, 180, false);
        for _ in 0..32 {
            app.advance(17);
        }
        assert_eq!(camera(&app).center(), Vec2::new(5120., 1440.));
        assert_eq!(camera(&app).zoom(), camera(&app).target());
        let s = app.scene.as_ref().unwrap();
        assert_eq!(s.world.hero.position, home);
        assert_eq!(s.editor.as_ref().unwrap().history.undo_len(), 0);
        assert!(s.world.cells.tiles() == tiles);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn another_finger_cannot_steal_the_map_and_pause_releases_it() {
    let (mut app, dir) = workshop("map-grab", Device::Touch);
    let [x, y, w, h] = app.scene.as_ref().unwrap().map_area();
    let grabbed = |app: &App| {
        app.scene
            .as_ref()
            .unwrap()
            .editor
            .as_ref()
            .unwrap()
            .panel
            .map_finger
    };
    app.pointer(3, x, y, true);
    assert_eq!(grabbed(&app), Some(3));
    app.pointer(5, x + w / 2, y + h / 2, true);
    app.pointer(5, 320, 180, true);
    app.pointer(5, 320, 180, false);
    assert_eq!(grabbed(&app), Some(3));
    assert_eq!(camera(&app).center(), Vec2::default());
    app.pointer(3, x + w / 2, y + h / 2, true);
    assert_eq!(camera(&app).center(), Vec2::new(5120., 1440.));
    app.cancel_pointer(3);
    assert_eq!(grabbed(&app), None);
    app.pointer(3, x, y, true);
    assert_eq!(grabbed(&app), Some(3));
    assert!(app.back());
    app.pointer(3, 320, 180, false);
    assert!(app.back());
    assert_eq!(grabbed(&app), None);
    assert_eq!(camera(&app).center(), Vec2::default());
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_new_building_shows_up_before_the_next_terrain_update() {
    use mur_glitch_core::{catalog::Machine, worldgen::Cell};
    let (mut app, dir) = workshop("map-marker", Device::Keys);
    let (width, height) = app.fit(Screen::default());
    let s = app.scene.as_mut().unwrap();
    let at = Cell { x: 128, y: 12 };
    let [x, y, w, h] = s.map_area();
    let px = x + at.x * w / terrain::WIDTH as i32;
    let py = y + at.y * h / terrain::HEIGHT as i32;
    let mut image = vec![0; width * height];
    let color = |img: &[u32]| img[py as usize * width + px as usize] & 0xffffff;
    app.render(&mut image);
    let metal = 0xe3ddcd;
    assert_ne!(color(&image), metal);
    app.scene
        .as_mut()
        .unwrap()
        .world
        .build(Machine::Chest, at)
        .unwrap();
    app.render(&mut image);
    assert_eq!(color(&image), metal);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_map_hides_the_cell_from_the_pipette_rotation_and_use_keys() {
    let (mut app, dir) = workshop("map-keys", Device::Keys);
    let [x, y, w, h] = app.scene.as_ref().unwrap().map_area();
    app.pointer(0, x + w / 2, y + h / 2, true);
    // Курсор на холсте, но мышь ещё держит карту.
    app.pointer(0, 320, 180, true);
    for key in [b'Q', b'R', b'E'] {
        assert!(app.editor_key(key, true));
        app.editor_key(key, false);
        let s = app.scene.as_ref().unwrap();
        assert_eq!(s.editor.as_ref().unwrap().panel.map_finger, Some(0));
        assert!(s.editor_hover().is_none());
        assert!(!s.has_window());
    }
    app.pointer(0, x + w / 2, y + h / 2, true);
    assert_eq!(camera(&app).center(), Vec2::new(5120., 1440.));
    app.pointer(0, x + w / 2, y + h / 2, false);
    std::fs::remove_dir_all(dir).unwrap();
}
