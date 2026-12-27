//! Мазки редактора мастерской: границы истории и соседние клетки (ADR-011).
use mur_glitch_core::{
    catalog::{Machine, Tile},
    editor::{
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{save, GameWorld, Pace, Player},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const AT: Cell = Cell { x: 100, y: 8 };

fn workshop() -> (GameWorld, Tools, History) {
    let world = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    let tools = Tools::open(&Palette::new(&world.catalog, vec![]), &Variant::Nil);
    (world, tools, History::default())
}

#[test]
fn only_forty_strokes_fit_and_an_empty_one_keeps_redo() {
    let (mut w, tools, mut h) = workshop();
    for x in 80..=120 {
        w.set_tile(x, AT.y, Tile::AIR.0);
        h.stroke_to(&mut w, &tools, Cell { x, ..AT }, false, true);
        assert!(h.finish(&w));
    }
    assert_eq!((h.strokes, h.undo_len()), (41, 40));
    assert!(h.undo(&mut w));
    h.stroke_to(&mut w, &tools, AT, false, true); // Камень поверх камня.
    assert!(!h.finish(&w));
    assert_eq!((h.undo_len(), h.redo_len()), (39, 1));
    assert!(h.redo(&mut w));
    for _ in 0..40 {
        assert!(h.undo(&mut w));
    }
    assert!(!h.undo(&mut w));
    assert_eq!(w.cells.tile(80, AT.y), Tile::STONE.0);
    assert!((81..=120).all(|x| w.cells.tile(x, AT.y) == Tile::AIR.0));
}

#[test]
fn undo_and_redo_move_the_same_water_including_invisible_films() {
    let (mut w, tools, mut h) = workshop();
    let Cell { x, y } = AT;
    w.cells.set_water(x, y, 8);
    w.cells.set_water(x, y - 1, 1);
    let levels =
        |w: &GameWorld| [(x, y), (x, y - 1), (x - 1, y)].map(|(x, y)| w.cells.water_at(x, y));
    h.stroke_to(&mut w, &tools, AT, false, true);
    assert!(h.finish(&w));
    // Семь порций долили верхнюю клетку, восьмая ушла влево.
    assert_eq!(levels(&w), [0, 8, 1]);
    assert_eq!(w.cells.tile(x - 1, y), Tile::AIR.0);
    assert!(h.undo(&mut w));
    assert_eq!(levels(&w), [8, 1, 0]);
    assert_eq!(w.cells.tile(x, y - 1), Tile::AIR.0);
    assert!(h.redo(&mut w));
    assert_eq!(levels(&w), [0, 8, 1]);
    h.stroke_to(&mut w, &tools, Cell { x: x - 1, y }, true, true);
    assert_eq!(levels(&w), [0, 8, 0]);
    h.cancel(&mut w);
    assert_eq!(levels(&w), [0, 8, 1]);
}

#[test]
fn erasing_the_floor_drops_only_the_unrooted_tree_as_one_stroke() {
    let (mut w, tools, mut h) = workshop();
    let tree = [
        (100, 8, Tile::DIRT),
        (100, 7, Tile::TREE),
        (101, 7, Tile::LEAVES),
    ];
    for (x, y, tile) in tree {
        w.set_tile(x, y, tile.0);
    }
    w.set_tile(104, 8, Tile::STONE.0);
    w.set_tile(104, 7, Tile::TREE.0);
    h.stroke_to(&mut w, &tools, AT, true, true);
    assert!(h.finish(&w));
    assert_eq!((h.erased, h.undo_len()), (1, 1));
    assert!(h.undo(&mut w));
    for (x, y, tile) in tree {
        assert_eq!(w.cells.tile(x, y), tile.0);
    }
    assert!(h.redo(&mut w));
    assert!(tree
        .iter()
        .all(|&(x, y, _)| w.cells.tile(x, y) == Tile::AIR.0));
    assert_eq!(w.cells.tile(104, 7), Tile::TREE.0);
    assert!(w.drops.list.is_empty());
}

#[test]
fn grate_only_fits_a_vent_and_undo_reopens_it() {
    let (mut w, mut tools, mut h) = workshop();
    let palette = Palette::new(&w.catalog, vec![]);
    tools.pick(&palette, Brush::Tile(Tile::VENT_GRATE));
    assert_eq!(
        h.stroke_to(&mut w, &tools, AT, false, true),
        Some("Решётку ставят на вентиляцию.")
    );
    assert!(!h.finish(&w));
    let vent = w.land.vents[0];
    let sealed = |w: &GameWorld| w.grates.iter().any(|&(c, _)| c == vent);
    assert_eq!(h.stroke_to(&mut w, &tools, vent, false, true), None);
    assert!(h.finish(&w) && sealed(&w));
    assert!(h.undo(&mut w) && !sealed(&w));
    assert!(h.redo(&mut w) && sealed(&w));
}

#[test]
fn permanent_cache_protects_its_back_and_the_game_ignores_the_editor() {
    let (mut w, tools, mut h) = workshop();
    let i = AT.y as usize * WIDTH + AT.x as usize;
    w.backs[i] = 2;
    w.build(Machine::Chest, AT).unwrap();
    let chest = w.building_at(AT).unwrap();
    w.buildings[chest].permanent = true;
    assert!(h.stroke_to(&mut w, &tools, AT, true, true).is_some());
    assert!(!h.finish(&w));
    assert_eq!(w.backs[i], 2);
    assert!(w.building_at(AT).is_some());
    w.clock.pace = Pace::Game;
    w.hero.safe = false;
    let bare = Cell { x: 103, ..AT };
    h.stroke_to(&mut w, &tools, bare, false, true);
    assert_eq!(w.cells.tile(bare.x, bare.y), Tile::AIR.0);
    assert!(!h.finish(&w) && !h.undo(&mut w) && !h.redo(&mut w));
    assert_eq!((h.strokes, h.painted, h.erased), (0, 0, 0));
}

#[test]
fn erasing_a_terminal_and_undoing_it_survive_a_world_save() {
    let (mut w, tools, mut h) = workshop();
    let terminal = *w
        .land
        .terminals
        .iter()
        .find(|t| t.chapter == Some(1))
        .unwrap();
    let Cell { x, y } = terminal.cell;
    let chapters = |w: &GameWorld| {
        w.save()
            .get("world")
            .unwrap()
            .get("terminal_chapters")
            .unwrap()
            .clone()
    };
    let initial = chapters(&w);
    let reopen = |w: &GameWorld| {
        let file = save::encode(&w.save());
        GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap()
    };
    h.stroke_to(&mut w, &tools, terminal.cell, true, true);
    assert!(h.finish(&w));
    let erased = reopen(&w);
    assert_eq!(chapters(&erased), initial);
    assert_eq!(erased.cells.tile(x, y), Tile::AIR.0);
    assert!(erased
        .land
        .terminals
        .iter()
        .all(|t| t.cell != terminal.cell));
    assert!(h.undo(&mut w));
    let restored = reopen(&w);
    assert_eq!(chapters(&restored), initial);
    assert_eq!(restored.cells.tile(x, y), Tile::TERMINAL.0);
    assert!(restored.land.terminals.contains(&terminal));
    assert!(h.redo(&mut w));
    assert!(!w.land.terminals.contains(&terminal));
}

#[test]
fn extreme_pointer_coordinates_clip_to_the_world_even_for_a_wide_brush() {
    let (mut w, mut tools, mut h) = workshop();
    tools.step_size(4);
    let edge = WIDTH as i32 - 1;
    for x in [0, edge] {
        w.set_tile(x, 0, Tile::AIR.0);
    }
    // Квадрат 9×9 касается только верхнего ряда, оба конца далеко за картой.
    let at = |x| Cell { x, y: -4 };
    h.stroke_to(&mut w, &tools, at(i32::MIN), false, true);
    h.stroke_to(&mut w, &tools, at(i32::MAX), false, false);
    assert_eq!(w.cells.tile(0, 0), Tile::STONE.0);
    assert_eq!(w.cells.tile(edge, 0), Tile::STONE.0);
    h.cancel(&mut w);
    assert_eq!(w.cells.tile(edge, 0), Tile::AIR.0);
    for y in [i32::MAX, i32::MIN] {
        h.stroke_to(&mut w, &tools, Cell { x: i32::MAX, y }, false, false);
    }
    assert!(!h.finish(&w));
}
