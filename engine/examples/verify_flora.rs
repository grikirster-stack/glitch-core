//! Сверка растений и лиан с Godot по свежей выгрузке tools/flora_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    body::Space,
    canvas::{Canvas, Draw},
    catalog::Catalog,
    cells::Cells,
    flora::{self, Flora, Plant},
    math::Vec2,
    shadow,
    terrain::{Biome, HEIGHT, WIDTH},
    world::Stage,
    worldgen::{PlantKind::*, World},
};
use std::{
    collections::{BTreeMap, BTreeSet},
    time::Instant,
};

fn main() {
    let mut recording = Recording::open();
    let atlas = Atlas::new(&[Style::default(); 8]);
    let start = Instant::now();
    let flora = Flora::new(&atlas);
    let spent = start.elapsed();
    let mut canvas = Canvas::default();
    let mut commands = 0;

    let kinds = [
        Sakura, Apple, Bush, Palm, Spruce, Mushroom, Rubber, Wheat, Nest, Cow, Boletus,
    ];
    for kind in kinds {
        assert_eq!(
            flora::full(kind),
            recording.u8().into(),
            "плодов на {kind:?}"
        );
    }
    let plants = recording.u16();
    let with_dna = recording.u16();
    let mut forms = BTreeMap::<String, BTreeSet<i64>>::new();
    for i in 0..plants + with_dna {
        let (dna, form) = if i < plants {
            (0, String::new())
        } else {
            (i64::from_le_bytes(recording.bytes()), recording.text())
        };
        let [biome, kind, number, fruit] = std::array::from_fn(|_| usize::from(recording.u8()));
        let ground = (recording.f32().into(), recording.f32().into());
        let plant = Plant {
            biome: Biome::ALL[biome],
            kind: kinds[kind],
            dna,
            number,
            fruit,
            ground,
            time: recording.f64(),
            sway: recording.f64(),
            stage: kinds[kind].stage(recording.f64()),
            floats: recording.u8() == 1,
        };
        canvas.clear();
        flora.draw(&mut canvas, &plant);
        if dna != 0 && plant.stage == Stage::Young(0.5) {
            check_textures(&mut recording, &canvas, &form, &plant);
        }
        commands += recording.check(&canvas, (i, &form, plant));
        if i >= plants && plant.stage == Stage::Grown && fruit > 0 {
            assert_ne!(dna, 0, "{form}, нет ДНК");
            forms.entry(form).or_default().insert(dna);
        }
    }
    assert_eq!(forms.len(), 14, "варианты с ДНК: {forms:?}");
    for (form, genes) in forms {
        assert_eq!(genes.len(), 3, "{form}, ДНК: {genes:?}");
    }
    let vines = recording.u16();
    for _ in 0..vines {
        let top = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let (cells, number) = (recording.u8(), recording.u8());
        let time = recording.f64();
        canvas.clear();
        flora.vine(&mut canvas, top, (0., cells.into()), number.into(), time);
        commands += recording.check(&canvas, (top, cells, number, time));
    }
    let (runs, spans) = check_world(&mut recording);
    let pictures = recording.images.len();
    recording.finish();
    println!(
        "Godot и Rust совпали. Растений {plants} обычных, {with_dna} с ДНК, лиан {vines}, команд {commands}, картинок {pictures}"
    );
    println!("На пути лиан копали и строили — кусков {runs}, земля под {spans} растениями та же");
    println!(
        "Картинки растений на Rust рисуются за {:.0} мс",
        spent.as_secs_f64() * 1e3
    );
}

/// Общая сверка команд указывает на картинку целиком. Для каждой новой пары
/// текстур сразу показываем и первый отличающийся пиксель.
fn check_textures(recording: &mut Recording, canvas: &Canvas, form: &str, plant: &Plant) {
    let mut images = canvas.list.iter().filter_map(|draw| match draw {
        Draw::Picture { image, .. } => Some(image),
        _ => None,
    });
    for part in ["ствол", "крона"] {
        let index = usize::from(recording.u16());
        let expected = &recording.images[index];
        let actual = images
            .next()
            .unwrap_or_else(|| panic!("{form}, {plant:?}: нет картинки «{part}»"));
        assert_eq!(
            (actual.width, actual.height),
            (expected.width, expected.height),
            "{form}, {part}, размер, {plant:?}"
        );
        if let Some(i) = actual
            .pixels
            .iter()
            .zip(&expected.pixels)
            .position(|(a, b)| a != b)
        {
            let width = actual.width as usize;
            panic!(
                "{form}, {part}, {plant:?}, пиксель ({}, {}), RGBA Godot {:?}, Rust {:?}",
                i % width,
                i / width,
                expected.pixels[i],
                actual.pixels[i]
            );
        }
    }
}

/// Мир, в котором у лиан и растений копали: какие куски лиан висят и где под растением земля.
fn check_world(recording: &mut Recording) -> (usize, usize) {
    let world = World::generate(31337, Biome::Meadow);
    let catalog = Catalog::new(world.biome);
    let tiles = recording.bytes::<{ WIDTH * HEIGHT }>();
    let cells = Cells::new(&catalog, tiles.to_vec().into());
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let mut runs = 0;
    assert_eq!(world.lianas.len(), usize::from(recording.u16()), "лиан");
    for liana in &world.lianas {
        let expected: Vec<(i32, i32)> = (0..recording.u8())
            .map(|_| (recording.u8().into(), recording.u8().into()))
            .collect();
        assert_eq!(flora::runs(&cells, liana), expected, "{liana:?}");
        runs += expected.len();
    }
    assert_eq!(world.plants.len(), usize::from(recording.u16()), "растений");
    for plant in &world.plants {
        let expected = (recording.f32().into(), recording.f32().into());
        let ground = shadow::ground(&space, plant.ground.x, plant.ground.y, 3);
        assert_eq!(ground.unwrap_or_default(), expected, "{plant:?}");
    }
    (runs, world.plants.len())
}
