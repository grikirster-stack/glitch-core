//! Свет мира без выгрузки. Полная сверка с Godot — verify_light.
use mur_glitch_core::art::Style;
use mur_glitch_core::catalog::{Catalog, PackBlock, Tile};
use mur_glitch_core::light::{Light, Lights};
use mur_glitch_core::terrain::{tile::*, Biome, HEIGHT, WIDTH};
use mur_glitch_core::worldgen::Cell;

fn dark() -> Lights {
    let tiles = vec![AIR; WIDTH * HEIGHT];
    Lights::new(&Catalog::new(Biome::Meadow), &tiles, &[], [])
}

#[test]
fn lantern_lights_six_cells_around() {
    let mut lights = dark();
    lights.set_tile(100, 50, LIGHT_CRYSTAL);
    let row: Vec<_> = (100..109).map(|x| lights.at(x, 50)).collect();
    assert_eq!(row, [1., 1., 1., 1., 1., 1., 1., 0., 0.]);
    // Фонари складываются, снятый гаснет.
    lights.set_tile(104, 50, LIGHT_CRYSTAL);
    assert_eq!((lights.at(102, 50), lights.count()), (2., 2));
    lights.set_tile(100, 50, AIR);
    assert_eq!((lights.at(102, 50), lights.count()), (1., 1));
}

#[test]
fn worm_does_not_count_its_own_lava() {
    let mut lights = dark();
    lights.set_tile(40, 90, LAVA);
    lights.set_tile(42, 90, LIGHT_CRYSTAL);
    let (all, lava) = (lights.at(41, 90), lights.from_tile(41, 90, LAVA));
    assert!((all - lava - 1.).abs() < 1e-6 && lava > 0.39);
    assert_eq!(lights.from_tile(41, 90, LIGHT_CRYSTAL), 1.);
}

#[test]
fn own_block_as_bright_as_lava_is_not_lava() {
    // Источник остаётся прежним, меняется только вид клетки.
    let block = PackBlock {
        key: "warm".into(),
        name: "Тёплый камень".into(),
        solid: true,
        hard: 1.,
        light: 0.4,
        bouncy: false,
        slippery: false,
        style: Style::default(),
        spread: None,
    };
    let catalog = Catalog::with_pack(Biome::Hell, &[block], &[]);
    let mut lights = Lights::new(&catalog, &vec![AIR; WIDTH * HEIGHT], &[], []);
    lights.set_tile(40, 90, LAVA);
    let before = lights.at(41, 90);
    lights.set_tile(40, 90, Tile::CUSTOM_0.0);
    assert_eq!((lights.at(41, 90), lights.count()), (before, 1));
    assert_eq!(lights.from_tile(41, 90, LAVA), 0.);
    assert_eq!(lights.from_tile(41, 90, Tile::CUSTOM_0.0), before);
}

#[test]
fn lighthouse_reaches_far_and_goes_out_once() {
    let mut lights = dark();
    let near = lights.add(Light::in_cell(300, 60, 10., 0.7));
    let far = lights.add(Light::in_cell(300, 60, 286., 4.));
    assert_eq!(lights.at(317, 60), 4.);
    assert_eq!(lights.at(318, 60), 0.);
    lights.remove(far);
    lights.remove(far);
    assert_eq!((lights.at(300, 60) * 10.).round(), 7.);
    lights.remove(near);
    assert_eq!((lights.at(300, 60), lights.count()), (0., 0));
}

#[test]
fn camera_sees_only_lights_that_touch_the_frame() {
    let vents = [Cell { x: 10, y: 10 }, Cell { x: 600, y: 170 }];
    let desk = Cell { x: 12, y: 10 };
    let tiles = vec![AIR; WIDTH * HEIGHT];
    let lights = Lights::new(&Catalog::new(Biome::Meadow), &tiles, &vents, [desk]);
    // Край рамки в 40 пикселях от терминала, до вентиляции уже дальше её круга.
    let frame = [200. + 40., 0., 900., 400.];
    let seen: Vec<_> = lights
        .near(frame)
        .map(|light| (light.x, light.radius))
        .collect();
    assert_eq!(seen, [(200., 40.)]);
    assert_eq!(lights.near([0., 0., 0., 0.]).count(), 0);
}

#[test]
fn cells_outside_the_map_are_dark_and_safe() {
    let mut lights = dark();
    lights.set_tile(-1, 5, LAVA);
    lights.set_tile(640, 179, LAVA);
    lights.set_tile(639, 179, LAVA);
    assert_eq!(lights.count(), 1);
    assert_eq!(lights.at(-50, -50), 0.);
    assert!(lights.at(640, 180) > 0.);
}
