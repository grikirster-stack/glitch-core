//! Картинки тайлов без Godot: отпечаток сверенного атласа и свойства, которые видит игрок.
use mur_glitch_core::{
    art::{icon, variant, Atlas, Picture, Style, LEFT, NONE, RIGHT, TILES, TOP, VARIANTS},
    catalog::{Catalog, Item, Tile},
    cells::Cells,
    terrain::{tile::*, Biome, Terrain, HEIGHT, WIDTH},
    view::View,
};

fn atlas() -> Atlas {
    Atlas::new(&[Style::default(); 8])
}

fn catalog() -> Catalog {
    Catalog::new(Biome::Meadow)
}

/// FNV-1a по всем картинкам подряд.
fn fingerprint(tiles: &[Picture]) -> u64 {
    tiles
        .iter()
        .flat_map(|tile| tile.0.iter().flatten())
        .fold(0xcbf2_9ce4_8422_2325, |hash, &byte| {
            (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3)
        })
}

#[test]
fn atlas_keeps_the_bytes_checked_against_godot() {
    // Отпечаток снят, когда verify_art совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте атлас с Godot, потом обновите число.
    let atlas = atlas();
    assert_eq!(atlas.tiles.len(), 7104);
    assert_eq!(fingerprint(&atlas.tiles), FINGERPRINT);
}

const FINGERPRINT: u64 = 0x7c0e_4e5a_5394_cc47;

#[test]
fn every_item_has_the_icon_checked_against_godot() {
    // Вещи сверяет verify_art, а значки построек игра снимает видеокартой: с её снимком
    // они один раз сверены до байта.
    let (atlas, catalog) = (atlas(), catalog());
    let icons: Vec<Picture> = (1..Item::COUNT as u16)
        .map(|id| (Item(id), catalog.item(Item(id))))
        .filter(|(_, def)| !def.legacy)
        .map(|(item, def)| icon(&atlas, &catalog, item).expect(def.name))
        .collect();
    assert_eq!(icons.len(), 171);
    assert_eq!(fingerprint(&icons), ICONS);
}

const ICONS: u64 = 0x612c_766e_d1e8_8246;

#[test]
fn every_tile_is_drawn_and_solid_ground_has_no_holes() {
    let (atlas, catalog) = (atlas(), catalog());
    for id in 1..TILES as u8 {
        for v in 0..VARIANTS {
            let slot = atlas.slot(id, v);
            assert_ne!(slot, NONE, "тайл {id}, вариант {v}");
        }
        let face = &atlas.tiles[usize::from(atlas.slot(id, 0))];
        assert!(face.0.iter().any(|p| p[3] > 0), "тайл {id} пустой");
        // Стекло прозрачно, фонарь висит в воздухе, над снежной горкой пусто.
        let solid = catalog.tile(Tile(id)).solid;
        if solid && !matches!(id, GLASS | LIGHT_CRYSTAL | 47..=49) {
            assert!(face.0.iter().all(|p| p[3] == 255), "дыра в тайле {id}");
        }
    }
}

#[test]
fn cell_picture_follows_neighbours_and_depth() {
    let atlas = atlas();
    let map = Terrain::generate(31337, Biome::Meadow);
    let surface = map.surface;
    let mut cells = Cells::new(&catalog(), map.tiles);
    let view = View::new(Biome::Meadow, &surface, &cells);
    // Одинокий камень в воздухе: открыты все стороны, фактура зависит только от места.
    let (x, y) = (100, usize::from(surface[100]) - 6);
    cells.set_tile(x as i32, y as i32, STONE);
    let alone = view.slot(&atlas, &cells, x, y);
    cells.set_tile(x as i32, y as i32 + 1, STONE);
    cells.set_tile(x as i32 - 1, y as i32, DIRT);
    let covered = view.slot(&atlas, &cells, x, y);
    let texture = (0..4)
        .find(|&t| atlas.slot(STONE, variant(0, t, 15)) == alone)
        .expect("камень со всеми открытыми сторонами");
    assert_eq!(covered, atlas.slot(STONE, variant(0, texture, TOP | RIGHT)));
    assert_ne!(covered, atlas.slot(STONE, variant(0, texture, TOP | LEFT)));
    // У дна мира порода глубин.
    let deep = view.slot(&atlas, &cells, x, HEIGHT - 2);
    assert_eq!(cells.tiles()[(HEIGHT - 2) * WIDTH + x], BEDROCK);
    assert_eq!(deep, atlas.slot(BEDROCK, 0));
}

#[test]
fn calm_water_has_one_height_for_the_whole_surface() {
    let atlas = atlas();
    let mut cells = Cells::new(&catalog(), vec![AIR; WIDTH * HEIGHT].into());
    for x in 9..=20 {
        for y in 100..104 {
            cells.set_tile(
                x,
                y,
                if x == 9 || x == 20 || y == 103 {
                    STONE
                } else {
                    WATER
                },
            );
        }
    }
    // Ведро делится на десять столбцов с остатком: восемь мокрых клеток из десяти.
    cells.pour(14, 99, 8);
    for _ in 0..240 {
        cells.step();
    }
    cells.scoop(10, 100, 4);
    for _ in 0..240 {
        cells.step();
    }
    let view = View::new(Biome::Meadow, &[100; WIDTH], &cells);
    let top: Vec<u16> = (10..20)
        .map(|x| view.slot(&atlas, &cells, x, 100))
        .collect();
    assert!(
        top.iter().all(|&slot| slot == top[0]),
        "ступеньки на глади: {top:?}"
    );
    assert_ne!(
        top[0],
        view.slot(&atlas, &cells, 12, 101),
        "глубже вода темнее"
    );
}

#[test]
fn settled_water_looks_the_same_as_in_a_fresh_view() {
    // Гладь обновляем только в задетых рядах. Не отметили ряд — на экране осталась бы старая вода.
    let map = Terrain::generate(31337, Biome::Meadow);
    let surface = map.surface;
    let caves: Vec<(i32, i32)> = (0..WIDTH * HEIGHT)
        .filter(|&i| map.tiles[i] == AIR && i / WIDTH > usize::from(surface[i % WIDTH]) + 4)
        .step_by(211)
        .map(|i| ((i % WIDTH) as i32, (i / WIDTH) as i32))
        .collect();
    assert!(caves.len() > 60, "пещер {}", caves.len());
    let mut cells = Cells::new(&catalog(), map.tiles);
    let mut view = View::new(Biome::Meadow, &surface, &cells);
    for (k, (x, y)) in caves.into_iter().enumerate() {
        cells.pour(x, y, 60);
        view.settle(&mut cells);
        let still = view.clone();
        match k % 6 {
            0 => cells.set_tile(x, y + 1, AIR),
            1 => cells.set_tile(x, y, STONE),
            2 => cells.set_tile(x, y - 1, LAVA),
            3 => cells.lift_water(&[(y as usize * WIDTH + x as usize) as u32]),
            4 => drop(cells.scoop(x, y, 8)),
            _ => cells.set_water(x, y, 3),
        }
        // Правки между кадрами копятся: сводим гладь то сразу, то через несколько шагов.
        for _ in 0..k % 9 {
            cells.step();
        }
        view.settle(&mut cells);
        let fresh = View::new(Biome::Meadow, &surface, &cells);
        assert!(view == fresh, "правка {k} у клетки ({x}, {y})");
        assert!(view != still || k % 6 == 0, "правка {k} не изменила воду");
    }
}
