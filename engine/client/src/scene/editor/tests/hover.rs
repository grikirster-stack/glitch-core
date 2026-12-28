//! Только слой указателя. Пиксели карты, палитры и подсказок HUD сюда не попадают.
use super::*;
use crate::{HEIGHT, WIDTH};
use mur_glitch_core::{body::center, catalog::Machine, math::round, worldgen::Cell};

const AT: Cell = Cell { x: 110, y: 10 };
const BLACK: u32 = 0xff000000;

fn sample(name: &str, device: Device) -> (App, PathBuf) {
    let (mut app, dir) = workshop(name, device);
    let e = app.scene.as_mut().unwrap().editor.as_mut().unwrap();
    e.camera.jump_to(center((AT.x, AT.y)));
    if device == Device::Keys {
        app.hover(320, 180);
        app.advance(17);
    }
    assert_eq!(camera(&app).cell_at(screen((320, 180))), (AT.x, AT.y));
    (app, dir)
}

fn layer(app: &App, background: u32) -> Vec<u32> {
    let mut dots = vec![background; WIDTH * HEIGHT];
    let mut canvas = Canvas::new(&mut dots, (WIDTH as i32, HEIGHT as i32));
    app.scene.as_ref().unwrap().draw_brush_outline(&mut canvas);
    dots
}

// Берём середину клетки с запасом от обводки, даже у одиночной постройки.
fn inside(app: &App, dx: i32, dy: i32) -> impl Iterator<Item = usize> {
    let p = camera(app).world_to_screen(center((AT.x + dx, AT.y + dy))) * 0.5;
    let (x, y) = (round(p.x()) as usize, round(p.y()) as usize);
    (y - 3..=y + 3).flat_map(move |v| (x - 3..=x + 3).map(move |u| v * WIDTH + u))
}

fn key(app: &mut App, vk: u8) {
    assert!(app.editor_key(vk, true));
    app.editor_key(vk, false);
}

#[test]
fn wide_brush_repeats_translucent_stone_but_a_chest_stays_in_one_cell() {
    let (mut app, dir) = sample("hover-wide", Device::Keys);
    for _ in 0..4 {
        key(&mut app, 0xdd); // ] до 9×9.
    }
    let dark = layer(&app, BLACK);
    let light = layer(&app, 0xffffffff);
    // У непрозрачного значка разность была бы 0, у пустого места — 255.
    for (dx, dy) in [(0, 0), (3, -3), (-3, 2)] {
        let half = |i: usize| (126..=129).contains(&(light[i] & 255).abs_diff(dark[i] & 255));
        assert!(
            inside(&app, dx, dy).any(half),
            "нет полупрозрачного камня в {dx},{dy}"
        );
    }
    assert!(inside(&app, 5, 0).all(|i| dark[i] == BLACK));

    key(&mut app, b'9'); // Сундук в быстром ряду.
    let e = app.scene.as_ref().unwrap().editor.as_ref().unwrap();
    assert_eq!(e.panel.tools.size(), 9);
    let chest = layer(&app, BLACK);
    assert!(inside(&app, 0, 0).any(|i| chest[i] != BLACK));
    // Вне единственной клетки и её рамки нет ни повторов, ни большой рамки.
    let margin = (camera(&app).zoom() * TILE * 0.25).ceil() as usize + 2;
    assert!(chest.iter().enumerate().all(|(i, &dot)| {
        dot == BLACK || (i % WIDTH).abs_diff(320) <= margin && (i / WIDTH).abs_diff(180) <= margin
    }));
    key(&mut app, b'X');
    let eraser = layer(&app, BLACK);
    assert!(eraser.iter().any(|&dot| dot != BLACK));
    assert!(inside(&app, 0, 0).all(|i| eraser[i] == BLACK));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn hand_frames_a_door_or_chest_but_not_empty_air() {
    let (mut app, dir) = sample("hover-hand", Device::Keys);
    key(&mut app, b'H');
    assert!(layer(&app, BLACK).iter().all(|&dot| dot == BLACK));
    let framed = |app: &App| {
        let dots = layer(app, BLACK);
        assert!(inside(app, 0, 0).all(|i| dots[i] == BLACK));
        let row = &dots[180 * WIDTH..181 * WIDTH];
        assert!(row[309..320].iter().any(|&p| p != BLACK));
        assert!(row[321..332].iter().any(|&p| p != BLACK));
    };
    for tile in [Tile::DOOR, Tile::DOOR_OPEN] {
        app.scene
            .as_mut()
            .unwrap()
            .world
            .set_tile(AT.x, AT.y, tile.0);
        framed(&app);
    }
    let world = &mut app.scene.as_mut().unwrap().world;
    world.set_tile(AT.x, AT.y, Tile::AIR.0);
    world.build(Machine::Chest, AT).unwrap();
    framed(&app);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_second_finger_hides_the_preview_until_the_next_touch() {
    let (mut app, dir) = sample("hover-pinch", Device::Touch);
    let blank = |app: &App| layer(app, BLACK).iter().all(|&p| p == BLACK);
    assert!(blank(&app));
    app.pointer(1, 320, 180, true);
    assert!(!blank(&app));
    app.pointer(2, 410, 180, true);
    assert!(blank(&app));
    app.pointer(2, 450, 180, true);
    app.advance(17);
    assert!(blank(&app));
    app.pointer(2, 450, 180, false);
    app.pointer(1, 320, 180, false);
    assert!(blank(&app));
    app.pointer(3, 320, 180, true);
    assert!(!blank(&app));
    app.cancel_pointer(3);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_label_follows_the_brush_and_names_a_building_before_the_tile() {
    let (mut app, dir) = sample("hover-name", Device::Keys);
    let label = |app: &App| app.scene.as_ref().unwrap().cell_label();
    assert_eq!(label(&app).as_deref(), Some("клетка 110, 10"));
    let s = app.scene.as_mut().unwrap();
    s.world.set_tile(AT.x, AT.y, Tile::STONE.0);
    assert_eq!(label(&app).as_deref(), Some("клетка 110, 10: Камень"));
    let s = app.scene.as_mut().unwrap();
    s.world.set_tile(AT.x, AT.y, Tile::AIR.0);
    s.world.build(Machine::Chest, AT).unwrap();
    let chest = s.world.catalog.item_name(Machine::Chest.item().unwrap());
    assert_eq!(s.cell_label().unwrap(), format!("клетка 110, 10: {chest}"));
    let [x, y, ..] = s.map_area();
    app.hover(x + 1, y + 1);
    app.advance(17);
    assert_eq!(label(&app), None);
    app.pointer(0, x + 1, y + 1, true);
    app.pointer(0, 320, 180, true);
    app.advance(17);
    assert_eq!(label(&app), None);
    app.pointer(0, 320, 180, false);
    std::fs::remove_dir_all(dir).unwrap();
}
