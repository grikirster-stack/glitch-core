//! Пипетка мастерской и перенос быстрого ряда между профилями.
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    editor::palette::{Brush, Palette, Sketch, Tool},
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{save, GameWorld, Player},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn workshop() -> GameWorld {
    GameWorld::new_flat_workshop(31337, Biome::Meadow, PLAYER, 1)
}

#[test]
fn blocks_hide_the_background_and_open_doors_use_the_closed_brush() {
    let mut world = workshop();
    let palette = Palette::new(&world.catalog, vec![]);
    let cell = Cell { x: 10, y: 5 };
    for empty in [
        cell,
        Cell { x: -1, y: -1 },
        Cell {
            x: WIDTH as i32,
            y: 0,
        },
    ] {
        assert_eq!(world.pipette(empty, &palette), Ok(None));
    }
    for (code, item) in [
        (1, Item::SHEATH),
        (2, Item::PLANK_WALL),
        (3, Item::BARK_HOLLOW),
    ] {
        world.backs[5 * WIDTH + 10] = code;
        assert_eq!(world.pipette(cell, &palette), Ok(Some(Brush::Item(item))));
    }
    for (tile, brush) in [
        (Tile::DOOR_OPEN, Tile::DOOR),
        (Tile::LIGHT_DOOR_OPEN, Tile::LIGHT_DOOR),
        (Tile::AIRLOCK_OPEN, Tile::AIRLOCK),
        (Tile::SNOW_RAMP_L, Tile::SNOW_RAMP_L),
        (Tile::WATER, Tile::WATER),
    ] {
        world.set_tile(cell.x, cell.y, tile.0);
        assert_eq!(world.pipette(cell, &palette), Ok(Some(Brush::Tile(brush))));
    }
}

#[test]
fn start_covers_machines_and_only_the_machine_kind_matters() {
    let mut world = workshop();
    let palette = Palette::new(&world.catalog, vec![]);
    let mirror = Cell { x: 10, y: 5 };
    world.build(Machine::Mirror, mirror).unwrap();
    let i = world.building_at(mirror).unwrap();
    world.turn(i).unwrap();
    world.set_tile(10, 5, Tile::GLASS.0);
    assert_eq!(
        world.pipette(mirror, &palette),
        Ok(Some(Brush::Item(Item::MIRROR)))
    );

    // У поста хранителя нет предмета. В такой клетке пипетка не берёт фон.
    let post = Cell { x: 12, y: 5 };
    world.backs[5 * WIDTH + 12] = 1;
    let mut file = world.save();
    file.get_mut("world").unwrap().set("start_cell", [10, 5]);
    let mut keeper = Variant::Nil;
    keeper.set("kind", Machine::KeeperPost.key());
    keeper.set("cell", [12, 5]);
    let mut buildings = file.list("machines").to_vec();
    buildings.push(keeper);
    file.set("machines", buildings);
    let loaded = GameWorld::open(save::decode(&save::encode(&file)).unwrap(), PLAYER).unwrap();
    assert!(loaded.building_at(mirror).is_some());
    assert_eq!(loaded.pipette(mirror, &palette), Ok(Some(Brush::Start)));
    assert_eq!(
        loaded.pipette(post, &palette),
        Err("Такую постройку ставит только мир — в палитре её нет.")
    );
}

#[test]
fn missing_sketches_survive_in_their_slots_until_replaced() {
    let mut world = workshop();
    let sketches = [7, 42].map(|id| Sketch {
        id,
        title: format!("Дом {id}"),
    });
    let owner = Palette::new(&world.catalog, sketches.into());
    let guest = Palette::new(&world.catalog, vec![]);
    let size = Vec2::new(1280., 720.);
    let mut camera = world.open_editor_camera(size).unwrap();
    camera.jump_to(Vec2::new(1840., 704.));
    world.save_editor_camera(&camera);
    let mut tools = world.open_editor_tools(&owner);
    for (slot, id) in [(1, 7), (6, 42)] {
        tools.select(&owner, slot);
        tools.pick(&owner, Brush::Sketch(id));
    }
    world.save_editor_tools(&tools, &owner);
    let mut local = world.open_editor_tools(&guest);
    assert_eq!(local.quick()[1], None);
    assert_eq!(local.quick()[6], None);
    local.set_tool(Tool::Seed as i64);
    local.step_size(1);
    local.step_density();
    world.save_editor_tools(&local, &guest);
    let file = save::decode(&save::encode(&world.save())).unwrap();
    let mut copy = GameWorld::open(file, PLAYER).unwrap();
    assert_eq!(copy.open_editor_tools(&guest), local);
    assert_eq!(
        copy.open_editor_camera(size).unwrap().center(),
        camera.center()
    );
    let restored = copy.open_editor_tools(&owner);
    assert_eq!(restored.quick(), tools.quick());
    local.pick(&guest, Brush::Worker);
    copy.save_editor_tools(&local, &guest);
    let replaced = copy.open_editor_tools(&owner);
    assert_eq!(replaced.quick()[1], Some(Brush::Sketch(7)));
    assert_eq!(replaced.quick()[6], Some(Brush::Worker));
}

#[test]
fn ordinary_game_does_not_store_editor_tools() {
    let mut game = GameWorld::new(4242, Biome::Snow, PLAYER);
    let palette = Palette::new(&game.catalog, vec![]);
    let mut tools = game.open_editor_tools(&palette);
    tools.set_tool(Tool::Hand as i64);
    game.save_editor_tools(&tools, &palette);
    assert!(game.save().get("game").unwrap().get("editor").is_none());
}
