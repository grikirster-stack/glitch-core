//! Поиск пути без выгрузки. Полная сверка с Godot — verify_path.
use mur_glitch_core::catalog::{Catalog, Tile};
use mur_glitch_core::path::Paths;
use mur_glitch_core::terrain::{tile::*, Biome, HEIGHT, WIDTH};
use mur_glitch_core::worldgen::{Cell, World};

/// Каменный мир, в котором вырезана комната.
fn room(width: i32, height: i32) -> Paths {
    let tiles = vec![STONE; WIDTH * HEIGHT];
    let mut paths = Paths::new(&Catalog::new(Biome::Meadow), &tiles);
    for y in 0..height {
        for x in 0..width {
            paths.set_tile(10 + x, 10 + y, AIR);
        }
    }
    paths
}

fn walk(paths: &mut Paths, from: (i32, i32), to: (i32, i32)) -> Vec<(i32, i32)> {
    let cell = |(x, y)| Cell {
        x: 10 + x,
        y: 10 + y,
    };
    let path = paths.find(cell(from), cell(to));
    path.iter().map(|c| (c.x - 10, c.y - 10)).collect()
}

#[test]
fn shadow_does_not_cut_corners() {
    let mut paths = room(3, 3);
    assert_eq!(walk(&mut paths, (0, 0), (1, 1)).len(), 2);
    // Угол занят, по диагонали мимо него нельзя.
    paths.set_tile(11, 10, STONE);
    assert_eq!(walk(&mut paths, (0, 0), (1, 1)), [(0, 0), (0, 1), (1, 1)]);
}

#[test]
fn airlock_stops_a_shadow_even_open() {
    let mut paths = room(9, 1);
    for (tile, open) in [
        (AIR, true),
        (Tile::AIRLOCK_OPEN.0, false),
        (AIR, true),
        (Tile::DOOR_OPEN.0, true),
    ] {
        paths.set_tile(14, 10, tile);
        assert_eq!(!walk(&mut paths, (0, 0), (8, 0)).is_empty(), open, "{tile}");
    }
}

#[test]
fn no_way_through_rock_or_off_the_map() {
    let mut paths = room(4, 1);
    assert!(walk(&mut paths, (0, 0), (30, 0)).is_empty());
    assert!(walk(&mut paths, (30, 0), (0, 0)).is_empty());
    assert!(walk(&mut paths, (0, 0), (-60, 0)).is_empty());
    assert_eq!(walk(&mut paths, (2, 0), (2, 0)), [(2, 0)]);
    assert!(walk(&mut paths, (30, 0), (30, 0)).is_empty());
    assert!(!paths.is_solid(Cell { x: -1, y: 0 }));
}

#[test]
fn one_flood_answers_for_every_cell() {
    let world = World::generate(4242, Biome::Mushroom);
    let mut paths = Paths::new(&Catalog::new(world.biome), &world.tiles);
    let hero = world.camp;
    // Клетки вразброс по всей карте, из каждой ищем дорогу к лагерю.
    let cells: Vec<Cell> = (0..400)
        .map(|k| Cell {
            x: k * 97 % 640,
            y: k * 41 % 180,
        })
        .collect();
    let found: Vec<bool> = cells
        .iter()
        .map(|&cell| !paths.find(cell, hero).is_empty())
        .collect();
    let reach = paths.flood(hero);
    let flooded: Vec<bool> = cells.iter().map(|&cell| paths.leads(reach, cell)).collect();
    assert_eq!(found, flooded);
    assert!(found.contains(&true) && found.contains(&false));
}

#[test]
fn the_way_down_does_not_lead_back_up() {
    // Комната с ямой посередине: слева и справа от неё полки.
    let mut paths = room(9, 5);
    for x in [0, 1, 2, 6, 7, 8] {
        for y in 2..5 {
            paths.set_tile(10 + x, 10 + y, STONE);
        }
    }
    let cell = |x: i32, y: i32| Cell {
        x: 10 + x,
        y: 10 + y,
    };
    let (shelf, pit) = (cell(1, 1), cell(4, 4));
    let reach = paths.flood_downhill(pit);
    assert!(paths.leads(reach, shelf) && paths.leads(reach, cell(8, 0)));
    let reach = paths.flood_downhill(shelf);
    assert!(paths.leads(reach, cell(7, 1)), "над ямой дорога ровная");
    assert!(!paths.leads(reach, pit) && !paths.leads(reach, cell(4, 2)));
    let reach = paths.flood(shelf);
    assert!(paths.leads(reach, pit), "а просто дорога есть");
}
