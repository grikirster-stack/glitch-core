//! Взрыв под редактором мастерской отменяется вместе с картой вокруг (MapEditor.note_blast).
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    editor::{
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Plant, Player, Reply, STEP},
    worldgen::Cell,
};

const VIEW: Vec2 = Vec2 { x: 1600., y: 200. };

/// Каменный остров в небе, посередине над ним лужа.
fn island() -> (GameWorld, Tools, History) {
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    for x in 88..=112 {
        for y in 8..=16 {
            world.set_tile(x, y, Tile::STONE.0);
        }
    }
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.pick(&palette, Brush::Item(Item::DYNAMITE));
    (world, tools, History::default())
}

fn at(right: i32, down: i32) -> Cell {
    Cell {
        x: 100 + right,
        y: 8 + down,
    }
}

/// Заряд стоит в ямке, которую для него выкопали.
fn plant(world: &mut GameWorld, tools: &Tools, history: &mut History, cell: Cell) {
    world.set_tile(cell.x, cell.y, Tile::AIR.0);
    let words = history.stroke_to(world, tools, cell, false, true);
    assert!(words.unwrap().contains("Взрыв можно отменить"));
    assert!(history.finish(world));
}

fn light(world: &mut GameWorld, cell: Cell) {
    let i = world.building_at(cell).unwrap();
    assert_eq!(world.tend_fuse(i), Some(Reply::Fused(cell)));
}

/// Столько секунд под редактором. Возвращает число взрывов: шагов, после которых карту пора записать.
fn live(world: &mut GameWorld, history: &mut History, seconds: f64) -> usize {
    let steps = (seconds / STEP) as usize;
    (0..steps).filter(|_| history.live(world, VIEW)).count()
}

struct Map {
    tiles: Vec<u8>,
    water: Vec<u8>,
    charges: Vec<(Cell, bool)>,
    walls: [u8; WIDTH],
    plants: Vec<(bool, u8)>,
}

/// Порода, вода, небо, растения с плодами и заряды: где стоят и горят ли.
fn map(world: &GameWorld) -> Map {
    let charges = world.buildings.iter().enumerate();
    let is_charge = |kind| matches!(kind, Machine::Dynamite | Machine::AtomBomb);
    let charges = charges.filter(|(_, building)| is_charge(building.kind));
    let mut charges: Vec<_> = charges
        .map(|(i, building)| (building.cell, world.is_fused(i)))
        .collect();
    charges.sort_unstable();
    Map {
        tiles: world.cells.tiles().to_vec(),
        water: world.cells.water().to_vec(),
        charges,
        walls: world.walls,
        plants: world.plants.iter().map(|p| (p.alive, p.fruit)).collect(),
    }
}

/// Карта та же. В сообщении — чем отличается, а не все её клетки.
fn check(world: &GameWorld, map_before: &Map, when: &str) {
    let now = map(world);
    let differs = |a: &[u8], b: &[u8]| a.iter().zip(b).filter(|(a, b)| a != b).count();
    assert_eq!(now.charges, map_before.charges, "{when}, заряды");
    assert_eq!(now.plants, map_before.plants, "{when}, растения");
    assert_eq!(differs(&now.walls, &map_before.walls), 0, "{when}, небо");
    assert_eq!(differs(&now.tiles, &map_before.tiles), 0, "{when}, порода");
    assert_eq!(differs(&now.water, &map_before.water), 0, "{when}, вода");
}

#[test]
fn undo_brings_back_the_rock_the_water_and_a_cold_charge() {
    let (mut world, tools, mut history) = island();
    plant(&mut world, &tools, &mut history, at(0, 3));
    // Вода стоит в ямке над зарядом и после взрыва утечёт в воронку.
    world.set_tile(at(0, 0).x, at(0, 0).y, Tile::AIR.0);
    world.cells.set_water(at(0, 0).x, at(0, 0).y, 8);
    live(&mut world, &mut history, 0.5);
    let before = map(&world);
    assert_eq!(history.undo_len(), 1);

    light(&mut world, at(0, 3));
    assert_eq!(live(&mut world, &mut history, 4.), 1);
    let after = map(&world);
    assert!(world.building_at(at(0, 3)).is_none());
    assert_eq!(world.cells.tile(at(2, 3).x, at(2, 3).y), Tile::AIR.0);
    assert!(before.water != after.water, "вода утекла");
    assert_eq!((history.undo_len(), history.redo_len()), (2, 0));

    for _ in 0..2 {
        assert!(history.undo(&mut world));
        check(&world, &before, "отмена");
        assert!(history.redo(&mut world));
        check(&world, &after, "повтор");
    }
    // Вернувшийся заряд — тот же самый: его снимает отмена мазка, которым он поставлен.
    assert!(history.undo(&mut world) && history.undo(&mut world));
    assert!(world.building_at(at(0, 3)).is_none());
    assert_eq!((history.undo_len(), history.redo_len()), (0, 2));
}

/// Бомба валит деревья и открывает небо над воронкой. Отмена возвращает и то и другое, с плодами.
#[test]
fn undo_brings_back_the_trees_and_the_sky_over_a_crater() {
    let (mut world, _, mut history) = island();
    let has_fruit = |plant: &&Plant| plant.alive && plant.fruit > 0 && plant.ground.x > 200;
    let tree = world.plants.iter().find(has_fruit).unwrap().ground;
    let x = tree.x + 5;
    let bomb = Cell {
        x,
        y: i32::from(world.land.surface[x as usize]) - 1,
    };
    world.set_tile(bomb.x, bomb.y, Tile::AIR.0);
    world.build(Machine::AtomBomb, bomb).unwrap();
    live(&mut world, &mut history, 0.5);
    let before = map(&world);
    light(&mut world, bomb);
    while world.building_at(bomb).is_some() {
        live(&mut world, &mut history, 0.02);
    }
    let after = map(&world);
    let fell = before.plants.iter().zip(&after.plants);
    assert!(fell.filter(|(before, after)| before.0 && !after.0).count() > 0);
    assert!(before.walls != after.walls, "небо открылось");
    for _ in 0..2 {
        assert!(history.undo(&mut world));
        check(&world, &before, "отмена");
        assert!(history.redo(&mut world));
        check(&world, &after, "повтор");
    }
}

#[test]
fn a_row_that_goes_off_at_once_is_one_step_and_a_late_blast_is_another() {
    let (mut world, tools, mut history) = island();
    for right in [-6, -4, -2, 8] {
        plant(&mut world, &tools, &mut history, at(right, 3));
    }
    let before = map(&world);
    // Первый зажигает соседей, ряд хлопает по очереди, а дальний заряд стоит.
    light(&mut world, at(-6, 3));
    assert_eq!(live(&mut world, &mut history, 4.5), 3);
    assert_eq!(history.undo_len(), 5);
    let row = map(&world);
    light(&mut world, at(8, 3));
    assert_eq!(live(&mut world, &mut history, 3.5), 1);
    assert_eq!(history.undo_len(), 6);

    assert!(history.undo(&mut world));
    check(&world, &row, "без дальнего взрыва");
    // Отмена посреди фитиля гасит его.
    light(&mut world, at(8, 3));
    assert!(history.undo(&mut world));
    check(&world, &before, "без ряда");
    assert_eq!(live(&mut world, &mut history, 4.), 0);
    assert_eq!((history.undo_len(), history.redo_len()), (4, 2));
}

#[test]
fn a_chest_built_in_the_crater_is_not_buried() {
    let (mut world, tools, mut history) = island();
    plant(&mut world, &tools, &mut history, at(0, 3));
    light(&mut world, at(0, 3));
    live(&mut world, &mut history, 3.5);
    let chest = at(1, 4);
    world.build(Machine::Chest, chest).unwrap();
    assert!(!history.undo(&mut world));
    assert_eq!(history.undo_len(), 2);
    let i = world.building_at(chest).unwrap();
    world.pick_up(i).unwrap();
    assert!(history.undo(&mut world));
    assert_eq!(world.cells.tile(chest.x, chest.y), Tile::STONE.0);
}
