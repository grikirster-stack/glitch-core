//! Сверка миникарты с tools/minimap_reference.gd на старте и после изменений мира.
use mur_glitch_core::{
    body::center,
    catalog::{Machine, Tile},
    godot::Variant,
    minimap::{self, Minimap, HEIGHT, WIDTH},
    skills::Skills,
    terrain::{self, Biome},
    world::{GameWorld, Player},
    worldgen::Cell,
};

const SEEDS: [i64; 3] = [31337, 4242, 12345];
const FRAMES: usize = 4;
const SIZES: [(i32, i32); 2] = [(WIDTH as i32, HEIGHT as i32), (150, 42)];
const STRIDE: i32 = terrain::WIDTH as i32;

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл minimap.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let worlds = data.as_array().expect("Ожидался список миров");
    assert_eq!(worlds.len(), SEEDS.len() * Biome::ALL.len(), "Число миров");
    let cases = SEEDS
        .into_iter()
        .flat_map(|seed| Biome::ALL.map(|b| (seed, b)));
    for (case, (seed, biome)) in worlds.iter().zip(cases) {
        let name = format!("{seed}, {}", biome.id());
        assert_eq!(case.get("seed"), Some(&Variant::Int(seed)), "{name} — сид");
        assert_eq!(
            case.get("biome").and_then(Variant::as_str),
            Some(biome.id()),
            "{name} — биом"
        );
        let frames = case.get("frames").and_then(Variant::as_array).unwrap();
        assert_eq!(frames.len(), FRAMES, "{name} — число кадров");
        let reveal = indices(case, "reveal");
        assert!(!reveal.is_empty(), "{name} — пустой список открытия");
        let sky = cell_index(case, "sky");
        let grate = cell_index(case, "grate");
        assert!(sky >= 0 && grate >= -1, "{name} — клетки неба и вентиляции");
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new(seed, biome, player);
        world.bell_only = true;
        let mut map = Minimap::new(&world);
        for (i, frame) in frames.iter().enumerate() {
            if i == 1 {
                for &cell in reveal {
                    world.explored[cell as usize] = 1;
                }
            } else if i >= 2 {
                let mut set = |at, tile: Tile| {
                    world.set_tile(
                        at % STRIDE,
                        at / STRIDE,
                        if i == 2 { tile.0 } else { Tile::AIR.0 },
                    );
                };
                set(sky, Tile::STONE);
                if grate >= 0 {
                    set(grate, Tile::VENT_GRATE);
                }
            }
            if i != 0 {
                map.refresh(&world);
            }
            check(&format!("{name}, кадр {i}"), frame, &world, &map);
        }
        check_cores(&mut world, case, &name);
        check_hero(&mut world, case, &name);
    }
    let frames = worlds.len() * FRAMES;
    println!(
        "Миникарты Godot и Rust совпали. Миров {}, кадров {frames}, пикселей {}, состояний ядра {}",
        worlds.len(),
        frames * WIDTH * HEIGHT,
        worlds.len() * 5
    );
}

fn check_cores(world: &mut GameWorld, case: &Variant, name: &str) {
    let frames = case.get("cores").and_then(Variant::as_array).unwrap();
    assert_eq!(frames.len(), 5, "{name} — число состояний ядра");
    let a = Cell { x: 40, y: 14 };
    let b = Cell {
        x: STRIDE - 40,
        y: 18,
    };
    for (i, frame) in frames.iter().enumerate() {
        match i {
            1 | 2 => world
                .build(Machine::RainbowCore, if i == 1 { a } else { b })
                .unwrap(),
            3 | 4 => {
                let at = world.building_at(if i == 3 { b } else { a }).unwrap();
                world.pick_up(at).unwrap();
            }
            _ => {}
        }
        let markers: Vec<_> = SIZES
            .into_iter()
            .filter_map(|size| minimap::core_marker(world, size))
            .map(|r| Variant::Rect2([r.x, r.y, r.w, r.h]))
            .collect();
        assert_eq!(
            frame,
            &Variant::Array(markers),
            "{name} — метки ядра, шаг {i}"
        );
    }
}

fn check_hero(world: &mut GameWorld, case: &Variant, name: &str) {
    let mut dots = Vec::new();
    let last = (STRIDE - 1, terrain::HEIGHT as i32 - 1);
    for (w, h) in SIZES {
        for cell in [(0, 0), (320, 90), (480, 33), (600, 160), last] {
            world.hero.position = center(cell);
            let (x, y) = minimap::marker(world.hero.position, (w, h));
            assert!(
                (0..w).contains(&x) && (0..h).contains(&y),
                "{name} — игрок за картой"
            );
            dots.push(Variant::Vector2i([x, y]));
        }
    }
    assert_eq!(
        case.get("hero"),
        Some(&Variant::Array(dots)),
        "{name} — игрок"
    );
}

fn cell_index(case: &Variant, key: &str) -> i32 {
    let Some(Variant::Int(n)) = case.get(key) else {
        panic!("Нет индекса {key}")
    };
    assert!(
        *n < (terrain::WIDTH * terrain::HEIGHT) as i64,
        "{key} за краем мира"
    );
    i32::try_from(*n).unwrap()
}

fn indices<'a>(case: &'a Variant, key: &str) -> &'a [i32] {
    let Some(Variant::PackedInt32Array(list)) = case.get(key) else {
        panic!("Нет списка {key}")
    };
    list
}

fn index(cell: Cell) -> i32 {
    cell.y * STRIDE + cell.x
}

fn check(name: &str, frame: &Variant, world: &GameWorld, map: &Minimap) {
    let rgba = frame.get("map").and_then(Variant::as_bytes).unwrap();
    let fog = frame.get("fog").and_then(Variant::as_bytes).unwrap();
    let pixels = map.image().pixels.as_flattened();
    assert_eq!(rgba.len(), WIDTH * HEIGHT * 4, "{name} — размер RGBA");
    assert_eq!(pixels.len(), rgba.len(), "{name} — размер карты");
    assert_eq!(fog.len(), WIDTH * HEIGHT, "{name} — размер маски");
    for (i, &seen) in fog.iter().enumerate() {
        let (x, y) = (i % WIDTH, i / WIDTH);
        let range = i * 4..i * 4 + 4;
        assert_eq!(
            pixels[range.clone()],
            rgba[range],
            "{name} — цвет ({x}, {y})"
        );
        assert_eq!(
            u8::from(minimap::open(world, x, y)),
            seen,
            "{name} — туман ({x}, {y})"
        );
    }
    let ruins: Vec<_> = minimap::ruins(world).map(index).collect();
    let mut vents = Vec::new();
    let mut sealed = Vec::new();
    for (cell, grate) in minimap::vents(world) {
        vents.push(index(cell));
        if grate {
            sealed.push(index(cell));
        }
    }
    assert_eq!(ruins, indices(frame, "ruins"), "{name} — руины");
    assert_eq!(vents, indices(frame, "vents"), "{name} — вентиляции");
    assert_eq!(sealed, indices(frame, "sealed"), "{name} — решётки");
    assert_eq!(
        frame.get("village"),
        Some(&Variant::Bool(minimap::village(world).is_some())),
        "{name} — деревня"
    );
}
