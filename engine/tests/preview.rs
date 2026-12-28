//! Предпросмотр стройки: что встанет из лапы под курсором и куда посветит лампа, которую ещё не зажгли.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Slope, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player, Preview, Shows, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32, up: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1 - up,
    }
}

/// Двор в небе на траве, котик посередине.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 30..=HOME + 30 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::GRASS.0);
    }
    world.hero.position = center((HOME, FLOOR - 1)).offset(0., -3.);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.is_idle = true;
    world
}

/// Встанет ли вещь из лапы в эту клетку. `None` — призрака нет.
fn fits(world: &mut GameWorld, item: Item, cell: Cell) -> Option<bool> {
    let slot = world.bag.selected;
    world.bag.slots[slot] = Stack::new(item, 5);
    let Preview { fits, shows, tall } = world.preview(cell)?;
    assert_eq!(
        (shows, tall),
        (Shows::Thing(item), if item == Item::GOAL { 3 } else { 1 })
    );
    Some(fits)
}

#[test]
fn a_ghost_tells_beforehand_whether_the_thing_will_stand() {
    let mut world = yard();
    world.set_tile(HOME + 3, FLOOR - 1, Tile::STONE.0);
    for item in [Item::PLANKS, Item::CHEST, Item::SHEATH] {
        assert_eq!(fits(&mut world, item, at(2, 0)), Some(true), "{item:?}");
        assert_eq!(fits(&mut world, item, at(0, 0)), Some(false), "тут котик");
        assert_eq!(fits(&mut world, item, at(3, 0)), Some(false), "тут камень");
        assert_eq!(fits(&mut world, item, at(9, 0)), Some(false), "далеко");
    }
    // Росток просит почву, ворота — потолок повыше, решётка — вентиляцию.
    assert_eq!(fits(&mut world, Item::SEED_SAKURA, at(2, 0)), Some(true));
    assert_eq!(fits(&mut world, Item::SEED_SAKURA, at(2, 1)), Some(false));
    assert_eq!(fits(&mut world, Item::GOAL, at(-2, 0)), Some(true));
    world.set_tile(HOME - 2, FLOOR - 3, Tile::STONE.0);
    assert_eq!(fits(&mut world, Item::GOAL, at(-2, 0)), Some(false));
    assert_eq!(fits(&mut world, Item::VENT_GRATE, at(2, 0)), Some(false));
    assert_eq!(fits(&mut world, Item::GONDOLA, at(2, 0)), Some(false));

    // Бросают и едят не в клетку, а постройку под курсором повернут.
    assert_eq!(fits(&mut world, Item::NINJA_STAR, at(2, 0)), None);
    assert_eq!(fits(&mut world, Item::APPLE, at(2, 0)), None);
    world.build(Machine::Mirror, at(2, 0)).unwrap();
    assert_eq!(fits(&mut world, Item::PLANKS, at(2, 0)), None);
}

#[test]
fn a_bucket_and_a_shaper_show_what_they_would_do() {
    let mut world = yard();
    for x in [2, 4] {
        world.set_tile(HOME + x, FLOOR - 1, Tile::STONE.0);
    }
    world.set_tile(HOME + 3, FLOOR - 1, Tile::WATER.0);
    world.set_tile(HOME - 2, FLOOR - 1, Tile::SNOW_RAMP_L.0);
    let mut shown = |item, cell| {
        let slot = world.bag.selected;
        world.bag.slots[slot] = Stack::new(item, 1);
        let Preview { fits, shows, .. } = world.preview(cell).unwrap();
        (fits, shows)
    };
    assert_eq!(shown(Item::BUCKET, at(3, 0)), (true, Shows::Frame));
    assert_eq!(shown(Item::BUCKET, at(1, 0)), (false, Shows::Frame));
    assert_eq!(shown(Item::BUCKET_WATER, at(1, 0)), (true, Shows::Frame));
    let half = Shows::Snow(Slope::Half);
    assert_eq!(shown(Item::SHAPER, at(-2, 0)), (true, half));
    assert_eq!(shown(Item::SHAPER, at(2, 0)), (false, Shows::Frame));
}

/// Луч ещё не горит, а видно, что он придёт в зеркало. Зажгли — пунктир не нужен: светит сам.
#[test]
fn a_dark_lamp_shows_where_its_beam_would_go() {
    let mut world = yard();
    world.build(Machine::Burner, at(2, 0)).unwrap();
    world.build(Machine::Mirror, at(6, 0)).unwrap();
    let lamps = |world: &GameWorld| world.dark_lamps().collect::<Vec<_>>();
    assert_eq!(lamps(&world), [(at(2, 0), 0)]);
    let (air, hit) = world.beam_path(at(2, 0), 0);
    assert_eq!(air, [at(3, 0), at(4, 0), at(5, 0)]);
    assert_eq!(hit, Some(at(6, 0)));
    // Вверх луч уходит в небо, вниз упирается в траву.
    let (air, hit) = world.beam_path(at(2, 0), 3);
    assert_eq!((air.len(), hit), (FLOOR as usize - 1, None));
    assert_eq!(world.beam_path(at(2, 0), 1), (vec![], None));

    let burner = world.building_at(at(2, 0)).unwrap();
    world.feed(burner, Stack::new(Item::COAL, 3));
    for _ in 0..(1. / STEP) as i32 {
        world.play(Input::default());
    }
    assert_eq!(lamps(&world), []);
}
