//! Растения и лианы без Godot: отпечаток сверенных картинок и то, что видит игрок.
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    catalog::Catalog,
    cells::Cells,
    dna,
    flora::{full, runs, Flora, Plant},
    math::Vec2,
    pixels::Image,
    terrain::{tile::*, Biome, HEIGHT, WIDTH},
    world::Stage,
    worldgen::{Cell, Liana, PlantKind},
};
use std::rc::Rc;

const GROUND: (f64, f64) = (-56., 56.);

fn flora() -> Flora {
    Flora::new(&Atlas::new(&[Style::default(); 8]))
}

fn plant(kind: PlantKind, number: usize, biome: Biome) -> Plant {
    Plant {
        kind,
        dna: 0,
        number,
        biome,
        stage: Stage::Grown,
        fruit: full(kind),
        ground: GROUND,
        sway: 0.,
        floats: false,
        time: 0.,
    }
}

fn pictures(canvas: &Canvas) -> Vec<Rc<Image>> {
    let list = canvas.list.iter().filter_map(|draw| match draw {
        Draw::Picture { image, .. } => Some(image.clone()),
        _ => None,
    });
    list.collect()
}

#[test]
fn pictures_keep_the_bytes_checked_against_godot() {
    // Отпечаток снят, когда verify_flora совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте его с Godot, потом обновите число.
    use PlantKind::*;
    let flora = flora();
    let mut canvas = Canvas::default();
    for kind in [Sakura, Apple, Bush, Palm, Spruce, Mushroom, Rubber] {
        for number in 0..3 {
            for biome in [Biome::Snow, Biome::Forest] {
                flora.draw(&mut canvas, &plant(kind, number, biome));
            }
        }
    }
    for number in 0..3 {
        flora.vine(&mut canvas, Vec2::default(), 4, number, 0.);
    }
    let images = pictures(&canvas);
    let bytes = images
        .iter()
        .flat_map(|image| image.pixels.iter().flatten());
    let hash = bytes.fold(0xcbf2_9ce4_8422_2325_u64, |hash, &byte| {
        (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3)
    });
    assert_eq!((images.len(), hash), FINGERPRINT);
}

const FINGERPRINT: (usize, u64) = (114, 0x07ba_c554_2f8f_18c4);

#[test]
fn patch_changes_the_crown_and_coat_changes_the_bark() {
    let flora = flora();
    let draw = |kind, dna| {
        let mut canvas = Canvas::default();
        flora.draw(
            &mut canvas,
            &Plant {
                dna,
                ..plant(kind, 0, Biome::Meadow)
            },
        );
        pictures(&canvas)
    };
    let red = dna::of(&[4; 56], 0);
    let white = dna::of(&[1; 56], 0);
    let other_coat = dna::of(&[4; 56], 2);
    let apple = draw(PlantKind::Apple, red);
    let other = draw(PlantKind::Apple, other_coat);
    assert!(apple[0] != other[0]);
    assert!(apple.last() == other.last());
    assert!(apple.last() != draw(PlantKind::Apple, white).last());
    let palm = draw(PlantKind::Palm, red);
    let pale = draw(PlantKind::Palm, white);
    assert!(Rc::ptr_eq(&palm[0], &pale[0]));
    assert!(palm[1] != pale[1]);
    assert!(Rc::ptr_eq(&palm[1], &draw(PlantKind::Palm, other_coat)[1]));
    assert!(draw(PlantKind::Apple, -1) == draw(PlantKind::Apple, 0));
}

#[test]
fn planted_images_are_shared_then_evicted_in_drawing_order() {
    let flora = flora();
    let crown = |i: u8| {
        let mut canvas = Canvas::default();
        let patch = [1 + i % 15; 56];
        let tree = Plant {
            dna: dna::of(&patch, i / 15),
            ..plant(PlantKind::Sakura, 0, Biome::Meadow)
        };
        flora.draw(&mut canvas, &tree);
        pictures(&canvas).pop().unwrap()
    };
    let first = crown(0);
    let second = crown(1);
    for i in 2..48 {
        crown(i);
    }
    assert!(Rc::ptr_eq(&first, &crown(0)));
    crown(48);
    assert!(Rc::ptr_eq(&second, &crown(1)));
    let again = crown(0);
    assert!(!Rc::ptr_eq(&first, &again));
    assert!(first == again);
}

#[test]
fn neighbours_differ_and_the_forest_has_its_own_firs() {
    let flora = flora();
    let crown = |number, biome| {
        let mut canvas = Canvas::default();
        flora.draw(&mut canvas, &plant(PlantKind::Spruce, number, biome));
        pictures(&canvas).pop().unwrap()
    };
    let firs = [0, 1, 2].map(|number| crown(number, Biome::Forest));
    assert!(firs[0] != firs[1] && firs[1] != firs[2] && firs[0] != firs[2]);
    assert!(crown(0, Biome::Snow) == crown(1, Biome::Snow));
}

#[test]
fn picked_tree_has_no_fruit_and_petals_stay_off_the_ledge() {
    let flora = flora();
    let count = |plant: Plant| {
        let mut canvas = Canvas::default();
        flora.draw(&mut canvas, &plant);
        (canvas.list.len(), pictures(&canvas).len())
    };
    let ripe = plant(PlantKind::Apple, 0, Biome::Meadow);
    let picked = Plant { fruit: 0, ..ripe };
    assert!(count(ripe).0 > count(picked).0);
    // Ствол и ковёр лепестков — два куска одной картинки. Земли нет — ковра тоже.
    let floating = Plant {
        ground: (0., 0.),
        ..ripe
    };
    assert_eq!((count(ripe).1, count(floating).1), (3, 2));
}

#[test]
fn block_cuts_a_wild_vine_and_leaves_a_gap_in_the_road_vine() {
    let catalog = Catalog::new(Biome::Meadow);
    let mut cells = Cells::new(&catalog, vec![AIR; WIDTH * HEIGHT].into());
    let top = Cell { x: 100, y: 50 };
    let liana = |anchor| Liana {
        top,
        len: 10,
        anchor,
    };
    assert!(runs(&cells, &liana(None)).is_empty(), "не за что держаться");
    cells.set_tile(100, 49, STONE);
    assert_eq!(runs(&cells, &liana(None)), [(0, 10)]);
    cells.set_tile(100, 54, STONE);
    assert_eq!(runs(&cells, &liana(None)), [(0, 4)]);
    assert_eq!(runs(&cells, &liana(Some(0))), [(0, 4), (5, 5)]);
}
