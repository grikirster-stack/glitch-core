//! Могилки глазами игрока: где погиб котик, там она и стоит. Полная сверка с Godot —
//! examples/verify_graves.rs.
use mur_glitch_core::{
    body::center,
    canvas::{Canvas, Draw},
    catalog::{Item, Tile},
    godot::Variant,
    graves,
    hero::Hurt,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Player, Reply, Sower, Spot,
    },
    worldgen::Cell,
};
use std::rc::Rc;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец, где стоит котик.
const FLOOR: i32 = 14;
const HOME: i32 = 100;
const HERE: Cell = Cell {
    x: HOME,
    y: FLOOR - 1,
};

/// Утро, каменная площадка в небе, на ней котик Мурзик.
fn terrace() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 20..=HOME + 20 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.sower = Sower {
        nick: "Мурзик".into(),
        coat: 3,
        ..Sower::default()
    };
    stand(&mut world, HERE);
    world.play(Input::default());
    world
}

fn stand(world: &mut GameWorld, cell: Cell) {
    world.hero.position = Vec2::new(center((cell.x, cell.y)).x(), f64::from(cell.y * 16 + 5));
}

fn perish(world: &mut GameWorld) {
    world.hero.invuln = 0.0;
    assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
}

fn live(world: &mut GameWorld, steps: usize) {
    for _ in 0..steps {
        world.play(Input::default());
    }
}

/// Нажать E (`touch`) или X, показывая на клетку.
fn press(world: &mut GameWorld, cell: Cell, touch: bool) -> Option<Reply> {
    let hands = Hands {
        at: center((cell.x, cell.y)),
        ..Hands::default()
    };
    live(world, 1);
    world.play(Input {
        hands,
        touch,
        take: !touch,
        ..Input::default()
    });
    world.reply
}

#[test]
fn every_life_leaves_a_grave_where_it_ended() {
    let mut world = terrace();
    perish(&mut world);
    let [first] = &world.graves[..] else {
        panic!("могилка одна, а не {}", world.graves.len());
    };
    assert_eq!(
        (first.cell, first.spot, first.life),
        (HERE, Spot::Meadow, 1)
    );
    let words = first.epitaph();
    assert!(words[0].contains("Мурзик"), "{words:?}");
    assert_eq!(
        words[2..],
        ["На лугу. День 1.", "Жизней осталось: 8 из 9. Мяу!"]
    );

    // Следующие встают рядом, а не в ту же клетку. Больше тридцати двух мир не хранит.
    for _ in 1..7 {
        world.bury();
    }
    let places = world.graves.iter().map(|grave| grave.cell.x - HOME);
    assert_eq!(places.collect::<Vec<_>>(), [0, 1, -1, 2, -2, 3, -3]);
    for _ in 7..40 {
        world.bury();
    }
    assert_eq!(world.graves.len(), 32);
    let ninth = world.graves.iter().find(|grave| grave.life == 9).unwrap();
    assert_eq!(
        ninth.epitaph()[3],
        "Это была девятая жизнь — котики считают заново!"
    );
}

#[test]
fn a_grave_falls_into_the_pit_dug_under_it() {
    let mut world = terrace();
    world.bury();
    let bottom = FLOOR + 90;
    for y in FLOOR..=bottom {
        let tile = if y < bottom { Tile::AIR } else { Tile::STONE };
        world.set_tile(HOME, y, tile.0);
    }
    stand(
        &mut world,
        Cell {
            x: HOME + 5,
            ..HERE
        },
    );
    live(&mut world, 10);
    let grave = &world.graves[0];
    assert_eq!((grave.cell.y, grave.spot), (bottom - 1, Spot::Cave));
    assert!(
        grave.epitaph()[2].starts_with("В пещере, "),
        "{:?}",
        grave.epitaph()
    );
    assert!(grave.at.y() < f64::from((FLOOR + 5) * 16), "ещё летит");
    let mut dusty = 0;
    for _ in 0..180 {
        live(&mut world, 1);
        dusty += usize::from(world.graves[0].dust > 0.0);
    }
    assert_eq!(
        (world.graves[0].at.y(), dusty),
        (f64::from(bottom * 16), 24)
    );
}

#[test]
fn a_grave_is_read_decorated_and_carried_to_a_better_place() {
    let mut world = terrace();
    world.bury();
    assert_eq!(press(&mut world, HERE, true), Some(Reply::Epitaph(0)));
    world.bag.slots[world.bag.selected] = Stack::new(Item::FLOWER, 9);
    for _ in 0..6 {
        assert_eq!(press(&mut world, HERE, true), Some(Reply::Flowered(0)));
    }
    assert_eq!(press(&mut world, HERE, true), Some(Reply::Overgrown(0)));
    assert_eq!(world.bag.count_of(Item::FLOWER), 3);

    // В лапах она над головой, а в файле мира — всё ещё на прежнем месте.
    assert_eq!(press(&mut world, HERE, false), Some(Reply::Lifted(0)));
    stand(
        &mut world,
        Cell {
            x: HOME + 8,
            ..HERE
        },
    );
    live(&mut world, 2);
    let hero = world.hero.position;
    assert_eq!(world.graves[0].at, hero.offset(0.0, -18.0));
    let file = encode(&world.save());
    let again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(
        (again.graves[0].cell, again.graves[0].carried),
        (HERE, false)
    );

    let sky = Cell { x: HOME + 9, y: 4 };
    assert_eq!(press(&mut world, sky, false), Some(Reply::Distant));
    let wall = Cell {
        x: HOME + 9,
        ..HERE
    };
    world.set_tile(wall.x, wall.y, Tile::STONE.0);
    world.set_tile(wall.x, wall.y - 1, Tile::STONE.0);
    assert_eq!(press(&mut world, wall, false), Some(Reply::Groundless));
    let place = Cell {
        x: HOME + 7,
        ..HERE
    };
    let above = Cell {
        y: HERE.y - 2,
        ..place
    };
    assert_eq!(press(&mut world, above, false), Some(Reply::Settled(0)));
    let grave = &world.graves[0];
    assert_eq!((grave.cell, grave.flowers), (place, 6));
    assert_eq!(grave.epitaph()[4], "Цветов принесли: 6");
}

#[test]
fn a_cat_that_perished_with_a_grave_in_its_paws_leaves_both() {
    let mut world = terrace();
    world.bury();
    press(&mut world, HERE, false);
    stand(
        &mut world,
        Cell {
            x: HOME + 8,
            ..HERE
        },
    );
    perish(&mut world);
    let cells: Vec<_> = world
        .graves
        .iter()
        .map(|grave| grave.cell.x - HOME)
        .collect();
    assert_eq!((cells, world.carried_grave()), (vec![8, 9], None));
}

#[test]
fn broken_records_do_not_become_graves() {
    let mut world = terrace();
    world.bury();
    let mut file = world.save();
    let layers = file.get_mut("world").unwrap();
    let good = layers.list("graves")[0].clone();
    let broken = [
        ("x", Variant::from(-1)),
        ("kind", "castle".into()),
        ("day", 3.0.into()),
    ];
    let mut records = vec![good.clone(), "могилка".into()];
    records.extend(broken.map(|(key, value)| {
        let mut record = good.clone();
        record.set(key, value);
        record
    }));
    // Эту испортили не до конца: лишние цветы и отрицательный день игра поправит.
    let mut odd = good.clone();
    odd.set("flowers", 50);
    odd.set("day", -4);
    records.push(odd);
    layers.set("graves", Variant::from(records));
    let opened = GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();
    let kept: Vec<_> = opened
        .graves
        .iter()
        .map(|grave| (grave.flowers, grave.day))
        .collect();
    assert_eq!(kept, [(0, 1), (6, 1)]);
}

#[test]
fn a_carried_grave_is_drawn_half_the_size() {
    let mut world = terrace();
    world.bury();
    let mut size = |carried| {
        let grave = &mut world.graves[0];
        grave.carried = carried;
        let stone = Rc::new(graves::bake(grave, Biome::Meadow));
        let mut canvas = Canvas::default();
        graves::draw(&mut canvas, grave, &stone, 0.0);
        let Draw::Picture { to, .. } = &canvas.list[0] else {
            panic!("первым рисуют камень");
        };
        (to.w, to.h)
    };
    assert_eq!((size(false), size(true)), ((36.0, 38.0), (18.0, 19.0)));
}
