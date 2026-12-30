//! Сверка декора со свежей выгрузкой tools/decor_reference.gd: все картинки до байта и что
//! растёт в каждой клетке восьми краёв, в новом мире и после правок.
use mur_glitch_core::{
    art::decor,
    decor::{Decor, Kind, TEXTURES},
    godot::Variant,
    skills::Skills,
    terrain::{Biome, HEIGHT, WIDTH},
    view::View,
    world::{GameWorld, Player},
};

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&file).expect("Эталон не читается");
    same_pictures(data.get("pictures").and_then(Variant::as_bytes).unwrap());
    let Some(Variant::Array(worlds)) = data.get("worlds") else {
        panic!("в эталоне нет миров")
    };
    let mut grown = [0; Kind::ALL.len()];
    let mut edits = 0;
    for (case, biome) in worlds.iter().zip(Biome::ALL.into_iter().cycle()) {
        let seed = case.get("seed").and_then(Variant::as_int).unwrap();
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new(seed, biome, player);
        world.bell_only = true;
        let mut view = View::new(biome, &world.land.surface, &world.cells);
        if let Some(city) = &world.land.city {
            view.pave(city.span);
        }
        let name = format!("{seed}, {}", biome.id());
        let start = case.get("start").and_then(Variant::as_bytes).unwrap();
        let mut kinds = same_map(&name, start, &world, &view);
        let Some(Variant::PackedInt32Array(changes)) = case.get("edits") else {
            panic!("{name}: нет правок")
        };
        for &[x, y, tile] in changes.as_chunks().0 {
            world.set_tile(x, y, tile as u8);
        }
        edits += changes.len() / 3;
        let end = case.get("end").and_then(Variant::as_bytes).unwrap();
        // Стебли бывают только в мирах прошлых версий: свечники там сложены из клеток.
        kinds.extend(same_map(&format!("{name}, правки"), end, &world, &view));
        for kind in kinds {
            grown[kind] += 1;
        }
    }
    println!(
        "Декор Godot и Rust совпал: миров {}, правок {edits}, картинок {}",
        worlds.len(),
        decor().len()
    );
    for (kind, count) in Kind::ALL.iter().zip(grown) {
        println!("  {kind:?}: {count}");
        assert!(count > 0, "{kind:?} нигде не выросло");
    }
}

fn same_pictures(godot: &[u8]) {
    let ours = decor();
    assert_eq!(ours.len() * 1024, godot.len(), "число картинок");
    for (i, (ours, godot)) in ours.iter().zip(godot.chunks(1024)).enumerate() {
        let name = format!("{:?}, фактура {}", Kind::ALL[i / TEXTURES], i % TEXTURES);
        for (at, (ours, godot)) in ours.0.iter().zip(godot.as_chunks::<4>().0).enumerate() {
            assert_eq!(godot, ours, "{name}, точка ({}, {})", at % 16, at / 16);
        }
    }
}

/// Сравнивает все клетки. Возвращает виды того, что выросло.
fn same_map(name: &str, godot: &[u8], world: &GameWorld, view: &View) -> Vec<usize> {
    let decor = Decor::new(&world.land, world.cells.tiles(), view);
    let mut kinds = Vec::new();
    for y in 0..HEIGHT {
        for x in 0..WIDTH {
            let ours = decor.at(x, y);
            // В игре ноль — пусто, дальше номера картинок.
            let code = usize::from(godot[y * WIDTH + x]);
            assert_eq!(code.checked_sub(1), ours, "{name}, клетка ({x}, {y})");
            kinds.extend(ours.map(|picture| picture / TEXTURES));
        }
    }
    kinds
}
